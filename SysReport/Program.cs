using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using System.Text.Json;
using System.Threading;

static class Program
{
    // P/Invoke for accurate global memory status
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool GlobalMemoryStatusEx(ref MEMORYSTATUSEX lpBuffer);

    // P/Invoke for CPU time sampling (FILETIME as 64-bit longs)
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool GetSystemTimes(out long lpIdleTime, out long lpKernelTime, out long lpUserTime);

    class ProcInfo { public string Name; public TimeSpan Cpu; public long Mem; }
    class NetInfo { public ulong Recv; public ulong Send; }
    class Snapshot
    {
        public DateTime Wall;
        public long Idle, Kernel, User;
        public Dictionary<int, ProcInfo> Proc = new Dictionary<int, ProcInfo>();
        public Dictionary<string, NetInfo> Net = new Dictionary<string, NetInfo>();
        public double GpuUtil = -1;
        public double GpuMem = -1;
        public Dictionary<string, DiskIo> Disk = new Dictionary<string, DiskIo>();
    }

    class DiskIo { public double ReadMBps; public double WriteMBps; }

    // PhysicalDisk rate counters (discovered once)
    static List<Tuple<string, PerformanceCounter, PerformanceCounter>> diskCounters = null;
    static DateTime diskCounterRefresh = DateTime.MinValue;

    static void RefreshDiskCounters()
    {
        diskCounters = new List<Tuple<string, PerformanceCounter, PerformanceCounter>>();
        try
        {
            var cat = new PerformanceCounterCategory("PhysicalDisk");
            foreach (var inst in cat.GetInstanceNames())
            {
                if (inst == "_Total") continue;
                try
                {
                    var r = new PerformanceCounter("PhysicalDisk", "Disk Read Bytes/sec", inst, true);
                    var w = new PerformanceCounter("PhysicalDisk", "Disk Write Bytes/sec", inst, true);
                    r.NextValue();  // prime rate counters
                    w.NextValue();
                    diskCounters.Add(Tuple.Create(inst, r, w));
                }
                catch { }
            }
            diskCounterRefresh = DateTime.Now;
        }
        catch { diskCounters = null; }
    }

    static Dictionary<string, DiskIo> ReadDiskIo()
    {
        if (diskCounters == null || (DateTime.Now - diskCounterRefresh).TotalSeconds > 60)
        {
            RefreshDiskCounters();
            if (diskCounters == null || diskCounters.Count == 0) return new Dictionary<string, DiskIo>();
        }
        var dict = new Dictionary<string, DiskIo>();
        try
        {
            foreach (var t in diskCounters)
            {
                double r = t.Item2.NextValue() / 1048576.0;
                double w = t.Item3.NextValue() / 1048576.0;
                dict[t.Item1] = new DiskIo { ReadMBps = Math.Round(r, 2), WriteMBps = Math.Round(w, 2) };
            }
        }
        catch { }
        return dict;
    }

    // GPU Engine counter instances are discovered lazily and cached
    static List<PerformanceCounter> gpuUtilCounters = null;
    static List<PerformanceCounter> gpuMemCounters = null;
    static DateTime gpuCounterRefresh = DateTime.MinValue;

    static void RefreshGpuCounters()
    {
        gpuUtilCounters = new List<PerformanceCounter>();
        gpuMemCounters = new List<PerformanceCounter>();
        try
        {
            var cat = new PerformanceCounterCategory("GPU Engine");
            foreach (var inst in cat.GetInstanceNames())
            {
                if (inst.Contains("engtype_3D") || inst.Contains("engtype_VideoDecode") ||
                    inst.Contains("engtype_VideoEncode") || inst.Contains("engtype_Copy"))
                {
                    try { gpuUtilCounters.Add(new PerformanceCounter("GPU Engine", "Utilization Percentage", inst, true)); }
                    catch { }
                }
            }
            foreach (var inst in cat.GetInstanceNames())
            {
                if (inst.StartsWith("luid_") && !inst.Contains("engtype"))
                {
                    try { gpuMemCounters.Add(new PerformanceCounter("GPU Adapter Memory", "Dedicated Usage", inst, true)); }
                    catch { }
                }
            }
            gpuCounterRefresh = DateTime.Now;
        }
        catch { gpuUtilCounters = null; }
    }

    static double ReadGpuUtil()
    {
        if (gpuUtilCounters == null || gpuUtilCounters.Count == 0)
        {
            if ((DateTime.Now - gpuCounterRefresh).TotalSeconds > 30) RefreshGpuCounters();
            if (gpuUtilCounters == null || gpuUtilCounters.Count == 0) return -1;
        }
        double sum = 0;
        try
        {
            foreach (var c in gpuUtilCounters) sum += c.NextValue();
        }
        catch { return -1; }
        return Math.Min(100.0, sum);
    }

    static double ReadGpuMemMB()
    {
        if (gpuMemCounters == null || gpuMemCounters.Count == 0) return -1;
        double sum = 0;
        try
        {
            foreach (var c in gpuMemCounters) sum += c.NextValue();
        }
        catch { return -1; }
        return Math.Round(sum / 1048576.0, 1);
    }

    static Snapshot TakeSnapshot()
    {
        var s = new Snapshot { Wall = DateTime.UtcNow };
        GetSystemTimes(out s.Idle, out s.Kernel, out s.User);
        foreach (var p in Process.GetProcesses())
        {
            try { s.Proc[p.Id] = new ProcInfo { Name = p.ProcessName, Cpu = p.TotalProcessorTime, Mem = p.WorkingSet64 }; }
            catch { /* protected process */ }
        }
        foreach (var n in NetworkInterface.GetAllNetworkInterfaces())
        {
            try
            {
                var st = n.GetIPStatistics();
                s.Net[n.Name] = new NetInfo { Recv = (ulong)st.BytesReceived, Send = (ulong)st.BytesSent };
            }
            catch { /* ignore */ }
        }
        return s;
    }

    [StructLayout(LayoutKind.Sequential)]
    struct MEMORYSTATUSEX
    {
        public uint dwLength;
        public uint dwMemoryLoad;
        public ulong ullTotalPhys;
        public ulong ullAvailPhys;
        public ulong ullTotalPageFile;
        public ulong ullAvailPageFile;
        public ulong ullTotalVirtual;
        public ulong ullAvailVirtual;
        public ulong ullAvailExtendedVirtual;
    }

    static int Main()
    {
        // Two snapshots 500 ms apart: CPU load, per-process CPU %, network throughput
        var snapA = TakeSnapshot();
        Thread.Sleep(500);
        var snapB = TakeSnapshot();
        double wallSec = Math.Max(0.001, (snapB.Wall - snapA.Wall).TotalSeconds);

        var diskA = ReadDiskIo();   // prime rate counters
        Thread.Sleep(200);
        var diskIo = ReadDiskIo();  // real rates over ~200ms

        // GPU utilization: average of two instantaneous readings
        double gpuA = ReadGpuUtil();
        double gpuB = ReadGpuUtil();
        double gpuLoad = (gpuA < 0 && gpuB < 0) ? -1 : Math.Round(((gpuA < 0 ? gpuB : gpuA) + (gpuB < 0 ? gpuA : gpuB)) / 2.0, 1);
        double gpuMem = ReadGpuMemMB();

        double cpuLoad = 0;
        long idleD = snapB.Idle - snapA.Idle;
        long totalD = (snapB.Kernel - snapA.Kernel) + (snapB.User - snapA.User);
        if (totalD > 0) cpuLoad = Math.Round(100.0 * (1.0 - (double)idleD / totalD), 1);

        var processCpu = snapB.Proc
            .Where(kv => snapA.Proc.ContainsKey(kv.Key))
            .Select(kv =>
            {
                var a = snapA.Proc[kv.Key];
                double cpu = (kv.Value.Cpu - a.Cpu).TotalSeconds / (wallSec * Environment.ProcessorCount) * 100.0;
                return new
                {
                    pid = kv.Key,
                    name = kv.Value.Name,
                    cpuPercent = Math.Round(cpu, 1),
                    memoryMB = Math.Round(kv.Value.Mem / 1048576.0, 1),
                };
            })
            .Where(x => x.cpuPercent > 0.05)
            .OrderByDescending(x => x.cpuPercent)
            .Take(15)
            .ToList();

        var netRate = snapB.Net
            .Where(kv => snapA.Net.ContainsKey(kv.Key))
            .Select(kv => new
            {
                name = kv.Key,
                recvMBps = Math.Round((double)(kv.Value.Recv - snapA.Net[kv.Key].Recv) / wallSec / 1048576.0, 2),
                sendMBps = Math.Round((double)(kv.Value.Send - snapA.Net[kv.Key].Send) / wallSec / 1048576.0, 2),
            })
            .ToList();

        var report = new Dictionary<string, object>
        {
            ["generated"] = DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss"),
            ["computer"] = new
            {
                name = Environment.MachineName,
                user = Environment.UserDomainName + "\\" + Environment.UserName,
                os = RuntimeInformation.OSDescription,
                architecture = RuntimeInformation.OSArchitecture.ToString(),
                dotnet = RuntimeInformation.FrameworkDescription,
                uptime = TimeSpan.FromMilliseconds(Environment.TickCount64).ToString(@"d\.hh\:mm\:ss"),
            },
            ["cpu"] = new { cores = Environment.ProcessorCount, loadPercent = cpuLoad },
            ["gpu"] = new
            {
                utilizationPercent = gpuLoad,
                memoryMB = gpuMem >= 0 ? gpuMem : (object)null,
            },
            ["diskIo"] = diskIo.Values
                .Select(d => new { readMBps = d.ReadMBps, writeMBps = d.WriteMBps })
                .ToList(),
            ["processCpu"] = processCpu,
            ["netRate"] = netRate,
            ["memory"] = GetMemoryInfo(),
            ["disks"] = GetDiskInfo(),
            ["network"] = GetNetworkInfo(),
            ["topProcesses"] = GetTopProcesses(5),
        };

        var options = new JsonSerializerOptions { WriteIndented = true };
        Console.OutputEncoding = System.Text.Encoding.UTF8;
        Console.WriteLine(JsonSerializer.Serialize(report, options));
        return 0;
    }

    static object GetMemoryInfo()
    {
        var status = new MEMORYSTATUSEX { dwLength = (uint)Marshal.SizeOf<MEMORYSTATUSEX>() };
        if (GlobalMemoryStatusEx(ref status))
        {
            return new
            {
                totalGB = Math.Round(status.ullTotalPhys / 1073741824.0, 2),
                availableGB = Math.Round(status.ullAvailPhys / 1073741824.0, 2),
                usedPercent = (int)status.dwMemoryLoad,
            };
        }
        return new { error = $"GlobalMemoryStatusEx failed, Win32 error {Marshal.GetLastWin32Error()}, struct size {Marshal.SizeOf(typeof(MEMORYSTATUSEX))}, dwLength {status.dwLength}" };
    }

    static object GetDiskInfo()
    {
        var list = new List<object>();
        foreach (var drive in DriveInfo.GetDrives())
        {
            try
            {
                if (!drive.IsReady) continue;
                list.Add(new
                {
                    name = drive.Name,
                    type = drive.DriveType.ToString(),
                    totalGB = Math.Round(drive.TotalSize / 1073741824.0, 1),
                    freeGB = Math.Round(drive.TotalFreeSpace / 1073741824.0, 1),
                });
            }
            catch { /* skip inaccessible drives */ }
        }
        return list;
    }

    static object GetNetworkInfo()
    {
        return NetworkInterface.GetAllNetworkInterfaces()
            .Where(n => n.OperationalStatus == OperationalStatus.Up &&
                        n.NetworkInterfaceType != NetworkInterfaceType.Loopback)
            .Select(n => new
            {
                name = n.Name,
                type = n.NetworkInterfaceType.ToString(),
                speedMbps = n.Speed / 1_000_000,
                ipv4 = n.GetIPProperties().UnicastAddresses
                    .Where(a => a.Address.AddressFamily == AddressFamily.InterNetwork)
                    .Select(a => a.Address.ToString())
                    .ToList(),
            })
            .ToList();
    }

    static object GetTopProcesses(int count)
    {
        return Process.GetProcesses()
            .Where(p => { try { _ = p.WorkingSet64; return true; } catch { return false; } })
            .OrderByDescending(p => p.WorkingSet64)
            .Take(count)
            .Select(p => new
            {
                name = p.ProcessName,
                pid = p.Id,
                memoryMB = Math.Round(p.WorkingSet64 / 1048576.0, 1),
            })
            .ToList();
    }
}

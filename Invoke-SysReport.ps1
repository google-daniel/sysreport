<#
.SYNOPSIS
    Runs the SysReport .NET tool and renders a colored system report.
.DESCRIPTION
    Builds the .NET project if needed, executes it, parses the JSON output,
    and displays a formatted console report. Use -Html to export an HTML report.
.EXAMPLE
    .\Invoke-SysReport.ps1
    .\Invoke-SysReport.ps1 -Html
#>
param(
    [switch]$Html,
    [string]$OutFile = (Join-Path $PSScriptRoot 'report.html')
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$exe = Join-Path $PSScriptRoot 'SysReport\bin\publish\SysReport.exe'

# --- Build the .NET project if not built yet -------------------------------
if (-not (Test-Path $exe)) {
    Write-Host 'Building .NET project...' -ForegroundColor Yellow
    Push-Location $PSScriptRoot
    try {
        dotnet publish SysReport -c Release -o SysReport\bin\publish --nologo | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "dotnet publish failed ($LASTEXITCODE)" }
    } finally { Pop-Location }
}

# --- Run the .NET tool and parse its JSON ----------------------------------
$json = & $exe | Out-String
$data = $json | ConvertFrom-Json

# --- Helpers ---------------------------------------------------------------
function Write-Section($title) {
    Write-Host ''
    Write-Host ("== {0} " -f $title) -ForegroundColor Cyan -NoNewline
    Write-Host ('=' * (60 - $title.Length)) -ForegroundColor DarkGray
}

function Get-Bar([int]$percent) {
    $filled = [math]::Round($percent / 5)
    $color = if ($percent -ge 90) { 'Red' } elseif ($percent -ge 70) { 'Yellow' } else { 'Green' }
    $bar = ('#' * $filled).PadRight(20, '.')
    Write-Host ("[{0}] " -f $bar) -ForegroundColor $color -NoNewline
    Write-Host ("{0}%" -f $percent)
}

# --- Console report --------------------------------------------------------
Write-Host ''
Write-Host '  SYSTEM REPORT' -ForegroundColor White -BackgroundColor DarkMagenta
Write-Host ("  Generated: {0}" -f $data.generated) -ForegroundColor Gray

Write-Section 'Computer'
Write-Host ("  Name       : {0}" -f $data.computer.name)
Write-Host ("  User       : {0}" -f $data.computer.user)
Write-Host ("  OS         : {0}" -f $data.computer.os)
Write-Host ("  Architecture: {0}" -f $data.computer.architecture)
Write-Host ("  Runtime    : {0}" -f $data.computer.dotnet)
Write-Host ("  Uptime     : {0}" -f $data.computer.uptime)

Write-Section 'CPU & Memory'
Write-Host ("  CPU cores  : {0}" -f $data.cpu.cores)
Write-Host ("  RAM        : {0} GB total, {1} GB free  " -f $data.memory.totalGB, $data.memory.availableGB) -NoNewline
Get-Bar $data.memory.usedPercent

Write-Section 'Disks'
$data.disks | Format-Table @{L='Drive';E={$_.name}}, @{L='Type';E={$_.type}},
    @{L='Total (GB)';E={$_.totalGB}}, @{L='Free (GB)';E={$_.freeGB}},
    @{L='Used %';E={ if ($_.totalGB -gt 0) { [math]::Round((1 - $_.freeGB / $_.totalGB) * 100) } }} `
    -AutoSize | Out-String | ForEach-Object { Write-Host ("  " + $_.TrimEnd()) }

Write-Section 'Network'
$data.network | ForEach-Object {
    Write-Host ("  {0} [{1}, {2} Mbps] {3}" -f $_.name, $_.type, $_.speedMbps, ($_.ipv4 -join ', '))
}

Write-Section 'Top Processes (by memory)'
$data.topProcesses | Format-Table @{L='PID';E={$_.pid}}, @{L='Name';E={$_.name}},
    @{L='Memory (MB)';E={$_.memoryMB}} -AutoSize |
    Out-String | ForEach-Object { Write-Host ("  " + $_.TrimEnd()) }

# --- Optional HTML export ---------------------------------------------------
if ($Html) {
    $computerRows = ($data.computer.PSObject.Properties |
        ForEach-Object { "<tr><td>$($_.Name)</td><td>$($_.Value)</td></tr>" }) -join "`n"
    $diskRows = ($data.disks | ForEach-Object {
        "<tr><td>$($_.name)</td><td>$($_.type)</td><td>$($_.totalGB)</td><td>$($_.freeGB)</td></tr>"
    }) -join "`n"
    $procRows = ($data.topProcesses | ForEach-Object {
        "<tr><td>$($_.pid)</td><td>$($_.name)</td><td>$($_.memoryMB)</td></tr>"
    }) -join "`n"
    $netRows = ($data.network | ForEach-Object {
        "<tr><td>$($_.name)</td><td>$($_.type)</td><td>$($_.speedMbps)</td><td>$($_.ipv4 -join ', ')</td></tr>"
    }) -join "`n"
    $htmlContent = @(
        '<!DOCTYPE html>',
        '<html><head><meta charset="utf-8"><title>System Report</title>',
        '<style>',
        '  body { font-family: Segoe UI, sans-serif; margin: 2em; background: #1e1e1e; color: #ddd; }',
        '  h1 { color: #4fc1ff; } h2 { color: #dcdcaa; border-bottom: 1px solid #444; padding-bottom: 4px; }',
        '  table { border-collapse: collapse; margin: 1em 0; }',
        '  td, th { border: 1px solid #444; padding: 6px 12px; }',
        '  tr:nth-child(even) { background: #2a2a2a; }',
        '</style></head><body>',
        '<h1>System Report</h1><p>Generated: ' + $data.generated + '</p>',
        '<h2>Computer</h2><table>',
        $computerRows,
        '</table>',
        '<h2>Memory</h2><table>',
        '<tr><td>Total (GB)</td><td>' + $data.memory.totalGB + '</td></tr>',
        '<tr><td>Available (GB)</td><td>' + $data.memory.availableGB + '</td></tr>',
        '<tr><td>Used Percent</td><td>' + $data.memory.usedPercent + '</td></tr>',
        '</table>',
        '<h2>Disks</h2><table>',
        '<tr><th>Drive</th><th>Type</th><th>Total GB</th><th>Free GB</th></tr>',
        $diskRows,
        '</table>',
        '<h2>Network</h2><table>',
        '<tr><th>Name</th><th>Type</th><th>Speed (Mbps)</th><th>IPv4</th></tr>',
        $netRows,
        '</table>',
        '<h2>Top Processes</h2><table>',
        '<tr><th>PID</th><th>Name</th><th>Memory MB</th></tr>',
        $procRows,
        '</table>',
        '</body></html>'
    ) -join "`n"
    $htmlContent | Out-File -FilePath $OutFile -Encoding UTF8
    Write-Host ''
    Write-Host "HTML report saved: $OutFile" -ForegroundColor Green
}

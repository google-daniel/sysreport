<div align="center">

# SysReport

**A Material Design 3 system monitor for Windows — with a built-in AI assistant**

![PowerShell](https://img.shields.io/badge/PowerShell-5.1%2B-5391FE?logo=powershell&logoColor=white)
![.NET 8](https://img.shields.io/badge/.NET-8.0-512BD4?logo=dotnet&logoColor=white)
![Windows 10/11](https://img.shields.io/badge/Windows-10%2F11-0078D4?logo=windows11&logoColor=white)
![WPF](https://img.shields.io/badge/UI-WPF-5C2D91)
![Material 3](https://img.shields.io/badge/Design-Material%203-00C4B4)

![SysReport dark theme](docs/screenshot-dark.png)

*Dark theme — dashboard with live CPU/memory history, status chips and elevation cards (demo machine)*

</div>

## ✨ Features

- 🖥️ **Dashboard** — live CPU / memory bars with status chips, 5-minute history sparklines
- 💾 **Disks** — per-volume usage at a glance
- 🌐 **Network** — adapters with live recv/send throughput
- ⚙️ **Processes** — per-process CPU % sampled via Win32 deltas, searchable
- 📋 **Events** — last 24 h system log errors & warnings
- 🔧 **Services** & **Startup** — running state, start type, Run keys + startup folders
- ❤️ **Health** — SMART storage, battery, thermal zones, WHEA errors, TPM, BIOS/board info
- 💬 **AI Chat** — ask an LLM about *this machine*, with a live snapshot as context
  - **Markdown rendering** (headings, lists, bold, inline code, code blocks)
  - **Custom endpoints** — any OpenAI-compatible API, keys DPAPI-encrypted per user
- 🌗 **Dark & Light themes** — Google Material Design 3 palette, one-click switch (persisted)
- 🧭 **Collapsible sidebar** navigation (`Ctrl+B`), page fade animations

| Dark | Light |
|---|---|
| ![dark](docs/screenshot-dark.png) | ![light](docs/screenshot-light.png) |

💬 AI Chat (markdown rendered):

![chat](docs/screenshot-dark-chat.png)

## 🚀 Getting started

```powershell
# 1) Clone
git clone https://github.com/google-daniel/sysreport.git
cd sysreport

# 2) Run (first launch builds the .NET engine automatically)
.\Show-SysReportGui.ps1
```

Requirements: Windows 10/11, PowerShell 5.1+, .NET 8 SDK (auto-detected) — no external modules.

Optional: `Invoke-SysReport.ps1` renders the same data as a colored console report and can export HTML (`-Html`).

## 💬 AI chat setup

Open **AI Chat → Endpoints...** and register any endpoint:

| Field | Example |
|---|---|
| Type | `openai` (OpenAI-compatible) or `ollama` (native API) |
| Base URL | `https://api.openai.com/v1` · LM Studio · vLLM · remote Ollama |
| Model | `gpt-4o-mini`, `qwen3:8b`, … |
| API Key | stored **DPAPI-encrypted**, bound to your Windows user |

Then pick the endpoint in the model combo and ask things like *“why is CPU spiking?”* — the assistant receives a live system snapshot (CPU, memory, disks, top processes, health warnings, recent errors) and answers about **this** machine.

## 🏗️ Architecture

```
┌────────────────────────────┐        ┌──────────────────────────┐
│  Show-SysReportGui.ps1     │  JSON  │  SysReport.exe (.NET 8)  │
│  WPF UI (Material 3)       │ ◄───── │  Win32 sampling engine   │
│  sidebar · pages · themes  │        │  2 snapshots → deltas    │
└──────────────┬─────────────┘        └──────────────────────────┘
               │ optional chat
        ┌──────▼──────────┐
        │ Ollama / OpenAI │   any OpenAI-compatible endpoint
        └─────────────────┘
```

- **Engine** — C# console app: `GlobalMemoryStatusEx`, `GetSystemTimes`, process/network delta sampling → single JSON
- **UI** — PowerShell + WPF (XAML), DispatcherTimers (1 s clock / 5 s data / 30 s health / 60 s slow pages)
- **Chat** — background jobs keep the UI responsive; answers rendered from markdown

## 📂 Project layout

```
sysreport/
├── Show-SysReportGui.ps1   # WPF GUI (entry point)
├── Invoke-SysReport.ps1    # console report / HTML export
├── SysReport/
│   ├── Program.cs          # .NET 8 sampling engine
│   └── SysReport.csproj
├── ai-endpoints.json       # your AI endpoints (gitignored - DPAPI keys)
├── ui-prefs.json           # theme + sidebar prefs (gitignored)
└── docs/                   # screenshots
```

## 📝 Notes

- CPU temperature requires firmware exposure (`MSAcpi_ThermalZoneTemperature`) — many desktops don't publish it
- TPM info may need admin rights
- `ai-endpoints.json` never leaves your machine and keys are DPAPI-encrypted

---

<div align="center">
Built with PowerShell, WPF and .NET 8 · Material Design 3 · powered by local LLMs
</div>

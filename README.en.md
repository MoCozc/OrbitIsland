<a id="readme-top"></a>

<div align="center">

<p>
  <img src="docs/assets/orbitisland/app-icon.png" width="96" alt="OrbitIsland·环屿 App Icon">
</p>

<h1>OrbitIsland·环屿</h1>

<p>
  <strong>A Panoramic AI Dynamic Island for macOS — Multi-Agent Progress Tracking, Synced NetEase Lyrics, Weather, Calendar, Todo, Pomodoro &amp; File Shelf in One Stage</strong>
</p>

<p>
  <img src="https://img.shields.io/badge/macOS-14%2B-111111?style=flat-square&logo=apple&logoColor=white" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Architecture-Apple%20Silicon%20%26%20Intel-0071E3?style=flat-square" alt="Apple Silicon & Intel">
  <img src="https://img.shields.io/badge/Version-v1.0.0-22C55E?style=flat-square" alt="v1.0.0">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-555555?style=flat-square" alt="MIT License"></a>
</p>

<p>
  <a href="#acknowledgments">About &amp; Credits</a> ·
  <a href="#modules">8 Modules</a> ·
  <a href="#widgets">Widgets</a> ·
  <a href="#music-lyrics">Lyrics Sync Guide</a> ·
  <a href="#gestures">Gestures &amp; Shortcuts</a> ·
  <a href="#install">Install &amp; Build</a> ·
  <a href="#privacy-license">Privacy &amp; License</a> ·
  <a href="README.md">简体中文</a>
</p>

<p>
  <img src="docs/assets/orbitisland/hero-panoramic.png" width="100%" alt="OrbitIsland panoramic Dynamic Island overview with locked top bar width and 4-zone panoramic stage">
</p>

</div>

---

<a id="acknowledgments"></a>

## About &amp; Acknowledgments

**OrbitIsland·环屿** is a native macOS fork and major desktop-productivity expansion built on top of the open-source project **[RyanZhangNTU/codex-pacer](https://github.com/RyanZhangNTU/codex-pacer)**. Heartfelt thanks to the original author and upstream contributors for creating an outstanding multi-agent monitoring core.

While preserving real-time AI coding agent tracking, progress rings, and quota gauges, OrbitIsland reimagines the Dynamic Island as a full panoramic desktop command deck:

- **Panoramic Dynamic Island Architecture**: Locks the collapsed top-bar width while unfolding a `720 × 176pt` horizontal stage underneath housing 8 integrated modules.
- **100% Standalone &amp; Local**: All upstream update feeds (Sparkle automatic checks disabled by default), telemetry, and external community/promotional links have been completely removed. Everything runs locally on your Mac.
- **Open Source**: Released under the [MIT License](LICENSE).

---

<a id="modules"></a>

## Panoramic Dynamic Island &amp; 8 Core Modules

<p align="center">
  <img src="docs/assets/orbitisland/modules-overview.png" width="100%" alt="OrbitIsland 8 core modules overview">
</p>

The island uses a **locked-width top bar + `720 × 176pt` panoramic deck** design:

- **Zero Menu Bar Crowding**: Expanding the island never widens the top notch bar or pushes aside system menu bar icons.
- **At-a-Glance Horizontal Stage**: Core information flows cleanly across a low-profile panoramic surface, with instant switching via two-finger swipe or keyboard shortcuts.

### The 8 Modules

| Module | Highlights |
| --- | --- |
| **1. OrbitIsland Home** | 4-zone panoramic stage: dual-tone clock &amp; live weather, dot-matrix monthly calendar, live AI tasks &amp; quota rings, and mini music controls. |
| **2. AI Command Center** | Live tasks from Codex, Claude Code, DeepSeek Harness, WorkBuddy, and Antigravity on the left (progress rings, step icons, context usage, subagents, speed &amp; elapsed time) paired with quota rings and pace ticks on the right; click any task to jump straight back to its window. |
| **3. Music &amp; Synced Lyrics** | Deep NetEase Cloud Music and system audio support with spinning vinyl art, audio spectrum, and bilingual scrolling lyrics—supporting millisecond `media-control` sync, Accessibility sync, and tap-to-align lyrics. |
| **4. Weather Panorama** | Key-free Open-Meteo forecasts with automatic location (plus IP fallback) and manual global city search, displaying 2×2 metrics (feels-like, humidity, wind) and 4-hour temperature bars. |
| **5. Calendar &amp; Clock** | Dual-tone clock, 12/24-hour format, lunar date toggle, Monday/Sunday week-start synced across Home and Calendar, plus macOS Calendar event timeline and colored day indicators. |
| **6. Todo List** | Purely local JSON persistence with Enter-to-add quick entry, status filters, one-click completion, and instant cleanup. |
| **7. Pomodoro &amp; System Monitor** | Customizable focus/break durations, optional collapsed-bar countdown, completion banner alerts with sound, live CPU/RAM/Battery gauges, and an auto-saved local scratchpad. |
| **8. File Staging Shelf** | Drag any file over the collapsed island to auto-open the Shelf and drop to stage—then drag out into any app or share in one click via AirDrop. |

### Supported AI Coding Agents

Every supported agent gets **progress rings, step icons, context fill indicators, live speed, completion/approval alerts, and one-click window switching**:

| Agent | Tracked Task Sources | Quota &amp; Usage Monitoring |
| --- | --- | --- |
| **Codex** | App, CLI, SSH, Dot tasks | 5-hour &amp; weekly quotas, pace tick, forecast, banked resets |
| **Claude Code** | App, CLI, SSH, cloud Projects (incl. subagents &amp; collaboration runs) | 5-hour &amp; weekly quotas, pace tick, usage forecast |
| **DeepSeek Harness** | App, CLI | Balance, hourly spend today, budgets, per-turn estimated cost |
| **WorkBuddy** | WorkBuddy &amp; WorkBuddy AI | Monthly &amp; extra credits, expiry reminders, per-turn credits |
| **Antigravity** | App, CLI, SSH (incl. subagents) | Short-term &amp; weekly quota grouped by model |

---

<a id="widgets"></a>

## Extended Widgets Showcase

<p align="center">
  <img src="docs/assets/orbitisland/widgets-showcase.png" width="100%" alt="OrbitIsland widgets showcase: Weather, Calendar & Clock, Todo List, Pomodoro & System Monitor, and File Shelf">
</p>

- **Weather Panorama (Open-Meteo)**
  - Powered by the free, API-key-free Open-Meteo service out of the box.
  - Supports automatic macOS location with seamless IP geolocation fallback, plus manual city search worldwide.
  - Displays feels-like temperature, humidity, wind speed, and a 4-hour temperature forecast bar chart.
- **Calendar &amp; Clock**
  - Configurable 12/24-hour clock and optional lunar calendar dates.
  - The **Week Start (Monday / Sunday)** preference stays synchronized across both the **Home dot calendar** and the **Calendar module grid**.
  - When granted macOS Calendar permission, upcoming events appear on the right timeline with colored dot indicators under matching dates.
- **Todo List**
  - Stored locally as plain JSON—works completely offline and persists across restarts.
  - Press Enter on the left to add tasks rapidly, filter by status, and check off or clear completed items on the right.
- **Pomodoro &amp; System Monitor**
  - Customize focus and short-break intervals, mirror the live countdown on the collapsed bar, and receive a floating banner alert with chime on completion.
  - Monitor live **CPU, RAM, and Battery** stats alongside a persistent local scratchpad in the same view.
- **File Staging Shelf**
  - Dragging files from Finder over the collapsed bar automatically expands the island directly to the Shelf tab.
  - Drop to stage temporary files, drag them back out into any app, or send them instantly via **AirDrop**.

---

<a id="music-lyrics"></a>

## 🎵 Music Playback &amp; NetEase Lyrics Precision Sync Guide

<p align="center">
  <img src="docs/assets/orbitisland/music-lyrics-sync.png" width="100%" alt="OrbitIsland music playback and bilingual scrolling lyrics sync">
</p>

### Why Is Sync Setup Needed?

1. Starting with **macOS 15.4+**, Apple restricted private `MediaRemote` access, preventing third-party apps from directly reading exact Now Playing timestamps and playhead positions.
2. NetEase Cloud Music renders its **menu-bar lyrics as a raster image**, so macOS Accessibility cannot read text from the menu bar.

With **zero permissions**, OrbitIsland already detects NetEase play/pause state via system audio and fetches official LRC lyrics and translations automatically. To keep lyrics and progress bars locked in sync across seeks, track switches, and pauses, choose one of the three methods below:

### Method 1 (Recommended · Millisecond Full Sync): Install `media-control`

Installing [`ungive/media-control`](https://github.com/ungive/media-control) enables millisecond-accurate playhead and lyric tracking without needing NetEase Desktop Lyrics turned on.

1. **Install Homebrew** (skip if already installed):

   ```bash
   /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
   ```

2. **Install `media-control` via Homebrew**:

   ```bash
   brew install media-control
   ```

3. **Verify the binary path** (confirm it resolves to `/opt/homebrew/bin/media-control` on Apple Silicon or `/usr/local/bin/media-control` on Intel):

   ```bash
   which media-control
   ```

4. **Restart `OrbitIsland·环屿`**:
   - OrbitIsland automatically detects and connects to `media-control` on launch.
   - Open the Music module and look for the **green indicator dot** beside the progress bar—this confirms live playhead sync is active. Seeking, pausing, or skipping inside NetEase Cloud Music will immediately stay in sync without enabling desktop lyrics.

### Method 2 (No CLI Tools Needed): Accessibility Permission + NetEase Desktop Lyrics

If you prefer not to install command-line tools:

1. Open **System Settings → Privacy &amp; Security → Accessibility** and enable **`OrbitIsland·环屿`**.
2. Turn on **Desktop Lyrics** inside NetEase Cloud Music (not menu-bar lyrics, which are image-rendered).
3. OrbitIsland will read the active desktop lyric line and automatically align the scrolling timeline.

### Method 3 (Manual Tap-to-Sync &amp; Offset Fine-Tuning)

For Bluetooth audio latency or when neither automated sync method is enabled:

- **One-Click Alignment**: In the expanded Music module, click **any lyric line currently being sung** to snap the timeline to that exact line.
- **Persistent Offset Compensation**: Use the **Fine-Tune** controls in the Music tab or set a default lyric offset in **Settings → Widgets** to compensate for Bluetooth headphones.

---

<a id="gestures"></a>

## Gestures, Shortcuts &amp; Collapsed Bar Layout

<p align="center">
  <img src="docs/assets/orbitisland/gestures-shortcuts.png" width="100%" alt="OrbitIsland trackpad gestures, keyboard shortcuts, and collapsed bar customization">
</p>

### Trackpad Gestures &amp; Island Modes

| Interaction | Behavior |
| --- | --- |
| **Two-Finger Horizontal Swipe** | Swipe left or right on the expanded panel to switch smoothly between enabled modules (natural/reversed direction configurable in **Settings → Position**). |
| **Drag-to-Open File Shelf** | Drag files from Finder over the collapsed island to auto-expand directly into the File Shelf and drop to stage. |
| **Hover / Click &amp; Pin Open** | Open via hover or click; click the pin icon to keep the panoramic deck open regardless of focus changes. |
| **Notch / Menu Bar / Free Move** | Run as a Notch Island, Menu Bar item, or Free Move floating pill that snaps cleanly to any screen edge—with Black, Graphite, or Liquid Glass styles in four sizes. |

### Expanded Panel Keyboard Shortcuts

Active while the island is expanded and no text field is focused:

| Shortcut | Action |
| --- | --- |
| `⌘1` – `⌘8` | Jump directly to enabled module 1 through 8 |
| `←` / `→` | Step to the previous / next module |
| `Space` | Play / pause current music |
| `Esc` | Collapse the expanded island immediately |

### Collapsed Bar Extended Badges

Open **Settings → Layout → Collapsed Bar** to customize what remains visible when collapsed:

- **Left Side**: Toggle **live scrolling lyrics** and **Pomodoro countdown** alongside AI task progress rings.
- **Right Side**: Toggle **live weather icon &amp; temperature** beside your AI quota gauges.
- **Module Visibility**: Enable or hide any of the 8 panoramic tabs to keep only the tools you use every day.

---

<a id="install"></a>

## Install &amp; Build from Source

### Option A: Download the DMG (Recommended)

1. Download `OrbitIsland-1.0.0-macOS.dmg` from this repository's **Releases** page.
2. Open the DMG and drag **`OrbitIsland·环屿.app`** into **Applications**.
3. **First-Launch Note**: Because this open-source distribution is not notarized with a paid Apple Developer ID, macOS may block the first launch with an unverified developer warning. Clear the quarantine attribute in Terminal and launch again:

   ```bash
   xattr -cr "/Applications/OrbitIsland·环屿.app"
   ```

### Option B: Build from Source

**Requirements**: `macOS 14.0+`, `Swift 6+` (Xcode 16+ or matching Swift toolchain).

1. **Clone the repository**:

   ```bash
   git clone <your-repo-url>
   cd OrbitIsland
   ```

2. **(Optional, Recommended) Set up a persistent local signing certificate**:
   Creates a local self-signed `OrbitIslandLocalDev` code-signing identity in your login keychain so macOS Accessibility (TCC) permissions survive rebuilds:

   ```bash
   bash scripts/native/setup-local-signing.sh
   ```

3. **Build the app bundle**:
   Automatically signs with `OrbitIslandLocalDev` when available and outputs `dist/OrbitIsland·环屿.app`:

   ```bash
   bash scripts/native/build-fast.sh
   ```

4. **Package the distributable DMG**:

   ```bash
   bash scripts/native/build-dmg.sh
   ```

---

<a id="privacy-license"></a>

## Privacy &amp; License

### Privacy

- **Local-Only, Zero Telemetry**: No accounts, no analytics, no upstream update checks, and no external promotional links.
- **Minimal Agent Log Reading**: Reads only the session logs your local AI coding tools already write, retaining task titles, stages, durations, and token counts—**never uploading or storing your prompts or replies**.
- **Local Storage &amp; Screen-Share Safe**: Todos, scratchpad notes, and widget settings stay strictly on disk; toggle **Hide Project Names** when screen sharing; weather fetches directly from the public, key-free Open-Meteo API.

### License &amp; Notices

- Licensed under the **[MIT License](LICENSE)**, derived from **[RyanZhangNTU/codex-pacer](https://github.com/RyanZhangNTU/codex-pacer)**.
- Includes the decompression component of **[Zstandard](https://github.com/facebook/zstd)** (BSD License).
- `OrbitIsland·环屿` is an independent open-source project and is not affiliated with OpenAI, Anthropic, DeepSeek, Google, Tencent, or NetEase. All trademarks belong to their respective owners.

<div align="center">
  <br>
  <sub><a href="#readme-top">Back to top ↑</a></sub>
</div>

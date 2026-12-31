# Sonara

> **Four distinct Wayland desktop geometries powered by a single C++20 core.**

Sonara is a modular desktop shell for **Hyprland** built with **Quickshell (Qt6/QML)** and a native **C++20 bridge daemon (`sonara-bridged`)**. Instead of locking you into one visual layout, Sonara lets you switch on the fly between four radically different interfaces while keeping the same settings, dynamic Material palette, interactive wallpapers, and workspace grid.


https://github.com/user-attachments/assets/83dd56f6-9e7f-47b2-a7ac-bd0140534a11


---

## Highlights

* **4 Shell Profiles on One Engine** — switch live with `sonaractl theme <name>` or inside **Sonara Settings** (which also adapts its own skin to the active profile):

| Profile | Visual Style & Layout |
| --- | --- |
| **`chroma-stack`** | Opaque Material 3 Expressive corner decks with chamfered layered geometry |
| **`quad-frame`** | Liquid glass perimeter frame, 4 corner hubs & automatic window corner-gluing |
| **`flux-dial`** | Radial gear hub, orbiting status core & water-ripple OSD |
| **`cyber-hud`** | Neon edge bar (top/bottom) & collapsible side drawer (left/right) |

* **Native C++20 Core (`sonara-bridged`)** — zero shell-polling loops: talks directly to PipeWire/PulseAudio (`libpulse`), D-Bus (`sd-bus`), Hyprland IPC sockets, `inotify`, and adaptive `wlr-screencopy` for perimeter ambilight.
* **Interactive QML Canvases & Workshop** — Wayland-native procedural wallpapers reacting to open windows, cursor, audio spectrum (`cava`), and workspace transitions, with auto-generated sliders from `manifest.json` and a static security sandbox. See [`CANVAS_API.md`](CANVAS_API.md).
* **Custom Matugen & RGB Hexagon Picker** — instant palette extraction from images, videos, or canvases, plus a built-in RGB surface hexagon (`max = 255`, white center) and curated presets.
* **3×3 Spatial Grid or 1..9 Strip** — wrap-around 2D workspace navigation with smooth `WsTransition` animations, switchable anytime.
* **Built-in Clipboard & Notes** — `cliphist` history (text & images) + checklist notes with pinning, available across all 4 profiles.
* **Strictly Optional AI Companion (`<hostname>d`)** — BYOK cloud APIs (NVIDIA NIM, Google AI Studio, OpenRouter, Groq, Mistral) and/or local **Ollama**, with `local`/`shared` SQLite memory isolation, optional voice/vision, and automatic support for external CLI agents (`agy` / `opencode`) if installed. By default, the daemon inherits your machine hostname (`<hostname>d`). **Sonara works 100% without AI** — disable it during install (`--no-ai`) or anytime in Settings to stop the daemon and show Clipboard & Notes instead.
* **11 Built-in Locales** — live switching with zero restarts (auto-discovered from `locales/*.json`): `en`, `uk`, `ru`, `pl`, `de`, `es`, `pt_BR`, `zh_TW` (繁體中文 臺灣), `ja`, `ko`, `tr`.

---

## Requirements & Compatibility

* **Tested on:** clean **Arch Linux** (Wayland / Hyprland).
* **Other distros:** Fedora, NixOS, EndeavourOS, CachyOS are not officially tested yet — PRs adapting package installation are welcome.
* **GPU:** automatic NVIDIA detection (`gpu.lua`), works out of the box on AMD, Intel, and QEMU/VirGL VMs.

---

## Installation (Arch Linux)

```bash
git clone https://github.com/D1maS22/Sonara.git
cd Sonara
./install.sh
```

Useful installer flags:
* `./install.sh --no-ai` — install in AI-Free mode (Clipboard & Notes instead of AI)
* `./install.sh --link` — symlink configs from the repo (developer / VM workflow)
* `./install.sh --yes` — non-interactive install with defaults
* `./install.sh --skip-pkgs` — skip `pacman` / AUR package installation

Launch Hyprland from TTY:
```bash
start-hyprland
```

---

## CLI Control (`sonaractl`)

All daemons end in `d` (`sonara-bridged`, `<hostname>d`), and all control goes through `sonaractl`:

```bash
sonaractl status                           # Active profile, daemons & workspace mode
sonaractl theme [chroma-stack|quad-frame|flux-dial|cyber-hud]
sonaractl wall /path/to/wallpaper.jpg      # Image or video wallpaper + Matugen sync
sonaractl color #e6a3ff                    # Custom accent hex (or: preset <id> | canvas | wallpaper)
sonaractl power <eco|balanced|perf|status> # Power profile + adaptive Hz / VRR
sonaractl settings [visual|workshop|network|devices|ai|system]
sonaractl ai <on|off|status|pause|resume>  # Toggle or inspect the optional AI daemon
```

---

## Default Keybindings

| Shortcut | Action |
| --- | --- |
| `SUPER + Q` | Terminal (`kitty`) |
| `SUPER + E` | File Manager (`dolphin`) |
| `SUPER + R` | App Launcher (`rofi`) |
| `SUPER + C` | Close active window |
| `SUPER + V` | Toggle floating |
| `SUPER + Arrows` / `SUPER + Scroll` | Navigate 3×3 Grid (or 1..9 Strip) |
| `SUPER + SHIFT + Arrows` | Move window across workspaces |
| `SUPER + SHIFT + S` | Region screenshot to clipboard (`slurp` + `grim`) |
| `SUPER + T` | Interactive profile switcher (1-9, arrows, mouse) |
| `SUPER + S` | Power submap (`L` Lock / `S` Sleep / `R` Reboot / `D` Poweroff) |
| `SUPER + N` | Voice submap (when AI is enabled) |

---

## Troubleshooting

### Quickshell fails to start after a Qt6 system upgrade
`quickshell-git` links against private Qt6 headers. Whenever Arch updates `qt6-base` / `qt6-declarative`, rebuild `quickshell-git`:
```bash
yay -S --rebuild quickshell-git
```

### Invisible cursor in QEMU/KVM Virtual Machines
Launch Hyprland with software cursors:
```bash
WLR_NO_HARDWARE_CURSORS=1 start-hyprland
```

### Checking logs
```bash
cat /tmp/quickshell.log
sonaractl status
```

---

## License

Released under the [MIT License](LICENSE).

# Sonara Canvas API

Sonara supports interactive, procedural **Qt6/QML wallpapers** (Canvases) stored in `~/.config/quickshell-canvas/<scene-id>/` and distributed via **Sonara Workshop**.

Every scene runs on the `WlrLayer.Background` layer inside `CanvasWallpaper.qml` and is statically validated by the Sonara security sandbox before loading.

---

## Package Structure

```text
~/.config/quickshell-canvas/my-scene/
├── manifest.json   # Metadata, localization & auto-generated settings UI
├── main.qml        # Entry QML file (max 512 KB)
└── preview.png     # Optional thumbnail (recommended 640×360)
```

Scene IDs must match `^[a-z0-9][a-z0-9_-]{0,63}$`.

---

## `manifest.json` Schema

```json
{
  "schema": 1,
  "id": "my-scene",
  "version": "1.0.0",
  "author": "YourName",
  "title": {
    "en": "My Scene",
    "uk": "Моя сцена",
    "ru": "Моя сцена"
  },
  "description": {
    "en": "Minimal reactive canvas example."
  },
  "tags": ["minimal", "audio", "interactive"],
  "entry": "main.qml",
  "preview": "preview.png",
  "settings": [
    {
      "key": "speed",
      "type": "slider",
      "label": { "en": "Animation speed" },
      "min": 0.2,
      "max": 3.0,
      "step": 0.1,
      "default": 1.0
    },
    {
      "key": "audioReact",
      "type": "toggle",
      "label": { "en": "React to audio" },
      "default": true
    },
    {
      "key": "style",
      "type": "select",
      "label": { "en": "Render mode" },
      "default": "glow",
      "options": [
        { "value": "glow", "label": { "en": "Glow" } },
        { "value": "wire", "label": { "en": "Wireframe" } }
      ]
    }
  ]
}
```

Supported setting types: `slider`, `toggle`, `select`. Sonara Settings automatically generates controls for them and injects the merged user values into your scene via the `cfg` property.

---

## Injected Runtime Properties

Declare any of the following properties on your root `Item` — `CanvasWallpaper.qml` detects them automatically and binds live updates:

| Property | Type | Description |
| --- | --- | --- |
| `cfg` | `var` (object) | Current user settings merged with `manifest.json` defaults |
| `accent` | `color` | Current Matugen / custom accent color |
| `bg` | `color` | Current theme background color |
| `bars` | `var` (array of `0..100`) | Live `cava` audio spectrum bars |
| `cursorX`, `cursorY` | `real` | Pointer coordinates on the background layer |
| `cursorActive` | `bool` | `true` while the pointer hovers over the desktop |
| `winRects` | `var` (array) | Open window rectangles on the active workspace (`x`, `y`, `w`, `h`) |
| `worldX`, `worldY` | `real` | Cumulative 2D camera offset across 3×3 workspace transitions |
| `frameInsets` | `var` (object) | Safe shell margins (`{ l, r, t, b }`) for the active profile |
| `ambiTop`, `ambiBottom`, `ambiLeft`, `ambiRight` | `var` (array of hex) | Live perimeter ambilight edge colors |
| `ambiActive` | `bool` | `true` when perimeter ambilight is enabled and active |
| `paused` | `bool` | `true` in `power-saver` mode or when a fullscreen window is active — stop timers/repaints when `true`! |
| `onBattery` | `bool` | `true` when discharging on battery |
| `powerProfile` | `string` | `"power-saver"`, `"balanced"`, or `"performance"` |

---

## Security Sandbox Rules

To protect users installing scenes from the Workshop, both `workshop_tool.py` and `sonara-bridged` statically validate every scene before activation:

* **Allowed QML imports only:**
  `QtQuick`, `QtQuick.Shapes`, `QtQuick.Effects`, `QtQuick.Particles`, `QtQuick.VectorImage`, `QtQuick.Layouts`
* **Forbidden APIs & patterns:**
  `Quickshell`, `Process`, `FileView`, `Loader`, `XMLHttpRequest`, `WebSocket`, `WorkerScript`, `Qt.createQmlObject`, `Qt.createComponent`, `Qt.openUrlExternally`, `Qt.quit`, `Qt.exit`, `eval(...)`, `new Function`, and local relative imports (`import "./..."`).
* **Max file size:** `512 KB`.

---

## Minimal Starter Template (`main.qml`)

```qml
import QtQuick

Item {
    id: root
    anchors.fill: parent

    // Auto-bound by CanvasWallpaper.qml
    property color accent: "#d0bcfe"
    property color bg: "#141218"
    property var bars: []
    property real cursorX: width * 0.5
    property real cursorY: height * 0.5
    property bool cursorActive: false
    property bool paused: false
    property var cfg: ({ speed: 1.0, audioReact: true })

    property real phase: 0.0

    Timer {
        interval: 16
        repeat: true
        running: !root.paused
        onTriggered: {
            root.phase += 0.02 * (Number(root.cfg.speed) || 1.0)
            cv.requestPaint()
        }
    }

    Canvas {
        id: cv
        anchors.fill: parent
        onPaint: {
            const ctx = getContext("2d")
            ctx.fillStyle = root.bg.toString()
            ctx.fillRect(0, 0, width, height)

            let energy = 0.0
            if (root.cfg.audioReact !== false && root.bars.length > 0) {
                energy = (root.bars[2] || 0) / 100.0
            }

            const cx = root.cursorActive ? root.cursorX : width * 0.5
            const cy = root.cursorActive ? root.cursorY : height * 0.5
            const r = 80 + Math.sin(root.phase) * 18 + energy * 60

            const g = ctx.createRadialGradient(cx, cy, 4, cx, cy, r)
            g.addColorStop(0.0, Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.75))
            g.addColorStop(1.0, "transparent")
            ctx.fillStyle = g
            ctx.beginPath()
            ctx.arc(cx, cy, r, 0, Math.PI * 2)
            ctx.fill()
        }
    }
}
```

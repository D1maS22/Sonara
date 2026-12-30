# Sonara Studio AI & Scripting API (v1.1.0)

**Sonara Studio** is the built-in interactive wallpaper & canvas workshop for Sonara (`CANVAS_API v1.1`).
Launch via `sonara-studio` (or from `Sonara Settings → Visual → Canvas → Studio`).

## 1. CLI & Live IPC Bridge (`sonara-studio-api`)

Entry point: `sonara-studio-api` (wraps `~/.config/hypr/scripts/studio_tool.py api ...`).
When Studio is open, it also attaches automatically to `<hostname>d` BridgeHub on `ws://127.0.0.1:18420` (`sonara-studio`).

| Command | Description |
| :--- | :--- |
| `sonara-studio-api guide [topic]` | Structured map of UI, tools (`Move`/`Scale`/`Test`), hotkeys, 14 layer types, CAVA, Particles, SFX, Hitbox Zones, and DSL. |
| `sonara-studio-api schema` | JSON schema for editable Underlayer presets (`studio.json`). |
| `sonara-studio-api state` | Live telemetry of the open Studio window (`canvasId`, `viewMode`, `underlayerTool`, `layers`, `assets`, errors). |
| `sonara-studio-api apply-preset <canvas_id> [--replace \| --merge]` | Applies a JSON preset from stdin and hot-reloads Studio. |
| `sonara-studio-api add-layer <canvas_id> '<layer_json>'` | Appends a single layer and live-reloads Studio. |
| `sonara-studio-api patch-layer <canvas_id> <idx> '<patch_json>'` | Patches fields or triggers of layer `#idx` and live-reloads Studio. |
| `sonara-studio-api ui '<ui_json>'` | Drives open Studio UI (`viewMode`, `toolMode`, `dockTab`, `rightTab`, `selectLayer`, `setAudioMode`, `resetTime`, `toast`). |

## 2. Coordinate System (Centered Isotropic `%H`)

* Origin `(0, 0)` is always at the exact screen center (`width / 2`, `height / 2`).
* `1` unit = `1%` of screen height (`Y` is always `-50 .. +50`; on 16:9 `X` is `-88.9 .. +88.9`), preserving circular paths and 45° angles across 1080p, 2K, 4K, and ultrawide monitors.
* Y-axis toggle in Inspector: `Y↑ Math` (default, `+Y` up) ↔ `Y↓ Screen` (`+Y` down).
* Mouse variables in DSL (`cursor_x`, `cursor_y`, `click_x`, `click_y`) use the same centered isotropic `%H` grid.

## 3. Layer Types (14) & Z-Order

* **Shapes:** `orb`, `ring`, `rect`, `tri`, `hex`, `star`, `diamond`, `line`, `arc` (`fill` / `outline` / `glow`).
* **Engines:** `cava_ring` (6 modes: `bars`, `mirror`, `led`, `peaks`, `wave`, `radial` + Live PipeWire/Pulse audio), `particles` (4 emitters × 5 shapes + window splash), `text` (GPU `Text` synced with `print()`), `asset` (`+ Obj` PNG/WebP/SVG/GIF), `hitbox` (invisible Trigger Zone with `Rect`/`Circle` shape, custom tag, and `Sense: object | cursor | click | window`).
* **Z-Order:** integer `zLayer` (`-1` always below `0`, `+1` above `0`; list order breaks ties within the same `zLayer`), with true dynamic Z-banding across Canvas, `Text`, and `+ Obj` layers. Change at runtime via `set_layer(id);` or `layer = 1;`.

## 4. Trigger Slots & Virtual Thread DSL

* **Slots:** `onTick`, `onTime` (`ms | s | m`, `From T | Every T`), `onBeat`, `onCursor`, `onClick` (exact layer hitbox), `onWorld`, `onWindow`, `onHitbox`.
* **Scoped Blocks & Coroutines:**
  * `loop(N) { ... }` — repeats only the enclosed block `N` times, then continues.
  * `loop() { ... }` — repeats only the enclosed block infinitely.
  * `if (cond) { ... }` — conditional execution (`bass > 0.6`, `cursor_active`, `has_windows`, `clicked`, `anim_done`, `cursor_y > 10`).
  * `sleep_for(t, s|ms|m);` / `wait(t, s|ms|m);`, `sleep_until(...)`, `wait_until(cond);`, `stop_anim();`.
* **Hitbox Zone Events (`onHitbox` / `onTick`):**
  * `on_pass(zone[, sense]) { ... }` — fires once on enter / first collision (coroutines finish even after exit).
  * `on(zone[, sense]) { ... }` — runs continuously while touching the zone.
  * `on_way(zone[, sense]) { ... }` — fires once on exit.

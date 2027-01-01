# Sonara Studio AI Assistant API (v1.1)

CLI entry point: `sonara-studio-api` (or `python3 ~/.config/hypr/scripts/studio_tool.py api ...`).

## Commands

| Command | Description |
| :--- | :--- |
| `sonara-studio-api guide [topic]` | Map of Studio UI, tools (`Move/Scale/Test`), hotkeys, 14 layer types (incl. `hitbox` & Z-layers), `%H` grid, CAVA, Particles, SFX, and `snake_case` DSL (`proximity(...) { ... }`, `prox()`, `on/on_pass/on_way`, `spawn`, `start_pos`, threads). Topics: `all`, `ui`, `tools`, `hotkeys`, `layers`, `cava`, `particles`, `sfx`, `dsl`. |
| `sonara-studio-api schema` | Exact JSON schema for editable Underlayer presets (`studio.json`, incl. `zLayer`, `hbTag`/`hbSense`, `lifeTime`). |
| `sonara-studio-api state` | Live telemetry of the open Sonara Studio window (`canvasId`, `viewMode`, `underlayerTool`, layers, selected layer, assets, errors). |
| `sonara-studio-api apply-preset <canvas_id> [--replace|--merge]` | Reads preset JSON (`{"summary":"...", "objects":[...]}`) from stdin (or `--file path.json`), normalizes to `snake_case`, auto-synthesizes built-in SFX, compiles `main.qml`, checks sandbox, and live-reloads into Studio. |
| `sonara-studio-api add-layer <canvas_id> '<layer_json>'` | Appends a single layer and live-reloads Studio. |
| `sonara-studio-api patch-layer <canvas_id> <idx> '<patch_json>'` | Patches fields/triggers of layer `#idx` and live-reloads Studio. |
| `sonara-studio-api ui '<ui_json>'` | Drives the open Studio UI live: `viewMode`, `toolMode`, `dockTab`, `rightTab`, `selectLayer`, `openHotkeys`, `openColorPicker`, `setAudioMode`, `resetTime`, `toast`. |

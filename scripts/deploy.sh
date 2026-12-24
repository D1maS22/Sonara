#!/usr/bin/env bash
set -euo pipefail

MODE="link"
DEFAULT_PROFILE="chroma-stack"
SKIP_BUILD=0

while [ $# -gt 0 ]; do
    case "$1" in
        --link) MODE="link" ;;
        --copy) MODE="copy" ;;
        --no-build) SKIP_BUILD=1 ;;
        --profile)
            shift
            DEFAULT_PROFILE="${1:-chroma-stack}"
            ;;
        --chroma) DEFAULT_PROFILE="chroma-stack" ;;
        --quad) DEFAULT_PROFILE="quad-frame" ;;
        --flux) DEFAULT_PROFILE="flux-dial" ;;
        --cyber) DEFAULT_PROFILE="cyber-hud" ;;
        -h|--help)
            echo "Usage: deploy.sh [--link|--copy] [--profile chroma-stack|quad-frame|flux-dial|cyber-hud] [--no-build]"
            exit 0
            ;;
        *)
            echo "Unknown argument: $1" >&2
            exit 1
            ;;
    esac
    shift
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

BIN_DIR="$HOME/.local/bin"
SONARA_CFG="$HOME/.config/sonara"
SONARA_DATA="$HOME/.local/share/sonara"
SONARA_CACHE="$HOME/.cache/sonara"
NITRA_DATA="$HOME/.local/share/nitra"
HYPR_DIR="$HOME/.config/hypr"
HYPR_SCRIPTS="$HYPR_DIR/scripts"
QS_DIR="$HOME/.config/quickshell"
CANVAS_DIR="$HOME/.config/quickshell-canvas"

mkdir -p "$BIN_DIR" "$SONARA_CFG" "$SONARA_DATA" "$SONARA_CACHE" "$NITRA_DATA" \
         "$HYPR_DIR" "$HYPR_SCRIPTS" "$QS_DIR/profiles" "$CANVAS_DIR" \
         "$HOME/.config/mako" "$HOME/.config/matugen" \
         "$HOME/Pictures/Wallpapers" "$HOME/Videos/WP_Videos" \
         "$HOME/Pictures/ThemesIcons" "$HOME/Pictures/CanvasPreviews"

place_item() {
    local src="$1"
    local dst="$2"
    rm -rf "$dst"
    if [ "$MODE" = "link" ]; then
        ln -s "$src" "$dst"
    else
        cp -a "$src" "$dst"
    fi
}

echo "[1/6] Building native C++ core (sonara-bridged + nitrad)..."
if [ "$SKIP_BUILD" -eq 0 ]; then
    cmake -S "$REPO_DIR/core/sonara-bridged" -B /tmp/sonara-bridged-build -DCMAKE_BUILD_TYPE=Release
    cmake --build /tmp/sonara-bridged-build -j"$(nproc)"
    install -m 755 /tmp/sonara-bridged-build/sonara-bridged "$HYPR_SCRIPTS/sonara-bridged"

    make -C "$REPO_DIR/core/sonara-daemon" -j"$(nproc)"
    install -m 755 "$REPO_DIR/core/sonara-daemon/nitrad" "$HYPR_SCRIPTS/nitrad"
    rm -f "$REPO_DIR/core/sonara-daemon/nitrad"
else
    echo "      Skipped (--no-build)"
fi

echo "[2/6] Installing CLI utilities ($MODE)..."
place_item "$REPO_DIR/scripts/sonara-theme" "$BIN_DIR/sonara-theme"
place_item "$REPO_DIR/scripts/sonara-wallpaper" "$BIN_DIR/sonara-wallpaper"
for sc in "$REPO_DIR/configs/hypr/scripts"/*; do
    [ -f "$sc" ] || continue
    place_item "$sc" "$HYPR_SCRIPTS/$(basename "$sc")"
done
ln -sfn "$HYPR_SCRIPTS/sonara-settings" "$BIN_DIR/sonara-settings"

echo "[3/6] Deploying Quickshell core, 4 profiles, sonara-settings & canvases..."
place_item "$REPO_DIR/configs/quickshell/shell.qml" "$QS_DIR/shell.qml"
place_item "$REPO_DIR/configs/quickshell/core" "$QS_DIR/core"
for prof in "$REPO_DIR/configs/quickshell/profiles"/*; do
    [ -d "$prof" ] || continue
    place_item "$prof" "$QS_DIR/profiles/$(basename "$prof")"
done
if [ ! -e "$QS_DIR/profiles/active" ]; then
    ln -sfn "$QS_DIR/profiles/$DEFAULT_PROFILE" "$QS_DIR/profiles/active"
fi

place_item "$REPO_DIR/configs/sonara-settings" "$HOME/.config/sonara-settings"

for cv in "$REPO_DIR/configs/quickshell-canvas"/*; do
    [ -d "$cv" ] || continue
    place_item "$cv" "$CANVAS_DIR/$(basename "$cv")"
done

if [ -d "$REPO_DIR/configs/ThemesIcons" ]; then
    for img in "$REPO_DIR/configs/ThemesIcons"/*; do
        [ -f "$img" ] || continue
        [ -f "$HOME/Pictures/ThemesIcons/$(basename "$img")" ] || cp -a "$img" "$HOME/Pictures/ThemesIcons/"
    done
fi
if [ -d "$REPO_DIR/configs/CanvasPreviews" ]; then
    for img in "$REPO_DIR/configs/CanvasPreviews"/*; do
        [ -f "$img" ] || continue
        [ -f "$HOME/Pictures/CanvasPreviews/$(basename "$img")" ] || cp -a "$img" "$HOME/Pictures/CanvasPreviews/"
    done
fi

echo "[4/6] Deploying Hyprland, Mako & Matugen..."
place_item "$REPO_DIR/configs/hypr/hyprland.lua" "$HYPR_DIR/hyprland.lua"
[ -f "$REPO_DIR/configs/hypr/hyprlock.conf" ] && place_item "$REPO_DIR/configs/hypr/hyprlock.conf" "$HYPR_DIR/hyprlock.conf"
[ -f "$REPO_DIR/configs/mako/config" ] && [ ! -f "$HOME/.config/mako/config" ] && cp -a "$REPO_DIR/configs/mako/config" "$HOME/.config/mako/config"
[ -d "$REPO_DIR/configs/matugen" ] && place_item "$REPO_DIR/configs/matugen" "$HOME/.config/matugen"

# Автодетект NVIDIA для gpu.lua (в ВМ/AMD/Intel остаётся пустым)
if [ ! -f "$HYPR_DIR/gpu.lua" ]; then
    if command -v lspci >/dev/null 2>&1 && lspci | grep -qi nvidia; then
        cat > "$HYPR_DIR/gpu.lua" <<'EOF'
hl.env("LIBVA_DRIVER_NAME", "nvidia")
hl.env("__GLX_VENDOR_LIBRARY_NAME", "nvidia")
EOF
    else
        echo "-- Auto-detected non-NVIDIA / VM GPU" > "$HYPR_DIR/gpu.lua"
    fi
fi

echo "[5/6] Initializing locales & user defaults (non-destructive)..."
place_item "$REPO_DIR/defaults/locales" "$SONARA_DATA/locales"

[ -f "$SONARA_CACHE/colors.scss" ] || cp "$REPO_DIR/defaults/colors.scss" "$SONARA_CACHE/colors.scss"
[ -f "$HYPR_DIR/colors.lua" ] || cp "$REPO_DIR/defaults/colors.lua" "$HYPR_DIR/colors.lua"
[ -f "$HYPR_DIR/hyprlock-colors.conf" ] || cp "$REPO_DIR/defaults/hyprlock-colors.conf" "$HYPR_DIR/hyprlock-colors.conf"

for f in state.json ai_mode.json lang; do
    [ -f "$SONARA_CFG/$f" ] || cp "$REPO_DIR/defaults/sonara/$f" "$SONARA_CFG/$f"
done

for f in persona.json instructions.md system_protocol.txt live_protocol.txt providers.json daemon.json; do
    [ -f "$NITRA_DATA/$f" ] || cp "$REPO_DIR/defaults/nitra/$f" "$NITRA_DATA/$f"
done
[ -f "$NITRA_DATA/.env" ] || { cp "$REPO_DIR/defaults/nitra/.env.example" "$NITRA_DATA/.env"; chmod 600 "$NITRA_DATA/.env"; }

echo "[6/6] Ensuring ~/.local/bin is on PATH..."
if command -v fish >/dev/null 2>&1; then
    fish -c 'fish_add_path -g "$HOME/.local/bin"' >/dev/null 2>&1 || true
fi
if ! grep -q '$HOME/.local/bin' "$HOME/.bash_profile" 2>/dev/null; then
    printf '\nexport PATH="$HOME/.local/bin:$PATH"\n' >> "$HOME/.bash_profile"
fi

echo "Done ($MODE). Active profile: $(basename "$(readlink -f "$QS_DIR/profiles/active")")"

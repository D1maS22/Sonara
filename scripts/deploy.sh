#!/usr/bin/env bash
set -euo pipefail

MODE="link"
DEFAULT_PROFILE="chroma-stack"
AI_DAEMON=""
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
        --daemon)
            shift
            AI_DAEMON="${1:-}"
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
         "$HOME/Pictures/ThemesIcons" "$HOME/Pictures/CanvasPreviews" \
         "$HOME/.local/share/applications" "$HOME/.local/share/icons/hicolor/scalable/apps"

place_item() {
    local src="$1"
    local dst="$2"
    mkdir -p "$(dirname "$dst")"
    if [ "$MODE" = "link" ]; then
        if [ -d "$dst" ] && [ ! -L "$dst" ]; then
            rm -rf "$dst"
            ln -s "$src" "$dst"
        else
            local tmp="${dst}.tmp.$$"
            ln -sfn "$src" "$tmp"
            mv -Tf "$tmp" "$dst"
        fi
    else
        if [ -f "$src" ] && [ ! -d "$dst" ]; then
            local tmp="${dst}.tmp.$$"
            cp -a "$src" "$tmp"
            mv -f "$tmp" "$dst"
        else
            rm -rf "$dst"
            cp -a "$src" "$dst"
        fi
    fi
}

resolve_daemon_name() {
    if [ -n "${AI_DAEMON:-}" ]; then
        printf "%s" "$AI_DAEMON"
        return
    fi
    local from_persona=""
    if [ -f "$NITRA_DATA/persona.json" ]; then
        from_persona="$(python3 -c 'import json, sys; d=json.load(open(sys.argv[1], encoding="utf-8")); v=str(d.get("daemon_name","") or "").strip(); print("" if v in ("","auto") else v)' "$NITRA_DATA/persona.json" 2>/dev/null || true)"
    fi
    if [ -n "$from_persona" ]; then
        printf "%s" "$from_persona"
        return
    fi
    local raw clean low
    raw="$(hostname 2>/dev/null || cat /etc/hostname 2>/dev/null || echo "")"
    raw="${raw%%.*}"
    clean="$(printf "%s" "$raw" | tr -cd "a-zA-Z0-9_-")"
    low="${clean,,}"
    case "$low" in
        ""|localhost|archlinux|archiso|arch|linux|unknown) printf "sonarad" ;;
        *d) printf "%s" "$low" ;;
        *) printf "%sd" "$low" ;;
    esac
}
AI_DAEMON="$(resolve_daemon_name)"

echo "[1/6] Building native C++ core (sonara-bridged + ${AI_DAEMON})..."
if [ "$SKIP_BUILD" -eq 0 ]; then
    cmake -S "$REPO_DIR/core/sonara-bridged" -B /tmp/sonara-bridged-build -DCMAKE_BUILD_TYPE=Release
    cmake --build /tmp/sonara-bridged-build -j"$(nproc)"
    install -m 755 /tmp/sonara-bridged-build/sonara-bridged "$HYPR_SCRIPTS/sonara-bridged"

    make -C "$REPO_DIR/core/sonara-daemon" TARGET="$AI_DAEMON" -j"$(nproc)"
    install -m 755 "$REPO_DIR/core/sonara-daemon/$AI_DAEMON" "$HYPR_SCRIPTS/$AI_DAEMON"
    ln -sfn "$HYPR_SCRIPTS/$AI_DAEMON" "$BIN_DIR/$AI_DAEMON"
    rm -f "$REPO_DIR/core/sonara-daemon/$AI_DAEMON"
else
    echo "      Skipped (--no-build)"
fi

echo "[2/6] Installing CLI utilities ($MODE)..."
place_item "$REPO_DIR/scripts/sonara-theme" "$BIN_DIR/sonara-theme"
place_item "$REPO_DIR/scripts/sonara-wallpaper" "$BIN_DIR/sonara-wallpaper"
[ -f "$REPO_DIR/scripts/sonara-studio" ] && place_item "$REPO_DIR/scripts/sonara-studio" "$BIN_DIR/sonara-studio"
[ -f "$REPO_DIR/scripts/sonara-studio-api" ] && place_item "$REPO_DIR/scripts/sonara-studio-api" "$BIN_DIR/sonara-studio-api"
for sc in "$REPO_DIR/configs/hypr/scripts"/*; do
    [ -f "$sc" ] || continue
    place_item "$sc" "$HYPR_SCRIPTS/$(basename "$sc")"
done
ln -sfn "$HYPR_SCRIPTS/sonara-settings" "$BIN_DIR/sonara-settings"
ln -sfn "$HYPR_SCRIPTS/sonaractl" "$BIN_DIR/sonaractl"

echo "[3/6] Deploying Quickshell core, 4 profiles, sonara-settings & canvases..."
place_item "$REPO_DIR/configs/quickshell/shell.qml" "$QS_DIR/shell.qml"
place_item "$REPO_DIR/configs/quickshell/core" "$QS_DIR/core"
for prof in "$REPO_DIR/configs/quickshell/profiles"/*; do
    [ -d "$prof" ] || continue
    place_item "$prof" "$QS_DIR/profiles/$(basename "$prof")"
done
ln -sfn "$QS_DIR/profiles/$DEFAULT_PROFILE" "$QS_DIR/profiles/active"

place_item "$REPO_DIR/configs/sonara-settings" "$HOME/.config/sonara-settings"
[ -d "$REPO_DIR/configs/sonara-studio" ] && place_item "$REPO_DIR/configs/sonara-studio" "$HOME/.config/sonara-studio"
if [ -f "$REPO_DIR/defaults/applications/sonara-studio.desktop" ]; then
    place_item "$REPO_DIR/defaults/applications/sonara-studio.desktop" "$HOME/.local/share/applications/sonara-studio.desktop"
fi
if [ -f "$REPO_DIR/defaults/icons/sonara-studio.svg" ]; then
    place_item "$REPO_DIR/defaults/icons/sonara-studio.svg" "$HOME/.local/share/icons/hicolor/scalable/apps/sonara-studio.svg"
fi
command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$HOME/.local/share/applications" >/dev/null 2>&1 || true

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

# sonara-default-wallpapers
if [ -z "$(find "$HOME/Pictures/Wallpapers" -maxdepth 1 -type f \( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.webp' \) -print -quit 2>/dev/null)" ]; then
    for hdir in /usr/share/hypr /usr/share/hyprland; do
        [ -d "$hdir" ] || continue
        for hw in "$hdir"/wall[0-9]*.png "$hdir"/wall[0-9]*.jpg "$hdir"/wall[0-9]*.webp; do
            [ -f "$hw" ] || continue
            cp -n "$hw" "$HOME/Pictures/Wallpapers/" 2>/dev/null || true
        done
    done
fi

place_item "$REPO_DIR/defaults/locales" "$SONARA_DATA/locales"

[ -f "$SONARA_CACHE/colors.scss" ] || cp "$REPO_DIR/defaults/colors.scss" "$SONARA_CACHE/colors.scss"
[ -f "$HYPR_DIR/colors.lua" ] || cp "$REPO_DIR/defaults/colors.lua" "$HYPR_DIR/colors.lua"
[ -f "$HYPR_DIR/hyprlock-colors.conf" ] || cp "$REPO_DIR/defaults/hyprlock-colors.conf" "$HYPR_DIR/hyprlock-colors.conf"

# sonara-lock-picker-deploy
mkdir -p "$HYPR_DIR/hyprlock"
if [ -d "$REPO_DIR/configs/hypr/hyprlock" ]; then
    for lprof in "$REPO_DIR/configs/hypr/hyprlock"/*.conf; do
        [ -f "$lprof" ] || continue
        place_item "$lprof" "$HYPR_DIR/hyprlock/$(basename "$lprof")"
    done
    if [ -f "$HYPR_DIR/hyprlock/$DEFAULT_PROFILE.conf" ]; then
        ln -sfn "$HYPR_DIR/hyprlock/$DEFAULT_PROFILE.conf" "$HYPR_DIR/hyprlock/active.conf"
    fi
fi
if [ -x "$HYPR_SCRIPTS/sonara-lock-info" ]; then
    "$HYPR_SCRIPTS/sonara-lock-info" sync-i18n >/dev/null 2>&1 || true
fi

for f in state.json ai_mode.json lang; do
    [ -f "$SONARA_CFG/$f" ] || cp "$REPO_DIR/defaults/sonara/$f" "$SONARA_CFG/$f"
done

for f in persona.json instructions.md system_protocol.txt live_protocol.txt providers.json daemon.json; do
    [ -f "$NITRA_DATA/$f" ] || cp "$REPO_DIR/defaults/nitra/$f" "$NITRA_DATA/$f"
done
[ -f "$NITRA_DATA/.env" ] || { cp "$REPO_DIR/defaults/nitra/.env.example" "$NITRA_DATA/.env"; chmod 600 "$NITRA_DATA/.env"; }
chmod +x "$HYPR_SCRIPTS"/*.sh "$HYPR_SCRIPTS"/sonaractl "$HYPR_SCRIPTS"/sonara-lock-info "$HYPR_SCRIPTS"/studio_tool.py 2>/dev/null || true

echo "[6/6] Ensuring ~/.local/bin is on PATH..."
if command -v fish >/dev/null 2>&1; then
    fish -c 'fish_add_path -g "$HOME/.local/bin"' >/dev/null 2>&1 || true
fi
if ! grep -q '$HOME/.local/bin' "$HOME/.bash_profile" 2>/dev/null; then
    printf '\nexport PATH="$HOME/.local/bin:$PATH"\n' >> "$HOME/.bash_profile"
fi

if [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ] && command -v hyprctl >/dev/null 2>&1; then
    hyprctl reload >/dev/null 2>&1 || true
fi

echo "Done ($MODE). Active profile: $(basename "$(readlink -f "$QS_DIR/profiles/active")")"

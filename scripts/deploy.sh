#!/usr/bin/env bash
set -euo pipefail

MODE="link"
DEFAULT_THEME="cyber-hud"

for arg in "$@"; do
    case "$arg" in
        --link) MODE="link" ;;
        --copy) MODE="copy" ;;
        --quad) DEFAULT_THEME="quad-frame" ;;
        --cyber) DEFAULT_THEME="cyber-hud" ;;
        -h|--help)
            echo "Использование: deploy.sh [--link|--copy] [--cyber|--quad]"
            exit 0
            ;;
    esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

BIN_DIR="$HOME/.local/bin"
DATA_DIR="$HOME/.local/share/sonara"
CACHE_DIR="$HOME/.cache/sonara"
HYPR_DIR="$HOME/.config/hypr"
PROFILES_DIR="$HOME/.config/quickshell-profiles"

mkdir -p "$BIN_DIR" "$DATA_DIR" "$CACHE_DIR" "$HYPR_DIR" "$PROFILES_DIR"          "$HOME/Pictures/Wallpapers" "$HOME/Videos/Wallpapers"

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

echo "[1/5] Сборка sonara-ambi..."
if [ -f "$REPO_DIR/core/edge_ambi/Makefile" ]; then
    make -C "$REPO_DIR/core/edge_ambi"
    install -m 755 "$REPO_DIR/core/edge_ambi/sonara-ambi" "$BIN_DIR/sonara-ambi"
fi

echo "[2/5] Раскладка core/bridge и утилит ($MODE)..."
place_item "$REPO_DIR/core/bridge" "$DATA_DIR/bridge"
place_item "$REPO_DIR/scripts/sonara-theme" "$BIN_DIR/sonara-theme"
place_item "$REPO_DIR/scripts/sonara-wallpaper" "$BIN_DIR/sonara-wallpaper"

echo "[3/5] Раскладка профилей Quickshell и Hyprland..."
for prof in "$REPO_DIR/configs/quickshell-profiles"/*; do
    [ -d "$prof" ] || continue
    place_item "$prof" "$PROFILES_DIR/$(basename "$prof")"
done

if [ ! -e "$HOME/.config/quickshell" ]; then
    ln -s "$PROFILES_DIR/$DEFAULT_THEME" "$HOME/.config/quickshell"
fi

# Линкуем hyprland.lua точечно, чтобы colors.lua от matugen не пачкал Git
if [ -f "$REPO_DIR/configs/hypr/hyprland.lua" ]; then
    place_item "$REPO_DIR/configs/hypr/hyprland.lua" "$HYPR_DIR/hyprland.lua"
fi
if [ -d "$REPO_DIR/configs/hypr/scripts" ]; then
    place_item "$REPO_DIR/configs/hypr/scripts" "$HYPR_DIR/scripts"
fi

echo "[4/5] Инициализация локалей и стартовых данных (без перезаписи пользовательских)..."
if [ -d "$REPO_DIR/defaults/locales" ]; then
    place_item "$REPO_DIR/defaults/locales" "$DATA_DIR/locales"
elif [ -d "$REPO_DIR/locales" ]; then
    place_item "$REPO_DIR/locales" "$DATA_DIR/locales"
fi

[ -f "$DATA_DIR/persona.json" ] || cp "$REPO_DIR/defaults/persona.json" "$DATA_DIR/persona.json"
[ -f "$CACHE_DIR/colors.scss" ] || cp "$REPO_DIR/defaults/colors.scss" "$CACHE_DIR/colors.scss"
[ -f "$HYPR_DIR/colors.lua" ] || cp "$REPO_DIR/defaults/colors.lua" "$HYPR_DIR/colors.lua"

echo "[5/5] Проверка PATH..."
if command -v fish >/dev/null 2>&1; then
    fish -c 'fish_add_path -g "$HOME/.local/bin"' >/dev/null 2>&1 || true
fi
if ! grep -q '$HOME/.local/bin' "$HOME/.bash_profile" 2>/dev/null; then
    printf '\nexport PATH="$HOME/.local/bin:$PATH"\n' >> "$HOME/.bash_profile"
fi

echo "Готово ($MODE). Активный профиль: $(readlink -f "$HOME/.config/quickshell")"

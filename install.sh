#!/usr/bin/env bash
set -euo pipefail

# Sonara v1.1.0 Installer for Arch Linux
# Usage: ./install.sh [--copy|--link] [--yes] [--skip-pkgs] [--no-ai]

MODE="copy"
AUTO_YES=0
SKIP_PKGS=0
FORCE_NO_AI=0

while [ $# -gt 0 ]; do
    case "$1" in
        --copy) MODE="copy" ;;
        --link) MODE="link" ;;
        -y|--yes) AUTO_YES=1 ;;
        --skip-pkgs) SKIP_PKGS=1 ;;
        --no-ai) FORCE_NO_AI=1 ;;
        -h|--help)
            cat <<EOF
Sonara Installer (Arch Linux)

Usage: ./install.sh [options]
  --copy        Copy configs to ~/.config (default, standalone)
  --link        Symlink configs from repo (developer / VM mode)
  -y, --yes     Non-interactive mode (use defaults)
  --skip-pkgs   Skip pacman / AUR package installation
  --no-ai       Install in AI-Free mode (Clipboard & Notes instead of AI)
EOF
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            exit 1
            ;;
    esac
    shift
done

if [ "${EUID:-$(id -u)}" -eq 0 ]; then
    echo "Error: do not run install.sh as root. Run as your regular user (sudo will be used where needed)." >&2
    exit 1
fi

if [ ! -f /etc/arch-release ]; then
    echo "Warning: /etc/arch-release not found. Sonara is built and tested for Arch Linux."
    if [ "$AUTO_YES" -eq 0 ]; then
        read -rp "Continue anyway? [y/N]: " ans
        [[ "${ans,,}" == "y" ]] || exit 1
    fi
fi

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

C_ACC="\033[1;35m"
C_OK="\033[1;32m"
C_DIM="\033[0;90m"
C_RST="\033[0m"

banner() {
    echo ""
    echo -e "${C_ACC}╔══════════════════════════════════════════════════════╗${C_RST}"
    echo -e "${C_ACC}║                  S O N A R A  v1.1.0                 ║${C_RST}"
    echo -e "${C_ACC}║     Modular Wayland Desktop Shell for Hyprland       ║${C_RST}"
    echo -e "${C_ACC}╚══════════════════════════════════════════════════════╝${C_RST}"
    echo ""
}

resolve_default_ai_name() {
    local raw clean low
    raw="$(hostname 2>/dev/null || cat /etc/hostname 2>/dev/null || echo "")"
    raw="${raw%%.*}"
    clean="$(printf "%s" "$raw" | tr -cd "a-zA-Z0-9_-")"
    low="${clean,,}"
    case "$low" in
        ""|localhost|archlinux|archiso|arch|linux|unknown)
            echo "Sonara"
            ;;
        *)
            echo "${clean^}"
            ;;
    esac
}

make_daemon_name() {
    local low
    low="$(printf "%s" "$1" | tr -cd "a-zA-Z0-9_-" | tr "A-Z" "a-z")"
    [ -z "$low" ] && low="sonara"
    if [[ "$low" != *d ]]; then
        low="${low}d"
    fi
    echo "$low"
}

make_badge() {
    local ch
    ch="$(printf "%s" "$1" | tr -cd "a-zA-Z0-9" | head -c 1 | tr "a-z" "A-Z")"
    [ -z "$ch" ] && ch="S"
    echo "{${ch}}"
}

banner

# -----------------------------------------------------------------------------
# 1. Interactive preferences
# -----------------------------------------------------------------------------
CHOSEN_LANG="en"
CHOSEN_PROFILE="chroma-stack"
AI_ENABLED=1
AI_NAME="$(resolve_default_ai_name)"
AI_CUSTOM_NAME=0

if [ "$FORCE_NO_AI" -eq 1 ]; then
    AI_ENABLED=0
fi

if [ "$AUTO_YES" -eq 0 ]; then
    LANG_CODES=()
    LANG_LABELS=()
    for _cand in "$REPO_DIR/defaults/locales/en.json" "$REPO_DIR/defaults/locales"/*.json; do
        [ -f "$_cand" ] || continue
        _code="$(basename "$_cand" .json)"
        _seen_flag=0
        for _seen in "${LANG_CODES[@]}"; do
            [ "$_seen" = "$_code" ] && _seen_flag=1 && break
        done
        [ "$_seen_flag" -eq 1 ] && continue
        _lbl="$(sed -n 's/^[[:space:]]*"meta_lang_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$_cand" | head -n 1)"
        [ -z "$_lbl" ] && _lbl="$_code"
        LANG_CODES+=("$_code")
        LANG_LABELS+=("$_lbl")
    done
    if [ "${#LANG_CODES[@]}" -eq 0 ]; then
        LANG_CODES=("en")
        LANG_LABELS=("English (en)")
    fi

    LANG_CODES=()
    LANG_LABELS=()
    for _cand in "$REPO_DIR/defaults/locales/en.json" "$REPO_DIR/defaults/locales"/*.json; do
        [ -f "$_cand" ] || continue
        _code="$(basename "$_cand" .json)"
        _seen_flag=0
        for _seen in "${LANG_CODES[@]}"; do
            [ "$_seen" = "$_code" ] && _seen_flag=1 && break
        done
        [ "$_seen_flag" -eq 1 ] && continue
        _lbl="$(sed -n 's/^[[:space:]]*"meta_lang_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$_cand" | head -n 1)"
        [ -z "$_lbl" ] && _lbl="$_code"
        LANG_CODES+=("$_code")
        LANG_LABELS+=("$_lbl")
    done
    if [ "${#LANG_CODES[@]}" -eq 0 ]; then
        LANG_CODES=("en")
        LANG_LABELS=("English (en)")
    fi

    echo -e "${C_ACC}[1/3] Interface language:${C_RST}"
    for _i in "${!LANG_CODES[@]}"; do
        _num=$((_i + 1))
        if [ "$_num" -eq 1 ]; then
            printf "  %2d) %s [default]\n" "$_num" "${LANG_LABELS[$_i]}"
        else
            printf "  %2d) %s\n" "$_num" "${LANG_LABELS[$_i]}"
        fi
    done
    read -rp "Select [1-${#LANG_CODES[@]}]: " lang_choice
    lang_choice="${lang_choice:-1}"
    if [[ "$lang_choice" =~ ^[0-9]+$ ]] && [ "$lang_choice" -ge 1 ] && [ "$lang_choice" -le "${#LANG_CODES[@]}" ]; then
        CHOSEN_LANG="${LANG_CODES[$((lang_choice - 1))]}"
    else
        CHOSEN_LANG="${LANG_CODES[0]}"
    fi

    if [ "$FORCE_NO_AI" -eq 0 ]; then
        echo ""
        echo -e "${C_ACC}[3/3] Optional built-in AI companion (BYOK / local Ollama):${C_RST}"
        echo -e "${C_DIM}  Sonara works 100% without AI — if disabled, Clipboard & Notes are shown instead.${C_RST}"
        read -rp "Enable AI companion? [Y/n]: " ai_ans
        if [[ "${ai_ans,,}" == "n" || "${ai_ans,,}" == "no" ]]; then
            AI_ENABLED=0
        else
            AI_ENABLED=1
            DEF_DAEMON="$(make_daemon_name "$AI_NAME")"
            echo -e "${C_DIM}  By default, the system AI inherits your machine hostname (${AI_NAME} / ${DEF_DAEMON}) so it feels native to your system.${C_RST}"
            read -rp "AI name [${AI_NAME}] (Enter to keep, or type custom name): " custom_ai
            if [ -n "${custom_ai// }" ]; then
                AI_NAME="${custom_ai// }"
                AI_CUSTOM_NAME=1
            fi
        fi
    fi
fi

AI_DAEMON="$(make_daemon_name "$AI_NAME")"
AI_BADGE="$(make_badge "$AI_NAME")"

echo ""
echo -e "${C_OK}Summary:${C_RST}"
echo "  Mode:     $MODE"
echo "  Language: $CHOSEN_LANG"
echo "  Profile:  $CHOSEN_PROFILE"
if [ "$AI_ENABLED" -eq 1 ]; then
    echo "  AI:       enabled (${AI_NAME} ${AI_BADGE} / ${AI_DAEMON})"
else
    echo "  AI:       disabled (AI-Free mode: Clipboard & Notes)"
fi
echo ""

if [ "$AUTO_YES" -eq 0 ]; then
    read -rp "Proceed with installation? [Y/n]: " go_ans
    if [[ "${go_ans,,}" == "n" || "${go_ans,,}" == "no" ]]; then
        echo "Cancelled."
        exit 0
    fi
fi

# -----------------------------------------------------------------------------
# 2. Packages (pacman + AUR)
# -----------------------------------------------------------------------------
if [ "$SKIP_PKGS" -eq 0 ]; then
    echo -e "${C_ACC}==> Installing official packages (packages/base.txt)...${C_RST}"
    mapfile -t BASE_PKGS < <(grep -vE "^\s*(#|$)" "$REPO_DIR/packages/base.txt")
    sudo pacman -Syu --needed --noconfirm "${BASE_PKGS[@]}"

    AUR_HELPER=""
    if command -v yay >/dev/null 2>&1; then
        AUR_HELPER="yay"
    elif command -v paru >/dev/null 2>&1; then
        AUR_HELPER="paru"
    else
        echo -e "${C_ACC}==> Installing yay-bin (AUR helper)...${C_RST}"
        rm -rf /tmp/yay-bin-sonara
        git clone https://aur.archlinux.org/yay-bin.git /tmp/yay-bin-sonara
        (cd /tmp/yay-bin-sonara && makepkg -si --noconfirm)
        rm -rf /tmp/yay-bin-sonara
        AUR_HELPER="yay"
    fi

    echo -e "${C_ACC}==> Installing AUR packages (packages/aur.txt) via ${AUR_HELPER}...${C_RST}"
    mapfile -t AUR_PKGS < <(grep -vE "^\s*(#|$)" "$REPO_DIR/packages/aur.txt")
    "$AUR_HELPER" -S --needed --noconfirm "${AUR_PKGS[@]}"

    echo -e "${C_ACC}==> Enabling system services...${C_RST}"
    sudo systemctl enable --now NetworkManager 2>/dev/null || true
    sudo systemctl enable --now bluetooth 2>/dev/null || true
    sudo systemctl enable --now power-profiles-daemon 2>/dev/null || true
else
    echo -e "${C_DIM}==> Skipping package installation (--skip-pkgs)${C_RST}"
fi

# -----------------------------------------------------------------------------
# 3. Deploy core, configs, profiles & build C++ daemons
# -----------------------------------------------------------------------------
echo -e "${C_ACC}==> Deploying Sonara (${MODE}, profile=${CHOSEN_PROFILE})...${C_RST}"
"$REPO_DIR/scripts/deploy.sh" "--${MODE}" --profile "$CHOSEN_PROFILE" --daemon "$AI_DAEMON"

# -----------------------------------------------------------------------------
# 4. Apply installer choices (language, AI mode, <hostname>d symlink, starter canvas)
# -----------------------------------------------------------------------------
mkdir -p "$HOME/.config/sonara" "$HOME/.cache" "$HOME/.local/bin" "$HOME/.local/share/nitra"

printf "%s\n" "$CHOSEN_LANG" > "$HOME/.config/sonara/lang"
# sonara-lock-sync-install
if [ -x "$HOME/.config/hypr/scripts/sonara-lock-info" ]; then
    "$HOME/.config/hypr/scripts/sonara-lock-info" switch "$CHOSEN_PROFILE" >/dev/null 2>&1 || true
fi

python3 - "$CHOSEN_PROFILE" "$AI_ENABLED" "$AI_CUSTOM_NAME" "$AI_NAME" "$AI_BADGE" "$AI_DAEMON" <<'PY'
import json, pathlib, sys

prof, ai_en, custom_ai, ai_name, ai_badge, ai_daemon = sys.argv[1:7]
ai_enabled = (ai_en == "1")

st_p = pathlib.Path.home() / ".config/sonara/state.json"
st = {}
if st_p.is_file():
    try:
        st = json.loads(st_p.read_text(encoding="utf-8"))
        if not isinstance(st, dict):
            st = {}
    except Exception:
        st = {}
st["activeProfile"] = prof
st["aiEnabled"] = ai_enabled
st_p.write_text(json.dumps(st, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

if custom_ai == "1":
    per_p = pathlib.Path.home() / ".local/share/nitra/persona.json"
    per = {}
    if per_p.is_file():
        try:
            per = json.loads(per_p.read_text(encoding="utf-8"))
            if not isinstance(per, dict):
                per = {}
        except Exception:
            per = {}
    per["name"] = ai_name
    per["badge"] = ai_badge
    per["daemon_name"] = ai_daemon
    per_p.write_text(json.dumps(per, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
PY

if [ "$AI_ENABLED" -eq 1 ] && [ -x "$HOME/.config/hypr/scripts/${AI_DAEMON}" ]; then
    ln -sfn "$HOME/.config/hypr/scripts/${AI_DAEMON}" "$HOME/.local/bin/${AI_DAEMON}"
fi

# Set starter interactive canvas if user has no wallpaper/canvas configured yet
if [ ! -f "$HOME/.cache/qs_canvas_wp" ] && [ ! -f /tmp/qs_wp_current ]; then
    printf "constellation" > "$HOME/.cache/qs_canvas_wp"
fi

echo ""
echo -e "${C_OK}✓ Sonara v1.1.0 installed successfully!${C_RST}"
echo ""
echo "Quick start:"
echo "  • Launch Hyprland from TTY:  start-hyprland  (or Hyprland)"
echo "  • Control CLI:               sonaractl status | theme | color | power | settings | ai"
echo "  • Open Settings GUI:         sonaractl settings"
echo "  • Open Sonara Studio:        sonara-studio  (2D/QML wallpaper & canvas editor)"
if [ "$AI_ENABLED" -eq 1 ]; then
    echo "  • AI daemon:                 ${AI_DAEMON} (add API keys or Ollama in Settings -> AI & Memory)"
fi
echo ""

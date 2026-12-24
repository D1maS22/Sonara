#!/usr/bin/env bash
PID_FILE="/tmp/nitra_voice.pid"
WAV_FILE="/tmp/nitra_voice.wav"

hud_msg() {
    printf '%s|%s|%s|%s\n' "$(date +%s%N)" "$1" "$2" "$3" > /tmp/qs_hud
}

# Находим реальный физический микрофон, жестко отсекая любые .monitor
get_real_mic() {
    local def_src
    def_src=$(pactl get-default-source 2>/dev/null)
    if [[ -n "$def_src" && "$def_src" != *.monitor ]]; then
        echo "$def_src"
        return
    fi
    pactl list short sources 2>/dev/null | awk '$2 !~ /\.monitor$/ {print $2; exit}'
}

stop_rec() {
    if [ -f "$PID_FILE" ]; then
        local pid
        pid=$(cat "$PID_FILE" 2>/dev/null)
        rm -f "$PID_FILE"
        if [ -n "$pid" ]; then
            kill -INT "$pid" 2>/dev/null
            for _ in {1..12}; do
                kill -0 "$pid" 2>/dev/null || break
                sleep 0.03
            done
            kill -9 "$pid" 2>/dev/null
        fi
    fi
}

case "$1" in
    start_live)
        stop_rec
        rm -f "$WAV_FILE"
        printf '[DIALOG_START]' | nc -U /tmp/nitra.sock >/dev/null 2>&1
        ;;

    stop_live)
        stop_rec
        printf '[DIALOG_STOP]' | nc -U /tmp/nitra.sock >/dev/null 2>&1
        ;;

    ptt_start)
        stop_rec
        rm -f "$WAV_FILE"
        # Не шлём key_hold здесь — submap_pick из hyprland.lua уже выставил удержание без гонки

        MIC_SRC=$(get_real_mic)
        if command -v parec >/dev/null 2>&1; then
            parec --client-name="Sonara Voice" --stream-name="Рация" \
                  ${MIC_SRC:+--device="$MIC_SRC"} \
                  --format=s16le --rate=16000 --channels=1 --file-format=wav "$WAV_FILE" >/dev/null 2>&1 &
        else
            pw-record ${MIC_SRC:+--target="$MIC_SRC"} --format=s16 --rate=16000 --channels=1 "$WAV_FILE" >/dev/null 2>&1 &
        fi
        echo $! > "$PID_FILE"
        ;;

    ptt_stop)
        stop_rec
        if [ -f "$WAV_FILE" ] && [ "$(stat -c%s "$WAV_FILE" 2>/dev/null || echo 0)" -gt 3000 ]; then
            hud_msg "key_hold_clear" "{S}" "Голос отправлен"
            printf '[VOICE]%s' "$WAV_FILE" | nc -U /tmp/nitra.sock >/dev/null 2>&1
        else
            hud_msg "key_hold_clear" "{S}" "Отмена (пустая запись)"
        fi
        ;;
esac

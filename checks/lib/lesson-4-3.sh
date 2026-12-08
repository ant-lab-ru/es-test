#!/usr/bin/env bash
set -u
LIB="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$LIB/report.sh"
. "$LIB/build.sh"
. "$LIB/code.sh"
. "$LIB/firmware.sh"
. "$LIB/device.sh"
. "$LIB/exchange.sh"

fw_start "Задание $CHECKS_TASK — $LESSON_TITLE" 431-display "${1:-.}" "${2:-}"
stage="${CHECKS_TASK##*.}"
scripts="$FW_SRC/scripts"
script="$scripts/check-4-3-$stage.py"

if [ -f "$script" ]; then
    script_match "$(python_only "$(normalize "$script")")" 'run_check' "Скрипт использует дисплейный обмен по USB" "Скачайте скрипт из практики."
else
    script_warn "Нет скрипта scripts/$(basename "$script"). Скачайте его из практики."
fi
if [ ! -f "$scripts/display_link.py" ]; then
    script_warn "Нет scripts/display_link.py. Скачайте его из п4.3.1."
fi

expect() {
    local command="$1" expected="$2" excluded="${3:-}" found spacing=""
    if [[ "$command" == 'disp_text '* ]]; then
        spacing=verbatim
    fi
    found="$(exchange_command "$DEVICE_LOG" "$command" 1 "$spacing" | cut -f3 | grep -E '^(OK|ERR_|error: )' | head -1)"
    if [[ "$found" =~ ^($expected)$ ]] &&
        { [ -z "$excluded" ] || [[ ! "$found" =~ ^($excluded)$ ]]; }; then
        ok "Ответ платы на $command"
    else
        fail "Ответ платы на $command"
        note "Ожидалось $expected. Получено: ${found:-нет ответа}. Запустите python scripts/check-4-3-$stage.py из папки проекта."
    fi
}

build_project "$FW_SRC"

if device_log "$scripts/device-4-3-$stage.log" "$CHECKS_TASK"; then
    expect 'disp_test_bus' 'OK MADCTL 0x48 0xA8 RESTORED'
    if [ "$stage" -ge 2 ]; then
        expect 'disp_size' 'OK 240 320'
    fi
    case "$stage" in
        1)
            expect 'version' 'OK 431-display'
            expect 'no_such_command' "error: unknown command 'no_such_command', try help"
            expect 'disp_test_bus 1' 'ERR_ARGS'
            expect 'disp_id' 'OK ID 0x[0-9A-F]{4}|ERR_DISPLAY' 'OK ID 0x(0000|FFFF)'
            expect 'disp_id 1' 'ERR_ARGS'
            expect 'disp_backlight 0' 'OK'
            expect 'disp_backlight 1' 'OK'
            expect 'disp_backlight 2' 'ERR_ARGS'
            ;;
        2)
            expect 'disp_size 1' 'ERR_ARGS'
            expect 'disp_screen 0xFFEEDD' 'OK'
            expect 'disp_screen FFEEDD' 'ERR_ARGS'
            ;;
        3)
            expect 'disp_screen 0xFFEEDD' 'OK'
            expect 'disp_px 0 0 0xFF0000' 'OK'
            expect 'disp_px 239 319 0xFF0000' 'OK'
            expect 'disp_line 0 0 5 4 0xFF0000' 'OK'
            expect 'disp_rect 0 0 240 320 0x0000FF' 'OK'
            expect 'disp_rect 239 318 1 2 0x0000FF' 'OK'
            expect 'disp_frect 6 3 4 2 0x00ff00' 'OK'
            expect 'disp_px 240 0 0x000000' 'ERR_DISPLAY'
            expect 'disp_px 0 320 0x000000' 'ERR_DISPLAY'
            expect 'disp_line 0 0 240 4 0xFF0000' 'ERR_DISPLAY'
            expect 'disp_rect 239 319 2 1 0x000000' 'ERR_DISPLAY'
            expect 'disp_frect 0 0 0 2 0x000000' 'ERR_DISPLAY'
            expect 'disp_frect 65535 0 2 1 0x000000' 'ERR_DISPLAY'
            expect 'disp_px -1 0 0x000000' 'ERR_ARGS'
            expect 'disp_px 65536 0 0x000000' 'ERR_ARGS'
            expect 'disp_px 0 0 FFEEDD' 'ERR_ARGS'
            expect 'disp_px 0 0 0xFFEEDD1' 'ERR_ARGS'
            expect 'disp_rect 0 0 2 2' 'ERR_ARGS'
            ;;
        4)
            expect 'disp_text 20 60 0xFFEEDD 0x000000 "T = 23.5 C"' 'OK'
            expect 'disp_text 20 78 0xFFFFFF 0x245980 "A  B"' 'OK'
            expect 'disp_text 205 307 0xFFFFFF 0x000000 "A\"B\\C"' 'OK'
            expect 'disp_text 219 307 0xFFFFFF 0x000000 "A  B"' 'ERR_DISPLAY'
            expect 'disp_text 233 307 0xFFFFFF 0x000000 2' 'OK'
            expect 'disp_text 234 307 0xFFFFFF 0x000000 2' 'ERR_DISPLAY'
            expect 'disp_text 233 308 0xFFFFFF 0x000000 2' 'ERR_DISPLAY'
            expect 'disp_text 233 294 0xFFFFFF 0x000000 AB' 'OK'
            expect 'disp_text 233 307 0xFFFFFF 0x000000 CD' 'ERR_DISPLAY'
            expect 'disp_text 0 0 0xFFFFFF 0x000000' 'ERR_ARGS'
            expect 'disp_text 0 0 0xFFFFFF 0x000000 "AB' 'ERR_ARGS'
            prefix='disp_text 0 0 0xFFFFFF 0x000000 "'
            text="$(printf '%0*d' "$((127 - ${#prefix} - 1))" 0 | tr 0 A)"
            expect "$prefix$text\"" 'OK'
            expect "$prefix${text}A\"" 'error: command longer than 127 characters or 8 arguments'
            expect 'disp_text 20 96 0xFFFFFF 0x000000 OK' 'OK'
            ;;
    esac
fi

finish "$TITLE"

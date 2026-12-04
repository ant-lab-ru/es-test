#!/usr/bin/env bash
set -u
LIB="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HANDOUT="$LIB/../handout/4-3/host-tests"
. "$LIB/report.sh"
. "$LIB/build.sh"
. "$LIB/code.sh"
. "$LIB/firmware.sh"
. "$LIB/device.sh"
. "$LIB/exchange.sh"

fw_start "Задание $CHECKS_TASK — $LESSON_TITLE" 431-display "${1:-.}" "${2:-}"
stage="${CHECKS_TASK##*.}"
script="$FW_SRC/check-4-3-$stage.py"

if [ -f "$script" ]; then
    script_match "$(python_only "$(normalize "$script")")" 'DisplayLink' "Скрипт использует дисплейный обмен по USB" "Скачайте скрипт из практики."
else
    script_warn "Нет скрипта $(basename "$script"). Скачайте его из практики."
fi

host_tests() {
    local work target output required label
    work="$(mktemp -d)"
    if ! cmake -S "$HANDOUT" -B "$work" -G "Unix Makefiles" \
        -DDISPLAY_STAGE="$stage" -DLIBS_DIR="$(cd "$FW_REPO" && pwd)/libs" > "$work/build.log" 2>&1 ||
        ! cmake --build "$work" -- $MAKE_SHELL >> "$work/build.log" 2>&1; then
        fail "Переносимые библиотеки собираются без Pico SDK"
        note "Проверьте заголовки и цели CMake для этапа $stage."
        excerpt "$(tail -20 "$work/build.log")"
        rm -rf "$work"
        return
    fi
    ok "Переносимые библиотеки собираются без Pico SDK"
    for target in bus pixels geometry text; do
        case "$target" in
            bus) required=1; label="Транзакции SPI и восстановление MADCTL";;
            pixels) required=2; label="Окно, RGB565 и запись пикселей";;
            geometry) required=3; label="Пиксели, отрезки, заливка и границы";;
            text) required=4; label="Рисунок глифа, пробелы и границы строки";;
        esac
        [ "$stage" -ge "$required" ] || continue
        if output="$(cd "$work" && ctest -R "^display-$target\$" --output-on-failure 2>&1)" &&
            printf '%s\n' "$output" | grep -q '100% tests passed'; then
            ok "$label"
        else
            fail "$label"
            note "Повторите тест display-$target из папки сборки host-tests."
            excerpt "$output"
        fi
    done
    rm -rf "$work"
}

check_architecture() {
    local target archive symbols
    local bad='^(gpio_|spi_|i2c_|pico_|sleep_|stdio_init|platform_)'
    for target in logic ili9341_bus ili9341_driver display_graphics; do
        archive="$(find "$BUILD_DIR" -name "lib$target.a" -print -quit)"
        if [ -z "$archive" ]; then
            case "$target" in
                ili9341_driver) [ "$stage" -lt 2 ] && continue ;;
                display_graphics) [ "$stage" -lt 3 ] && continue ;;
            esac
            fail "Нет отдельной библиотеки $target"
            note "Проверьте цели и зависимости CMake текущей вехи."
            continue
        fi

        symbols="$(arm-none-eabi-nm -u "$archive" 2>/dev/null | awk '$1 == "U" {print $2}' | grep -E "$bad" || true)"
        if [ -n "$symbols" ]; then
            fail "В $target есть прямые обращения к платформе"
            note "Унесите обращения к Pico SDK в platform: $symbols."
        else
            ok "В $target нет прямых обращений к платформе"
        fi
    done
}

expect() {
    local command="$1" expected="$2" found
    found="$(exchange_command "$DEVICE_LOG" "$command" 1 | cut -f3 | grep -E '^(OK|ERR_)' | head -1)"
    if printf '%s\n' "$found" | grep -Eq "^($expected)\$"; then
        ok "Ответ платы на $command"
    else
        fail "Ответ платы на $command"
        note "Ожидалось $expected. Получено: ${found:-нет ответа}. Переснимите журнал."
    fi
}

count_photo() {
    awk '
        /-->/ {
            pending = photo && $3 == "disp_px" && $4 ~ /^[0-9]+$/ && $5 ~ /^[0-9]+$/ &&
                      $4 >= 104 && $4 <= 135 && $5 >= 148 && $5 <= 171 &&
                      $6 ~ /^0x[0-9A-Fa-f]+$/ && length($6) == 8
            coordinate = $4 "," $5
            if ($3 == "disp_screen" && $4 == "0x000000") photo = 1
        }
        /<--/ && photo && pending && $3 == "OK" && NF == 3 {
            if (!(coordinate in seen)) { ++count; seen[coordinate] = 1 }
            pending = 0
        }
        END { print count + 0 }
    ' "$DEVICE_LOG"
}

host_tests
BUILD_DIR=""
BUILD_KEEP=1 build_project "$FW_SRC"
if [ -n "$BUILD_DIR" ]; then
    if command -v arm-none-eabi-nm >/dev/null; then
        check_architecture
    fi
    rm -rf "$BUILD_DIR"
fi

if device_log "$FW_SRC/device-4-3-$stage.log" "$CHECKS_TASK"; then
    case "$stage" in
        1)
            expect 'version' 'OK 431-display'
            expect 'disp_probe' 'OK MADCTL 0x48 0xA8 RESTORED'
            expect 'disp_id' 'OK ID 0x[0-9A-F]{4}'
            expect 'disp_backlight 0' 'OK'
            expect 'disp_backlight 1' 'OK'
            expect 'disp_backlight 2' 'ERR_ARGS'
            ;;
        2)
            expect 'disp_probe' 'OK MADCTL 0x48 0xA8 RESTORED'
            expect 'disp_ready' 'OK RGB565 240 320'
            ;;
        3)
            expect 'disp_probe' 'OK MADCTL 0x48 0xA8 RESTORED'
            expect 'disp_size' 'OK 240 320'
            expect 'disp_scene' 'OK'
            expect 'disp_screen 0xFFEEDD' 'OK'
            expect 'disp_line 0 0 5 4 0xFF0000' 'OK'
            expect 'disp_frect 6 3 4 2 0x00ff00' 'OK'
            expect 'disp_px 240 0 0x000000' 'ERR_ARGS'
            expect 'disp_frect 0 0 0 2 0x000000' 'ERR_ARGS'
            expect 'disp_px 0 0 FFEEDD' 'ERR_ARGS'
            expect 'disp_px 0 0 0xFFEEDD1' 'ERR_ARGS'
            if [ "$(count_photo)" -eq 768 ]; then
                ok "Плата подтвердила 768 записей точек фотографии"
            else
                fail "Плата подтвердила 768 записей точек фотографии"
                note "Дождитесь конца передачи встроенной фотографии скриптом check-4-3-3.py."
            fi
            ;;
        4)
            expect 'disp_probe' 'OK MADCTL 0x48 0xA8 RESTORED'
            expect 'disp_scene' 'OK'
            expect 'disp_text 20 60 0xFFEEDD 0x000000 T = 23.5 C' 'OK'
            expect 'disp_text 20 78 0xFFFFFF 0x245980 A  B' 'OK'
            expect 'disp_text 233 307 0xFFFFFF 0x000000 2' 'OK'
            expect 'disp_text 234 307 0xFFFFFF 0x000000 2' 'ERR_ARGS'
            expect 'disp_text 0 0 0xFFFFFF 0x000000' 'ERR_ARGS'
            expect "disp_text 0 0 0xFFFFFF 0x000000 $(printf '%064d' 0 | tr 0 A)" 'ERR_ARGS'
            expect 'disp_text 20 96 0xFFFFFF 0x000000 OK' 'OK'
            ;;
    esac
fi

finish "$TITLE"

#!/usr/bin/env bash
# Проверка 5.1.1. Собираемость проекта, контракты модулей из ТЗ 5.1, раздел 4,
# и журнал прогона на плате. Какие функции зовёт модуль, видно по его объектному
# файлу в сборке. Какие заголовки он подключает, видно по исходникам.
set -u
LIB="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HANDOUT="$(cd "$LIB/../handout/5-1" && pwd)"
. "$LIB/report.sh"
. "$LIB/build.sh"
. "$LIB/code.sh"
. "$LIB/firmware.sh"
. "$LIB/device.sh"
. "$LIB/exchange.sh"

fw_start "Задание $CHECKS_TASK — $LESSON_TITLE" 511-weather-station "${1:-.}" "${2:-}"
scripts="$FW_SRC/scripts"
script="$scripts/check-5-1-1.py"

SDK_SYMBOLS='^(i2c|spi|uart|gpio|adc|pwm|dma|irq|pio|watchdog|clock|clocks|multicore|sleep|busy_wait|timer|time_us|hw|stdio_usb|stdio_init)_|^(get_absolute_time|to_ms_since_boot|to_us_since_boot|getchar_timeout_us)$'
SDK_INCLUDE='^[[:space:]]*#[[:space:]]*include[[:space:]]*[<"](pico|hardware)/'

if [ ! -f "$script" ]; then
	script_warn "Нет скрипта scripts/check-5-1-1.py. Скачайте его из практики."
elif [ "$(grep . "$(python_only "$(normalize "$script")")")" = "$(grep . "$(python_only "$(normalize "$HANDOUT/check-5-1-1.py")")")" ]; then
	ok "Скрипт check-5-1-1.py совпадает с пособием"
else
	script_warn "Скрипт check-5-1-1.py отличается от пособия"
fi

# ── Контракты модулей ───────────────────────────────────────────────────────

# sources <имя модуля> — исходники модуля в папке проекта, по пути на строку
sources() {
	find "$FW_SRC" -type f \( -name "$1.c" -o -name "$1.h" \) -not -path '*/build/*' | sort
}

# includes <выражение> <файл>... — строки #include, подходящие под выражение
includes() {
	local pattern="$1" path
	shift
	for path in "$@"; do
		grep -E '^[[:space:]]*#[[:space:]]*include' "$(fw_code "$path")" | grep -E "$pattern" |
			sed "s|^|${path#$FW_SRC/}: |"
	done
}

# object <имя исходника> — объектный файл этого исходника в сборке
object() {
	[ -n "$BUILD_DIR" ] || return 0
	find "$BUILD_DIR" -type f \( -name "$1.o" -o -name "$1.obj" \) \
		-not -path '*pico-sdk*' -not -path '*pico_sdk*' | head -1
}

# undefined <объектный файл> — функции, которые файл зовёт снаружи
undefined() {
	"$NM" -u "$1" 2> /dev/null | tr -d '\r' | awk '$1 == "U" { print $2 }' | sort -u
}

# isolated <модуль> <выражение для заголовков> <выражение для функций> <пункт> <подсказка>
isolated() {
	local module="$1" found obj path
	if [ -z "$(sources "$module")" ]; then
		fail "Нет модуля $module.c в папке проекта"
		return
	fi
	found="$(sources "$module" | while read -r path; do includes "$2" "$path"; done)"
	obj="$(object "$module.c")"
	if [ -n "$obj" ] && [ -n "$NM" ]; then
		found="$(printf '%s\n%s' "$found" "$(undefined "$obj" | grep -E "$3" | sed "s|^|$module.c вызывает |")" | grep .)"
	fi
	if [ -z "$found" ]; then
		ok "$4"
	else
		fail "$4"
		excerpt "$found"
		note "$5"
	fi
}

contracts() {
	local obj calls path found=""

	NM=""
	if [ -n "$BUILD_DIR" ]; then
		NM="$(command -v arm-none-eabi-nm || true)"
		[ -n "$NM" ] || note "Вызовы модулей не проверялись: нет arm-none-eabi-nm. Проверены только заголовки."
	fi

	isolated ui 'bme280-driver\.h|ili9341' '^(bme280|ili9341)_' \
		"Экран не обращается к драйверам датчика и дисплея" \
		"Экран получает показания в weather_sample_t и рисует через libs/display, ТЗ 5.1, раздел 4."
	isolated api-callbacks 'bme280-driver\.h' '^bme280_' \
		"Обработчики команд не обращаются к драйверу датчика" \
		"Обработчик measure читает готовые показания функцией weather, ТЗ 5.1, раздел 4."

	obj="$(object weather.c)"
	if [ -z "$NM" ]; then
		:
	elif [ -z "$obj" ]; then
		fail "В сборке нет модуля weather.c"
		note "Опрос датчика вынесен в weather/weather.c, ТЗ 5.1, раздел 4."
	else
		calls="$(undefined "$obj")"
		if echo "$calls" | grep -qx bme280_init && echo "$calls" | grep -qx bme280_measure; then
			ok "weather опрашивает датчик функциями bme280_init и bme280_measure"
		else
			fail "weather не вызывает bme280_init и bme280_measure"
			note "Датчик опрашивает только weather, ТЗ 5.1, раздел 4."
		fi
	fi

	if [ -n "$(sources clock)" ]; then
		isolated clock "$SDK_INCLUDE" "$SDK_SYMBOLS" \
			"Часы не вызывают Pico SDK" \
			"Время clock получает функцией now_ms из time_pif_t, ТЗ 5.1, раздел 4."
	fi

	while read -r path; do
		case "/${path#$FW_SRC/}" in
			*/platform/*) continue ;;
		esac
		found="$found$(includes "$SDK_INCLUDE" "$path")"$'\n'
	done < <(find "$FW_SRC" -type f \( -name '*.c' -o -name '*.h' \) -not -path '*/build/*' | sort)
	found="$(echo "$found" | grep .)"
	if [ -z "$found" ]; then
		ok "Заголовки Pico SDK подключает только platform"
	else
		fail "Заголовки Pico SDK подключены вне platform"
		excerpt "$found"
		note "Выводы, шины и время Pico настраивает platform, ТЗ 5.1, раздел 5. Остальные модули работают через pif_t."
	fi
}

BUILD_DIR=""
BUILD_KEEP=1 build_project "$FW_SRC"
contracts
[ -z "$BUILD_DIR" ] || rm -rf "$BUILD_DIR"

# ── Журнал прогона на плате ─────────────────────────────────────────────────

SAMPLE='OK (-?[0-9]+\.[0-9]) C, ([0-9]+) mm Hg, ([0-9]+\.[0-9]) %RH'

# answer <команда> <вызов> — первый ответ платы на вызов: OK…, ERR_… или error: …
answer() {
	exchange_command "$DEVICE_LOG" "$1" "$2" | cut -f3 | grep -E '^(OK|ERR_|error: )' | head -1
}

# expect <команда> <вызов> <ответ, ERE> <пункт>
expect() {
	local got
	got="$(answer "$1" "$2")"
	if [[ "$got" =~ ^($3)$ ]]; then
		ok "$4"
	else
		fail "$4"
		note "Ответ на $1: ${got:-нет ответа}. Ожидалось $3. Запустите python scripts/check-5-1-1.py из папки проекта."
	fi
}

# expect_sample <вызов measure> <пункт> — показания в формате ТЗ и в пределах датчика
expect_sample() {
	local got
	got="$(answer measure "$1")"
	if [[ "$got" =~ ^$SAMPLE$ ]] &&
		awk -v t="${BASH_REMATCH[1]}" -v p="${BASH_REMATCH[2]}" -v h="${BASH_REMATCH[3]}" \
			'BEGIN { exit !(t >= -40 && t <= 85 && p >= 600 && p <= 850 && h >= 0 && h <= 100) }'; then
		ok "$2: $got"
	else
		fail "$2"
		note "Ответ на measure: ${got:-нет ответа}. Формат как в ТЗ 5.1, раздел 3: OK 27.3 C, 747 mm Hg, 24.5 %RH. Давление 600–850 mm Hg, влажность 0–100 %RH."
	fi
}

if device_log "$scripts/device-5-1-1.log" "$CHECKS_TASK"; then
	expect version 1 'OK 511-weather-station' "Ответ платы на version"

	listed="$(exchange_command "$DEVICE_LOG" help 1 | cut -f3 | awk '{ print $1 }')"
	if echo "$listed" | grep -qx version && echo "$listed" | grep -qx measure; then
		ok "Справка help перечисляет version и measure"
	else
		fail "Справка help не перечисляет version и measure"
	fi

	expect 'measure 1' 1 'ERR_ARGS' "Ответ платы на ошибочный запрос measure 1"
	expect_sample 1 "Показания measure после ошибочного запроса"

	set_time="$(answer 'time_set 2026-12-09 16:20:30' 1)"
	if [[ "$set_time" == "error: unknown command"* ]]; then
		note "Команды time_set нет. Дополнительная функция Ф4 не проверялась."
	else
		expect 'time_set 2026-12-09 16:20:30' 1 'OK' "Ответ платы на time_set 2026-12-09 16:20:30"
	fi
fi

finish "$TITLE"

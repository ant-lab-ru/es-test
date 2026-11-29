#!/usr/bin/env bash
# Общие проверки вех 4.2. Исходники не читаются: драйвер BME280 проверяется поведением.
# Тесты пособия с моделью датчика собираются компилятором компьютера вместе с драйвером
# обучающегося — те же, что он запускает у себя через ctest. Разделение на platform, logic
# и bme280_driver видно по собранным библиотекам: какие функции каждая зовёт снаружи.
# Работа прошивки на плате — по логу скрипта bme280_check.py.
set -u
LIB="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HANDOUT="$(cd "$LIB/../handout/4-2" && pwd)"
. "$LIB/report.sh"
. "$LIB/build.sh"
. "$LIB/code.sh"
. "$LIB/firmware.sh"
. "$LIB/device.sh"
. "$LIB/exchange.sh"

fw_start "Задание $CHECKS_TASK — $LESSON_TITLE" 421-bme "${1:-.}" "${2:-}"
stage="${CHECKS_TASK##*.}"
DRIVER="$FW_LIBS/bme280-driver"

# Функции Pico SDK для периферии и времени. Встраиваемые функции SDK вроде gpio_put
# символа не оставляют, их ловит отсутствие SDK в путях заголовков у logic.
SDK_SYMBOLS='^(i2c|spi|uart|gpio|adc|pwm|dma|irq|pio|watchdog|clock|clocks|multicore|sleep|busy_wait|timer|time_us|hw|stdio_usb|stdio_init)_|^(get_absolute_time|to_ms_since_boot|to_us_since_boot)$'

# ── Готовые файлы пособия ────────────────────────────────────────────────────

for script in bme280_check.py "check-4-2-$stage.py"; do
	if [ ! -f "$FW_SRC/$script" ]; then
		file_missing "$script"
	elif [ "$script" = bme280_check.py ]; then
		script_match "$(python_only "$(normalize "$FW_SRC/$script")")" 'серийный номер: \{board[.]serial_number\}' \
			'Скрипт bme280_check.py пишет шапку лога по пособию' 'Скрипт bme280_check.py пишет шапку лога не по пособию'
	else
		script_match "$(python_only "$(normalize "$FW_SRC/$script")")" "main\\([[:space:]]*$stage[[:space:]]*\\)" \
			"Скрипт $script запускает проверку 4.2.$stage" "Скрипт $script запускает не проверку 4.2.$stage"
	fi
done

# handout_same <файл у обучающегося> <файл пособия> <как назвать> — готовый файл совпадает
# с пособием. Сервер собирает тесты из пособия: расхождение — замечание, а не провал.
handout_same() {
	local mine="$1" given="$2" name="$3" same
	if [ ! -f "$mine" ]; then
		warn "Нет файла $name из пособия"
		note "Сервер запускает тесты из пособия. Скопируйте файл, чтобы у себя гонять те же тесты."
		return
	fi
	case "$given" in
		*.txt) [ "$(grep . "$(cmake_only "$(normalize "$mine")")")" = "$(grep . "$(cmake_only "$(normalize "$given")")")" ] ;;
		*) same_code "$mine" "$given" ;;
	esac && same=1 || same=""
	if [ -n "$same" ]; then
		ok "Файл $name совпадает с пособием"
	else
		warn "Файл $name отличается от пособия"
		note "Сервер собирает файл из пособия. Верните его копию, чтобы у вас и на сервере шли одни и те же тесты."
	fi
}

handout_same "$FW_SRC/test-bme280.c" "$HANDOUT/421-bme/test-bme280.c" "421-bme/test-bme280.c"
for f in CMakeLists.txt bme280-model.c bme280-model.h; do
	handout_same "$FW_SRC/host-tests/$f" "$HANDOUT/421-bme/host-tests/$f" "421-bme/host-tests/$f"
done
handout_same "$DRIVER/bme280-driver.h" "$HANDOUT/libs/bme280-driver/bme280-driver.h" "libs/bme280-driver/bme280-driver.h"

# ── Тесты драйвера на компьютере ─────────────────────────────────────────────

# scenarios — сценарии тестов пособия до текущего задания: в 4.2.N идут stage-1…stage-N,
# в 4.2.4 драйвер не меняется, поэтому идут все
scenarios() {
	local last=$((stage < 3 ? stage : 3))
	grep -Eo 'stage-[0-9]+-[a-z0-9-]+' "$HANDOUT/421-bme/host-tests/CMakeLists.txt" |
		awk -F- -v last="$last" '$2 <= last'
}

describe() {
	case "$1" in
		stage-1-init) echo 'bme280_init принимает датчик с ID 0x60' ;;
		stage-1-init-wrong-device) echo 'с чужим ID bme280_init возвращает BME280_WRONG_DEVICE и сбрасывает _init и ready' ;;
		stage-1-check-id) echo 'bme280_check_id отличает ID 0x60 от чужого' ;;
		stage-1-read-id) echo 'bme280_read_reg читает ID из регистра 0xD0' ;;
		stage-1-read-before-init) echo 'до инициализации bme280_read_reg возвращает BME280_NOT_INITIALIZED и не трогает буфер' ;;
		stage-2-init-calibration) echo 'bme280_init сохраняет заводские коэффициенты экземпляра' ;;
		stage-2-write-reg) echo 'bme280_write_reg записывает регистр и сбрасывает готовность к измерению' ;;
		stage-2-raw-fresh) echo 'каждый вызов bme280_measure_raw запускает новое измерение' ;;
		stage-2-raw-io-error) echo 'при сбое чтения bme280_measure_raw возвращает BME280_IO_ERROR и сохраняет прежние отсчёты' ;;
		stage-2-raw-timeout-recovery) echo 'зависшее измерение даёт BME280_TIMEOUT, после повторной init измерения возобновляются' ;;
		stage-3-measure-compensation) echo 'контрольный пример даёт T=2508 P=100653 H=32504' ;;
		stage-3-measure-io-error) echo 'при сбое чтения bme280_measure сохраняет прежний результат' ;;
		*) echo "сценарий $1" ;;
	esac
}

host_tests() {
	local cc work build scenario output
	if [ ! -f "$DRIVER/bme280-driver.c" ] || [ ! -f "$DRIVER/CMakeLists.txt" ]; then
		fail "Нет библиотеки libs/bme280-driver с файлами bme280-driver.c и CMakeLists.txt"
		note "Папку библиотеки создаёт шаг 2 п4.2.1."
		return
	fi
	cc="$(command -v gcc > /dev/null && echo gcc || { command -v cc > /dev/null && echo cc; })"
	if [ -z "$cc" ]; then
		warn "Тесты драйвера не запускались: нет компилятора gcc для компьютера"
		note "Установите gcc по шагу 9 п4.2.1. На сервере тесты драйвера идут всегда."
		return
	fi

	work="$(mktemp -d)"
	mkdir "$work/libs"
	cp -R "$DRIVER" "$work/libs/bme280-driver"
	rm -rf "$work/libs/bme280-driver/build"
	cp "$HANDOUT/libs/bme280-driver/bme280-driver.h" "$work/libs/bme280-driver/"
	cp -R "$HANDOUT/421-bme" "$work/421-bme"
	build="$work/build"

	if cmake -S "$work/421-bme/host-tests" -B "$build" -G "Unix Makefiles" -DCMAKE_C_COMPILER="$cc" > "$work/build.log" 2>&1 &&
		cmake --build "$build" -- $MAKE_SHELL >> "$work/build.log" 2>&1; then
		ok "Драйвер собирается с тестами пособия компилятором компьютера, без Pico SDK"
	else
		fail "Драйвер не собирается с тестами пособия компилятором компьютера"
		note "Библиотека не подключает Pico SDK и платформу: к I²C и часам она обращается только через функции из контекста. Заголовок берётся из пособия. Последние строки вывода:"
		excerpt "$(tail -20 "$work/build.log")"
		rm -rf "$work"
		return
	fi

	for scenario in $(scenarios); do
		if (cd "$build" && ctest -R "^bme280-$scenario\$" --output-on-failure) > "$work/test.log" 2>&1 &&
			grep -q '100% tests passed' "$work/test.log"; then
			ok "Тест драйвера: $(describe "$scenario")"
		else
			fail "Тест драйвера: $(describe "$scenario")"
			note "Повторите у себя из папки 421-bme: cmake -E chdir build/host-tests ctest -R bme280-$scenario --output-on-failure. Ожидаемое поведение описано в bme280-driver.h."
			output="$(grep -E 'Assertion|assert|Timeout|Exception|SegFault|Child aborted' "$work/test.log" | head -5)"
			excerpt "${output:-$(tail -8 "$work/test.log")}"
		fi
	done
	rm -rf "$work"
}

host_tests

# ── Разделение на модули по собранной прошивке ───────────────────────────────

# undefined <библиотека> — функции, которые библиотека зовёт снаружи
undefined() {
	"$NM" -u "$1" 2> /dev/null | tr -d '\r' | awk '$1 == "U" { print $2 }' | sort -u
}

architecture() {
	local logic platform driver missing="" calls
	logic="$(find "$BUILD_DIR" -name liblogic.a | head -1)"
	platform="$(find "$BUILD_DIR" -name libplatform.a | head -1)"
	driver="$(find "$BUILD_DIR" -name libbme280_driver.a | head -1)"
	[ -n "$platform" ] || missing="$missing platform"
	[ -n "$logic" ] || missing="$missing logic"
	[ -n "$driver" ] || missing="$missing bme280_driver"
	if [ -n "$missing" ]; then
		fail "В сборке нет отдельных библиотек:$missing"
		note "Цели platform, logic и bme280_driver задаёт CMakeLists.txt из шага 2 п4.2.1."
		return
	fi
	ok "Прошивка собрана из отдельных библиотек platform, logic и bme280_driver"

	NM="$(command -v arm-none-eabi-nm)"
	if [ -z "$NM" ]; then
		note "Связи библиотек не проверялись: нет arm-none-eabi-nm."
		return
	fi

	if undefined "$logic" | grep -Eq '^bme280_'; then
		ok "Логика работает с датчиком через функции драйвера"
	else
		fail "Логика не вызывает функции драйвера bme280_…"
		note "Экземпляр датчика и вызовы драйвера находятся в обработчиках logic/api, ТЗ 4.2, раздел 5."
	fi

	calls="$(undefined "$logic" | grep -E "$SDK_SYMBOLS" | tr '\n' ' ')"
	if [ -z "$calls" ]; then
		ok "Логика не вызывает функции Pico SDK для периферии и времени"
	else
		fail "Логика вызывает функции Pico SDK: $calls"
		note "I²C, часы и вывод диагностики отданы platform, ТЗ 4.2, раздел 5. Логика обращается к ним через функции platform_…."
	fi

	calls="$(undefined "$driver" | grep -E "$SDK_SYMBOLS|^platform_" | tr '\n' ' ')"
	if [ -z "$calls" ]; then
		ok "Драйвер не обращается к платформе и Pico SDK по имени"
	else
		fail "Драйвер обращается к платформе или Pico SDK по имени: $calls"
		note "Обмен, часы и диагностику драйвер получает только через функции из контекста bme280_t."
	fi
}

BUILD_DIR=""
BUILD_KEEP=1 build_project "$FW_SRC"
if [ -n "$BUILD_DIR" ]; then
	architecture
	rm -rf "$BUILD_DIR"
fi

# ── Лог прогона на плате ─────────────────────────────────────────────────────

SAMPLE='BME280_OK -?[0-9]+\.[0-9]{2} °C, [1-9][0-9]* Pa, [0-9]+\.[0-9]{3} %RH'

# reply <команда> <вызов> — строка статуса драйвера в ответе на вызов: время ответа и текст.
# Эхо команды, диагностика драйвера и строки TM пропускаются.
reply() {
	exchange_command "$DEVICE_LOG" "$1" "$2" | cut -f2,3 | grep -E $'\tBME280_[A-Z_]+( |$)' | head -1
}

status() {
	reply "$1" "$2" | cut -f2
}

# sent_at <команда> <вызов> — время отправки вызова
sent_at() {
	awk -v wanted="$1" -v nth="$2" '
		function squash(s) { gsub(/[ \t]+/, " ", s); sub(/^ /, "", s); sub(/ $/, "", s); return s }
		/-->/ && squash(substr($0, index($0, "-->") + 3)) == wanted && ++seen == nth { print $1; exit }
	' "$DEVICE_LOG"
}

# expect <команда> <вызов> <ответ, ERE> <пункт> <подсказка>
expect() {
	local got
	got="$(status "$1" "$2")"
	if [ -n "$got" ] && echo "$got" | grep -Eq "^($3)\$"; then
		ok "$4"
	else
		fail "$4"
		note "Ответ на $1: ${got:-нет строки со статусом драйвера}. $5"
	fi
}

# expect_sample <команда> <вызов> <пункт> — ответ в формате measure с влажностью 0–100 %
expect_sample() {
	local got
	got="$(status "$1" "$2")"
	if echo "$got" | grep -Eq "^$SAMPLE\$" &&
		echo "$got" | awk '{ exit !($(NF - 1) <= 100) }'; then
		ok "$3: $got"
	else
		fail "$3"
		note "Ответ на $1: ${got:-нет строки со статусом драйвера}. Формат как в ТЗ 4.2, раздел 3: BME280_OK 27.26 °C, 99572 Pa, 24.501 %RH."
	fi
}

# stream <команда> <вызов> [<команда> <вызов>] — строки TM после N-го вызова первой команды
# и до N-го вызова второй, без второй — до конца лога: время и ответ после TM. Пустая первая
# команда — от начала лога до первой команды. Границы берутся по порядку строк: у соседних
# строк метки времени совпадают до миллисекунды. STREAM_AFTER_REPLY=1 начинает со строки
# после статуса драйвера в ответе на первую команду.
stream() {
	awk -v from="$1" -v fn="${2:-0}" -v to="${3:-}" -v tn="${4:-0}" -v after="${STREAM_AFTER_REPLY:-}" '
		function squash(s) { gsub(/[ \t]+/, " ", s); sub(/^ /, "", s); sub(/ $/, "", s); return s }
		BEGIN { on = from == "" }
		/-->/ {
			if (from == "") exit
			c = squash(substr($0, index($0, "-->") + 3))
			if (c == to) ts++
			if (on && c == to && ts == tn) exit
			if (c == from && ++fs == fn) { on = after == "" ? 1 : 0; waiting = after != "" }
			next
		}
		/<--/ {
			text = squash(substr($0, index($0, "<--") + 3))
			if (waiting && text ~ /^BME280_/) { waiting = 0; on = 1; next }
			if (on && text ~ /^TM /) print $1 "\t" substr(text, 4)
		}
	' "$DEVICE_LOG"
}

# expect_period <строки TM> <период, с> <ответ, ERE> <пункт> <подсказка> — не меньше двух
# строк с ответом и интервалы между соседними в пределах 0,35 с от периода, как в скрипте
expect_period() {
	local lines="$1" period="$2" verdict
	verdict="$(echo "$lines" | SPEC="^($3)\$" awk -F '\t' -v p="$period" '
		NF < 2 { next }
		$2 !~ ENVIRON["SPEC"] { bad = $2 }
		n > 0 { d = $1 - last; if (d - p > 0.35 || p - d > 0.35) gap = d }
		{ last = $1; n++ }
		END {
			if (bad != "") print "строка: " bad
			else if (n < 2) print "строк TM: " n
			else if (gap != "") printf "интервал %.3f с при периоде %g с\n", gap, p
		}')"
	if [ -z "$verdict" ]; then
		ok "$4"
	else
		fail "$4"
		note "Нашлось: $verdict. $5"
	fi
}

check_init() {
	expect "bme_id" 1 BME280_NOT_INITIALIZED "До bme_init команда bme_id отвечает BME280_NOT_INITIALIZED" \
		"Пока инициализация не прошла, драйвер не обращается к датчику."
	expect "bme_init $ADDR" 1 BME280_OK "bme_init $ADDR находит датчик" \
		"Проверьте подключение и адрес, затем переснимите лог."
	expect "read_regs 0xD0 1" 2 "BME280_OK 0x60" "После bme_init регистр 0xD0 читается как 0x60" \
		"Байт печатается как 0xNN, ТЗ 4.2, раздел 3."
	expect "bme_init $FREE" 1 BME280_IO_ERROR "На свободном адресе $FREE bme_init отвечает BME280_IO_ERROR" \
		"Функция платформы сообщает о сбое обмена, драйвер возвращает его статусом."
	expect "read_regs 0xD0 1" 3 BME280_NOT_INITIALIZED "После отказа чтение регистров отвечает BME280_NOT_INITIALIZED" \
		"Неудачная инициализация оставляет _init сброшенным."
	expect "bme_init $ADDR" 2 BME280_OK "Повторный bme_init $ADDR возвращает датчик" \
		"После отказа прибор продолжает принимать команды."
	expect "read_regs 0xD0 1" 4 "BME280_OK 0x60" "После возврата регистр 0xD0 снова читается как 0x60" \
		"Сверьте ответ с примером п4.2.1."
}

check_raw() {
	local first second raw
	expect "bme_init $ADDR" 1 BME280_OK "bme_init $ADDR находит датчик" \
		"Проверьте подключение и адрес, затем переснимите лог."
	expect "write_reg 0xE0 0xB6" 1 BME280_OK "Команда сброса записана в регистр 0xE0" \
		"write_reg передаёт байт через функцию записи платформы."
	expect "write_reg 0xF2 0x01" 1 BME280_OK "Настройка влажности записана в регистр 0xF2" \
		"write_reg передаёт байт через функцию записи платформы."
	expect "write_reg 0xF4 0x25" 1 BME280_OK "Запуск измерения записан в регистр 0xF4" \
		"write_reg передаёт байт через функцию записи платформы."
	expect "read_regs 0xF4 1" 1 "BME280_OK 0x24" "После измерения датчик вернулся в режим сна: 0xF4 равен 0x24" \
		"Режим forced по окончании измерения сам сменяется сном."
	first="$(status "read_regs 0xF7 8" 1)"
	second="$(status "read_regs 0xF7 8" 2)"
	if echo "$first" | grep -Eq '^BME280_OK( 0x[0-9A-F]{2}){8}$'; then
		ok "Ручное измерение дало восемь байтов данных"
	else
		fail "Ручное измерение дало восемь байтов данных"
		note "Ответ на read_regs 0xF7 8: ${first:-нет строки со статусом драйвера}."
	fi
	if [ -n "$first" ] && [ "$first" = "$second" ]; then
		ok "Повторное чтение без нового запуска вернуло те же байты"
	else
		fail "Повторное чтение без нового запуска вернуло те же байты"
		note "Первое чтение: ${first:-нет}. Второе: ${second:-нет}."
	fi
	expect "bme_raw" 1 BME280_BAD_ARGUMENT "После ручной записи регистров bme_raw отвечает BME280_BAD_ARGUMENT" \
		"Запись регистра сбрасывает ready, до новой инициализации измерять нельзя."
	expect "bme_init $ADDR" 2 BME280_OK "Повторный bme_init $ADDR возвращает готовность" \
		"Сверьте ответ с примером п4.2.2."
	raw="$(status "bme_raw" 2)"
	if echo "$raw" | grep -Eq '^BME280_OK [0-9]+ [0-9]+ [0-9]+$' &&
		echo "$raw" | awk '{ exit !($2 <= 1048575 && $3 <= 1048575 && $4 <= 65535) }'; then
		ok "bme_raw вернул три отсчёта: $raw"
	else
		fail "bme_raw вернул три отсчёта"
		note "Ответ на bme_raw: ${raw:-нет строки со статусом драйвера}. Отсчёты температуры и давления занимают 20 бит, влажности — 16."
	fi
}

check_sample() {
	expect "measure" 1 BME280_NOT_INITIALIZED "До bme_init команда measure отвечает BME280_NOT_INITIALIZED" \
		"Пока инициализация не прошла, драйвер не обращается к датчику."
	expect "bme_init $ADDR" 1 BME280_OK "bme_init $ADDR находит датчик" \
		"Проверьте подключение и адрес, затем переснимите лог."
	expect_sample "measure" 2 "measure после инициализации даёт три величины"
	expect "bme_init $FREE" 1 BME280_IO_ERROR "На свободном адресе $FREE bme_init отвечает BME280_IO_ERROR" \
		"Функция платформы сообщает о сбое обмена, драйвер возвращает его статусом."
	expect "measure" 3 BME280_NOT_INITIALIZED "После отказа measure отвечает BME280_NOT_INITIALIZED" \
		"Неудачная инициализация оставляет _init сброшенным."
	expect "bme_init $ADDR" 2 BME280_OK "Повторный bme_init $ADDR восстанавливает обмен" \
		"После отказа прибор продолжает принимать команды."
	expect_sample "measure" 4 "После восстановления measure снова даёт три величины"
}

check_telemetry() {
	local first stop next
	first="$(awk '/-->/ { print $1; exit }' "$DEVICE_LOG")"
	if [ -n "$first" ] && [ -z "$(stream "")" ] && awk -v t="$first" 'BEGIN { exit !(t >= 1) }'; then
		ok "После запуска прошивки строк TM нет"
	else
		fail "После запуска прошивки строк TM нет"
		note "До первой команды скрипт секунду слушает плату. Вывод включает только bme_tm с ненулевым периодом."
	fi
	expect "bme_init $ADDR" 1 BME280_OK "bme_init $ADDR находит датчик" \
		"Проверьте подключение и адрес, затем переснимите лог."
	expect "bme_tm 1000" 1 BME280_OK "bme_tm 1000 принят" "Период задаётся десятичным числом миллисекунд."
	expect_period "$(stream "bme_tm 1000" 1 "bme_tm 2000" 1)" 1 "$SAMPLE" \
		"При периоде 1000 мс строки TM идут раз в секунду" \
		"Следующий срок опроса отсчитывается от текущего, вывод в формате measure."
	if [ "$(status "bme_id" 1)" = BME280_OK ] && [ "$(status "bme_id" 2)" = BME280_OK ]; then
		ok "Между строками TM прибор отвечает на команды"
	else
		fail "Между строками TM прибор отвечает на команды"
		note "Опрос в суперцикле не ждёт срока: если срок не наступил, он сразу возвращает управление."
	fi
	expect "bme_tm 2000" 1 BME280_OK "bme_tm 2000 принят" "Период задаётся десятичным числом миллисекунд."
	expect_period "$(stream "bme_tm 2000" 1 "bme_tm 1000" 2)" 2 "$SAMPLE" \
		"При периоде 2000 мс строки TM идут раз в две секунды" \
		"Новый период действует с ответа на bme_tm."
	expect "bme_init $FREE" 1 BME280_IO_ERROR "На свободном адресе $FREE bme_init отвечает BME280_IO_ERROR" \
		"Функция платформы сообщает о сбое обмена, драйвер возвращает его статусом."
	expect_period "$(stream "bme_init $FREE" 1 "bme_init $ADDR" 2)" 1 BME280_IO_ERROR \
		"После сбоя прибор повторяет инициализацию раз в период и выводит TM BME280_IO_ERROR" \
		"После ошибки опрос на следующем сроке снова вызывает bme280_init, период прежний."
	expect "bme_init $ADDR" 2 BME280_OK "Повторный bme_init $ADDR восстанавливает обмен" \
		"После отказа прибор продолжает принимать команды."
	if stream "bme_init $ADDR" 2 "bme_tm 0" 1 | cut -f2 | grep -Eq "^$SAMPLE\$"; then
		ok "После восстановления строки TM снова несут измерения"
	else
		fail "После восстановления строки TM снова несут измерения"
		note "Удачная инициализация снимает признак повторной инициализации в опросе."
	fi
	expect "bme_tm 0" 1 BME280_OK "bme_tm 0 принят" "0 выключает вывод, ТЗ 4.2, раздел 3."
	stop="$(sent_at "bme_tm 0" 1)"
	next="$(sent_at "measure" 1)"
	if [ -n "$(status "bme_tm 0" 1)" ] && [ -z "$(STREAM_AFTER_REPLY=1 stream "bme_tm 0" 1)" ] &&
		awk -v a="${stop:-0}" -v b="${next:-0}" 'BEGIN { exit !(b - a >= 1) }'; then
		ok "После bme_tm 0 строк TM больше нет"
	else
		fail "После bme_tm 0 строк TM больше нет"
		note "Нулевой период выключает опрос. Скрипт секунду слушает плату после ответа на bme_tm 0."
	fi
	expect_sample "measure" 1 "После остановки вывода measure отвечает измерением"
}

log="$FW_SRC/device-4-2-$stage.log"
if device_log "$log" "$CHECKS_TASK"; then
	match "$DEVICE_LOG" '^проект: 421-bme[[:space:]]*$' 'Лог снят для проекта 421-bme' 'В шапке лога не проект 421-bme'
	ADDR="$(awk '$2 == "-->" && $3 == "bme_init" && ($4 == "0x76" || $4 == "0x77") { print $4; exit }' "$DEVICE_LOG")"
	if [ -z "$ADDR" ]; then
		fail "В логе нет команды bme_init с адресом 0x76 или 0x77"
		note "Лог пишет скрипт check-4-2-$stage.py: переснимите его."
	else
		FREE="$([ "$ADDR" = 0x76 ] && echo 0x77 || echo 0x76)"
		case "$stage" in
			1) check_init ;;
			2) check_raw ;;
			3) check_sample ;;
			4) check_telemetry ;;
		esac
	fi
fi

finish "$TITLE"

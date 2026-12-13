"""Самопроверка проверки 5.1.1 на копии эталона во временной папке.

Лог — настоящий прогон эталона на плате. Сломанные варианты лога и кода живут только
во временной папке. С PICO_SDK_PATH и arm-none-eabi-nm дополнительно собирается прошивка
и проверяются вызовы модулей.
"""
from pathlib import Path
import os
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
STUDENT = Path(os.environ.get("SELFTEST_STUDENT", ROOT / "es-student"))
CHECK = ROOT / "es-test" / "checks" / "check-5-1-1.sh"
PROJECT = "511-weather-station"
BASH = shutil.which("bash")


def main():
    sdk = os.environ.get("PICO_SDK_PATH")
    quiet = {k: v for k, v in os.environ.items()
             if k not in ("PICO_SDK_PATH", "CHECKS_JSON", "GITHUB_STEP_SUMMARY")}
    with tempfile.TemporaryDirectory(prefix="lesson-5-1-") as tmp:
        repo = Path(tmp)
        project = repo / PROJECT
        shutil.copytree(STUDENT / PROJECT, project, ignore=shutil.ignore_patterns("build"))
        shutil.copytree(STUDENT / "libs", repo / "libs", ignore=shutil.ignore_patterns("build"))
        log_path = project / "scripts/device-5-1-1.log"
        log = log_path.read_text(encoding="utf-8")
        count = 0

        def run(expected, env=quiet):
            nonlocal count
            proc = subprocess.run([BASH, str(CHECK), str(repo)],
                                  env=env, capture_output=True, encoding="utf-8")
            assert proc.returncode == expected, f"{proc.stdout}{proc.stderr}"
            count += 1
            return proc.stdout

        def with_log(text, expected):
            log_path.write_text(text, encoding="utf-8")
            output = run(expected)
            log_path.write_text(log, encoding="utf-8")
            return output

        def with_code(name, old, new, expected, env=quiet):
            path = project / name
            source = path.read_text(encoding="utf-8")
            assert old in source, old
            path.write_text(source.replace(old, new, 1), encoding="utf-8")
            output = run(expected, env)
            path.write_text(source, encoding="utf-8")
            return output

        output = run(0)
        assert "⚠️" not in output, output

        script = project / "scripts/check-5-1-1.py"
        script_source = script.read_text(encoding="utf-8")
        script.unlink()
        assert "⚠️ Нет скрипта scripts/check-5-1-1.py" in run(0)
        script.write_text(script_source + "\n# check.measure()\n", encoding="utf-8")
        assert "⚠️" not in run(0), "Комментарий в скрипте не должен давать замечание"
        script.write_text(script_source.replace("time.sleep(0.2)", "time.sleep(1)"), encoding="utf-8")
        assert "⚠️ Скрипт check-5-1-1.py отличается от пособия" in run(0)
        script.write_text(script_source, encoding="utf-8")

        with_log(re.sub(r"\d+\.\d %RH", "120.0 %RH", log, count=1), 1)
        with_log(re.sub(r"\d+ mm Hg", "101325 mm Hg", log, count=1), 1)
        with_log(log.replace(" C,", " °C,", 1), 1)
        with_log(re.sub(r"<-- ERR_ARGS$", "<-- OK", log, count=1, flags=re.M), 1)
        with_log(re.sub(r"<-- OK \d.*%RH", "<-- ERR_SENSOR", log), 1)
        with_log(re.sub(r"<-- OK$", "<-- ERR_ARGS", log, flags=re.M), 1)
        with_log(log.replace("устройство: 2e8a:000a\n", ""), 1)
        with_log(re.sub(r"^.*<-- measure +show.*\n", "", log, count=1, flags=re.M), 1)
        cut = re.search(r"^.*--> time_set 2026-12-09 16:20:30$", log, re.M)
        no_time = (log[:cut.end()] + "\n   0.001 <-- error: unknown command 'time_set', try help\n")
        output = with_log(no_time, 0)
        assert "Дополнительная функция Ф4 не проверялась" in output, output
        log_path.unlink()
        run(1)
        log_path.write_text(log, encoding="utf-8")

        include = '#include "ui.h"\n'
        assert "❌ Экран не обращается" in with_code(
            "ui/ui.c", include, include + '#include "bme280-driver.h"\n', 1)
        assert "⚠️" not in with_code(
            "ui/ui.c", include, include + '// #include "bme280-driver.h"\n', 0)
        assert "❌ Обработчики команд не обращаются" in with_code(
            "api-callbacks.c", '#include "api-callbacks.h"\n',
            '#include "api-callbacks.h"\n#include "bme280-driver.h"\n', 1)
        assert "❌ Часы не вызывают Pico SDK" in with_code(
            "clock/clock.c", '#include "clock/clock.h"\n',
            '#include "clock/clock.h"\n#include "pico/stdlib.h"\n', 1)
        assert "❌ Заголовки Pico SDK подключены вне platform" in with_code(
            "main.c", '#include "api/api.h"\n', '#include "api/api.h"\n#include "pico/stdlib.h"\n', 1)

        if sdk and shutil.which("arm-none-eabi-nm"):
            build = dict(quiet, PICO_SDK_PATH=sdk)
            output = run(0, build)
            assert "✅ weather опрашивает датчик" in output, output
            init = "bool ui_init(ui_t *ui, const display_mif_t *display, const char *github_username)\n{"
            assert "❌ Экран не обращается" in with_code(
                "ui/ui.c", init,
                "bool ili9341_bus_begin_write(const void *bus, unsigned char command);\n"
                + init + "\n    ili9341_bus_begin_write(0, 0);", 1, build)
            clock = "void clock_init(const time_pif_t *time)\n{"
            assert "❌ Часы не вызывают Pico SDK" in with_code(
                "clock/clock.c", clock,
                "unsigned long long time_us_64(void);\n" + clock + "\n    time_us_64();", 1, build)
            assert "❌ weather не вызывает bme280_init и bme280_measure" in with_code(
                "weather/weather.c", "bme280_measure(sensor, &raw) != BME280_OK",
                "bme280_init(sensor) != BME280_OK", 1, build)
        else:
            print("Сборка прошивки не проверялась: нет PICO_SDK_PATH или arm-none-eabi-nm.")
        print(f"Пройдено сценариев 5.1: {count}")


if __name__ == "__main__":
    main()

"""Самопроверка четырёх проверок 4.2 на копии эталона во временной папке.

Логи — настоящие прогоны эталона на плате. Сломанные варианты логов и драйвера живут
только во временной папке. С PICO_SDK_PATH дополнительно собирается прошивка.
"""
from pathlib import Path
import os
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
STUDENT = ROOT / "es-student"
CHECKS = ROOT / "es-test" / "checks"
SCRIPTS = (ROOT / "es-book" / "Модуль 4. Внешняя периферия" / "Занятие 4.2" /
           "Практика" / "Проверки")
PROJECT = "421-bme"
BASH = shutil.which("bash")


def upgrade(text):
    """Шапка лога в формате пособия: устройство, серийный номер и порт отдельными строками."""
    def header(match):
        return (f"устройство: 2e8a:000a\nсерийный номер: {match[2]}\n"
                f"порт: {match[1]}")
    return re.sub(r"^плата: (\S+) (\S+)$", header, text, count=1, flags=re.M)


def main():
    sdk = os.environ.get("PICO_SDK_PATH")
    quiet = {k: v for k, v in os.environ.items()
             if k not in ("PICO_SDK_PATH", "CHECKS_JSON", "GITHUB_STEP_SUMMARY")}
    with tempfile.TemporaryDirectory(prefix="lesson-4-2-") as tmp:
        repo = Path(tmp)
        project = repo / PROJECT
        shutil.copytree(STUDENT / PROJECT, project,
                        ignore=shutil.ignore_patterns("build", "bme280_check.py"))
        for lib in ("bme280-driver", "stdio-text-protocol"):
            shutil.copytree(STUDENT / "libs" / lib, repo / "libs" / lib,
                            ignore=shutil.ignore_patterns("build"))
        driver = repo / "libs/bme280-driver/bme280-driver.c"
        driver_source = driver.read_text(encoding="utf-8")
        logs = {}
        for stage in range(1, 5):
            script = f"check-4-2-{stage}.py"
            shutil.copyfile(SCRIPTS / script, project / script)
            path = project / f"device-4-2-{stage}.log"
            logs[stage] = upgrade(path.read_text(encoding="utf-8"))
            path.write_text(logs[stage], encoding="utf-8")
        count = 0

        def run(stage, expected, env=quiet):
            nonlocal count
            proc = subprocess.run([BASH, str(CHECKS / f"check-4-2-{stage}.sh"), str(repo)],
                                  env=env, capture_output=True, encoding="utf-8")
            assert proc.returncode == expected, f"4.2.{stage}\n{proc.stdout}{proc.stderr}"
            count += 1
            return proc.stdout

        def with_log(stage, text, expected):
            path = project / f"device-4-2-{stage}.log"
            path.write_text(text, encoding="utf-8")
            output = run(stage, expected)
            path.write_text(logs[stage], encoding="utf-8")
            return output

        for stage in range(1, 5):
            output = run(stage, 0)
            assert "⚠️" not in output, output

        script = project / "check-4-2-1.py"
        script_source = script.read_text(encoding="utf-8")
        script.unlink()
        assert "⚠️ В проекте нет файла check-4-2-1.py" in run(1, 0)
        script.write_text(script_source + "\n# main(4), bme280_check.py\n", encoding="utf-8")
        driver.write_text(driver_source + "\n// gpio_put(0, 1);\n/* sleep_ms(1); */\n", encoding="utf-8")
        cmake = project / "host-tests/CMakeLists.txt"
        cmake_source = cmake.read_text(encoding="utf-8")
        cmake.write_text(cmake_source + "\n# target_link_libraries(test-bme280 pico_stdlib)\n",
                         encoding="utf-8")
        assert "⚠️" not in run(1, 0), "Комментарии не должны менять результат проверки"
        cmake.write_text(cmake_source, encoding="utf-8")
        driver.write_text(driver_source, encoding="utf-8")

        tabs = {stage: re.sub(r" (-->|<--) ", "\t\\1\t", logs[stage]).replace(" Pa,", "  Pa,")
                for stage in (1, 4)}
        for stage, text in tabs.items():
            with_log(stage, text, 0)

        with_log(1, logs[1].replace("устройство: 2e8a:000a\n", ""), 1)
        with_log(1, logs[1].replace("BME280_OK 0x60", "BME280_OK 0x58", 1), 1)
        with_log(1, logs[1].replace("BME280_IO_ERROR", "BME280_OK"), 1)
        with_log(1, logs[1].replace("проект: 421-bme", "проект: 411-i2c-spi"), 1)
        (project / "device-4-2-1.log").unlink()
        run(1, 1)
        (project / "device-4-2-1.log").write_text(logs[1], encoding="utf-8")

        data = list(re.finditer(r"BME280_OK(?: 0x[0-9A-F]{2}){8}$", logs[2], re.M))
        assert len(data) == 2
        last_byte = data[1].end() - 2
        replacement = f"{int(logs[2][last_byte:last_byte + 2], 16) ^ 1:02X}"
        with_log(2, logs[2][:last_byte] + replacement + logs[2][last_byte + 2:], 1)
        with_log(2, logs[2].replace("<-- BME280_BAD_ARGUMENT", "<-- BME280_OK 1 2 3"), 1)
        with_log(3, re.sub(r"\d+\.\d{3} %RH", "125.118 %RH", logs[3], count=1), 1)
        with_log(3, logs[3].replace("°C,", "C,", 1), 1)

        telemetry = list(re.finditer(r"^\s*(\d+\.\d+) <-- TM .*\n", logs[4], re.M))
        assert len(telemetry) == 7
        for index in (1, 3):
            time = telemetry[index][1]
            start, end = telemetry[index].span(1)
            with_log(4, logs[4][:start] + f"{float(time) + 0.6:.3f}" + logs[4][end:], 1)
        with_log(4, re.sub(r"(^[ \t]*\d+\.\d+ --> measure$)",
                          r"  11.000 <-- TM BME280_IO_ERROR\n\1", logs[4], count=1, flags=re.M), 1)
        with_log(4, re.sub(r"(^[ \t]*\d+\.\d+ --> bme_init)",
                          r"   0.500 <-- TM BME280_IO_ERROR\n\1", logs[4], count=1, flags=re.M), 1)
        start, end = telemetry[5].span()
        with_log(4, logs[4][:start] + logs[4][end:], 1)
        start, end = telemetry[6].span()
        with_log(4, logs[4][:start] + logs[4][end:], 1)
        with_log(4, re.sub(r"(<-- bme_id\n[ \t]*\d+\.\d+ <-- )BME280_OK",
                          r"\1BME280_IO_ERROR", logs[4], count=1), 1)

        driver.write_text(driver_source.replace("id == CHIP_ID", "id == id"), encoding="utf-8")
        assert "❌ Тест драйвера: с чужим ID" in run(1, 1)
        test = project / "test-bme280.c"
        test_source = test.read_text(encoding="utf-8")
        test.write_text("int main(void) { return 0; }\n", encoding="utf-8")
        output = run(1, 1)
        assert "⚠️ Файл 421-bme/test-bme280.c отличается от пособия" in output, output
        assert "❌ Тест драйвера: с чужим ID" in output, output
        test.write_text(test_source, encoding="utf-8")

        unit_errors = (
            ("(*t_fine * 5 + 128) >> 8", "(*t_fine * 5 + 128) >> 7"),
            ("((uint64_t)pressure_q24_8 + 128) / 256", "pressure_q24_8"),
            ("(humidity_q22_10 * 1000 + 512) / 1024", "humidity_q22_10"),
        )
        for index, (correct, wrong) in enumerate(unit_errors):
            assert correct in driver_source, correct
            driver.write_text(driver_source.replace(correct, wrong, 1), encoding="utf-8")
            if index == 0:
                run(1, 0)
                run(2, 0)
            assert "❌ Тест драйвера: контрольный пример" in run(3, 1)

        without_calibration, count_removed = re.subn(
            r"    bme280_calibration_t calibration;\n"
            r"    if \(!read_calibration\(sensor, &calibration\) \|\|\n        ",
            "    if (", driver_source, count=1)
        assert count_removed == 1
        driver.write_text(without_calibration.replace("    sensor->calibration = calibration;\n", ""),
                          encoding="utf-8")
        run(2, 0)
        assert "❌ Тест драйвера: bme280_init сохраняет заводские коэффициенты" in run(3, 1)

        driver.write_text(driver_source.replace(
            "bme280_status_t bme280_init(bme280_t *sensor)\n{",
            "unsigned long long platform_time_us(void *);\n"
            "bme280_status_t bme280_init(bme280_t *sensor)\n{\n    platform_time_us(0);"),
            encoding="utf-8")
        assert "❌ Драйвер не собирается" in run(1, 1)
        driver.write_text(driver_source, encoding="utf-8")

        header = repo / "libs/bme280-driver/bme280-driver.h"
        header_source = header.read_text(encoding="utf-8")
        header.write_text(header_source.replace("bool ready;", "bool ready;\n    int extra;"),
                          encoding="utf-8")
        assert "⚠️ Файл libs/bme280-driver/bme280-driver.h отличается" in run(1, 0)
        header.write_text(header_source.replace("Первой вызывают", "Сначала вызывают"),
                          encoding="utf-8")
        assert "⚠️" not in run(1, 0)
        header.write_text(header_source, encoding="utf-8")

        if sdk and shutil.which("arm-none-eabi-nm"):
            build = dict(quiet, PICO_SDK_PATH=sdk)
            output = run(4, 0, build)
            assert "✅ Логика не вызывает функции Pico SDK" in output, output
            callbacks = project / "logic/api/api-callbacks.c"
            source = callbacks.read_text(encoding="utf-8")
            callbacks.write_text(source.replace(
                "static void bme_id(const command_t *command)\n{",
                "void sleep_ms(uint32_t ms);\n"
                "static void bme_id(const command_t *command)\n{\n    sleep_ms(1);"),
                encoding="utf-8")
            assert "❌ Логика вызывает функции Pico SDK: sleep_ms" in run(4, 1, build)
            callbacks.write_text(source, encoding="utf-8")
        else:
            print("Сборка прошивки не проверялась: нет PICO_SDK_PATH или arm-none-eabi-nm.")
        print(f"Пройдено сценариев 4.2: {count}")


if __name__ == "__main__":
    main()

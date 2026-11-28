#!/usr/bin/env python3
"""Критик-агент STATION ZERO: DEAD LINE.

Запускает лаунчер, лаунчер запускает игру в режиме --critic-test,
после чего собирает человекочитаемый отчёт. Код игры не меняется.

Использование:
    python Tools/critic.py
"""

from __future__ import annotations

import datetime as dt
import os
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / "Build"
REPORTS = ROOT / "Reports"
LAUNCHER = BUILD / "StationZeroLauncher.exe"
GAME = BUILD / "StationZero.exe"
FINAL_REPORT = REPORTS / "critic_report.md"
GAME_REPORT = REPORTS / "critic_game.md"


def run(cmd: list[str], env: dict[str, str], timeout: int) -> tuple[int, str, str]:
    try:
        p = subprocess.run(
            cmd,
            cwd=str(ROOT),
            env=env,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=timeout,
        )
        return p.returncode, p.stdout or "", p.stderr or ""
    except subprocess.TimeoutExpired as exc:
        out = exc.stdout or ""
        err = exc.stderr or ""
        if isinstance(out, bytes):
            out = out.decode("utf-8", "replace")
        if isinstance(err, bytes):
            err = err.decode("utf-8", "replace")
        return -9, out, err + f"\nТаймаут {timeout} с"
    except OSError as exc:
        return -1, "", str(exc)


def main() -> int:
    REPORTS.mkdir(parents=True, exist_ok=True)
    if GAME_REPORT.exists():
        GAME_REPORT.unlink()

    env = os.environ.copy()
    env["SZ_REPORT"] = str(GAME_REPORT)

    critical: list[str] = []
    launcher_log = ""
    launcher_code = 0
    launcher_ok = False

    if not GAME.exists():
        critical.append("Не найден `Build/StationZero.exe` — игра не собрана.")
    if not LAUNCHER.exists():
        critical.append("Не найден `Build/StationZeroLauncher.exe` — лаунчер не собран.")

    if not critical:
        launcher_code, out, err = run(
            [str(LAUNCHER), "--headless", "--", "--critic-run"], env, 240
        )
        launcher_log = out + "\n" + err
        launcher_ok = launcher_code == 0 and GAME_REPORT.exists()
        if not launcher_ok:
            critical.append("Лаунчер не довёл игру до отчёта.")

    # Если лаунчер не сработал, прямой запуск даёт данные для диагностики.
    fallback_used = False
    if not GAME_REPORT.exists() and GAME.exists():
        fallback_used = True
        code2, out2, err2 = run(
            [str(GAME), "--headless", "--", "--critic-test"], env, 240
        )
        launcher_log += f"\n[прямой диагностический запуск, код {code2}]\n{out2}\n{err2}"

    game_text = GAME_REPORT.read_text(encoding="utf-8") if GAME_REPORT.exists() else ""
    checks = len(re.findall(r"^- \[[ x]\]", game_text, flags=re.MULTILINE))
    failed = len(re.findall(r"^- \[ \]", game_text, flags=re.MULTILINE))
    critical_checks = len(
        re.findall(r"^- \[ \].*— \*критический\*", game_text, flags=re.MULTILINE)
    )

    lines: list[str] = [
        "# STATION ZERO: DEAD LINE — отчёт критика",
        "",
        f"Дата: {dt.datetime.now().isoformat(timespec='seconds')}",
        "",
        "## Запуск",
        "",
    ]
    if launcher_ok:
        lines.append("- [x] Лаунчер запущен и передал управление игре.")
        lines.append("- [x] Игра прошла автоматический сценарий.")
    else:
        if GAME.exists():
            lines.append(f"- [ ] Лаунчер не довёл игру до отчёта (код {launcher_code}).")
        else:
            lines.append("- [ ] Сборка игры не найдена.")
        if fallback_used:
            lines.append("- [~] Использован прямой диагностический запуск.")
    lines.append("")

    if game_text:
        body = game_text
        first_nl = body.find("\n")
        if first_nl >= 0 and body.startswith("# "):
            body = body[first_nl + 1 :]
        body = body.replace("\n## ", "\n### ")
        lines.append("## Игра")
        lines.append(body.rstrip())
        lines.append("")
    else:
        lines.extend(["## Игра", "", "- [ ] Отчёт игры не создан.", ""])

    error_lines = [
        ln.strip()
        for ln in launcher_log.splitlines()
        if re.search(r"SCRIPT ERROR|Parse Error|Compile Error|ERROR:|WARNING:", ln)
    ]
    # Повторяющиеся служебные строки не нужны человеку.
    cleaned: list[str] = []
    for ln in error_lines:
        if ln not in cleaned:
            cleaned.append(ln)
    lines.extend(["## Консоль", ""])
    if cleaned:
        for ln in cleaned[:20]:
            lines.append(f"- `{ln}`")
    else:
        lines.append("- Ошибок и предупреждений в консоли не найдено.")
    lines.append("")

    if critical:
        for c in critical:
            lines.append(f"- **Критично:** {c}")
        lines.append("")

    status = "PASS" if failed == 0 and not critical else "FAIL"
    lines.extend(
        [
            "## Вердикт",
            "",
            f"- Проверок: **{checks}**",
            f"- Провалено: **{failed}**",
            f"- Критических провалов: **{critical_checks}**",
            f"- Статус: **{status}**",
            "",
        ]
    )

    FINAL_REPORT.write_text("\n".join(lines), encoding="utf-8")
    print(f"CRITIC REPORT: {FINAL_REPORT}")
    print(f"CRITIC: checks={checks} failed={failed} critical={critical_checks} status={status}")
    return 0 if status == "PASS" else 1


if __name__ == "__main__":
    sys.exit(main())

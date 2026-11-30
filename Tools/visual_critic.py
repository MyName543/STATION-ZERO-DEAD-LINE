#!/usr/bin/env python3
"""Визуальный критик STATION ZERO: DEAD LINE.

Запускает игру в режиме `--shots`, разбирает кадры по яркости, контрасту,
обрезке интерфейса и различию «обычный кадр / прицел», затем пишет
человекочитаемый отчёт и контактный лист для быстрого просмотра.

Использование:
    python Tools/visual_critic.py
    python Tools/visual_critic.py --no-run   # разобрать уже снятые кадры
"""

from __future__ import annotations

import argparse
import datetime as dt
import os
import shutil
import subprocess
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
GODOT_DIR = ROOT / "Godot"
REPORTS = ROOT / "Reports"
SHOTS = REPORTS / "visual_shots"
REPORT = REPORTS / "visual_critic.md"
SHEET = REPORTS / "visual_contact_sheet.png"

# Порядок и подписи кадров. Новые локации идут последними.
SHOT_TITLES = {
    "01_menu": "Главное меню",
    "01b_coop": "Кооператив EOS",
    "02_settings": "Настройки",
    "03_bunker": "Бункер",
    "03b_armory": "Оружейный шкаф",
    "04_bunker_pause": "Пауза в бункере",
    "05_transit": "Перегон",
    "06_transit_arrived": "Прибытие состава",
    "07_expedition": "Вылазка",
    "08_expedition_aim": "Вылазка: прицел",
    "09_expedition_pause": "Пауза в вылазке",
    "10_depot_yard": "Станция «Угольная»",
    "10_sorting_hill": "Сортировочная горка",
    "10_rift_edge": "Кромка разлома",
    "10_gas_station": "Заправка",
    "10_shop": "Магазин",
    "10_mall": "Торговый центр",
    "10_police_station": "Полицейский участок",
    "10_post_office": "Почта",
    "10_houses": "Дома",
    "10_warehouse": "Склад",
    "10_factory": "Завод",
    "10_car_dealership": "Автосалон",
    "10_moto_dealership": "Мотосалон",
}


class Check:
    def __init__(self, ok: bool, name: str, detail: str = "", severity: str = "средний"):
        self.ok = ok
        self.name = name
        self.detail = detail
        self.severity = severity

    def line(self) -> str:
        mark = "x" if self.ok else " "
        suffix = f" — {self.detail}" if self.detail else ""
        return f"- [{mark}] {self.name}{suffix}"


def luma(img: np.ndarray) -> np.ndarray:
    return 0.2126 * img[:, :, 0] + 0.7152 * img[:, :, 1] + 0.0722 * img[:, :, 2]


def region(img: np.ndarray, x0: float, x1: float, y0: float, y1: float) -> np.ndarray:
    h, w = img.shape[:2]
    return img[int(h * y0) : int(h * y1), int(w * x0) : int(w * x1)]


def relative_contrast(fg: float, bg: float) -> float:
    def channel(v: float) -> float:
        return v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4

    a = channel(max(0.0, min(1.0, fg))) + 0.05
    b = channel(max(0.0, min(1.0, bg))) + 0.05
    return max(a, b) / min(a, b)


def hud_contrast(img: np.ndarray, x0: float, x1: float, y0: float, y1: float) -> float:
    """Контраст между фоном панели (медиана) и самым ярким текстом (p99)."""
    y = luma(region(img, x0, x1, y0, y1))
    # Заголовок — несколько коротких строк, поэтому p99 задевает в основном
    # фон. p99.9 попадает в яркость самих букв.
    return relative_contrast(float(np.percentile(y, 99.9)), float(np.median(y)))


def edge_text_pixels(img: np.ndarray, x0: float, x1: float, rows: int = 2) -> float:
    """Доля ярких пикселей в верхних строках области — признак обрезки текста."""
    y = luma(region(img, x0, x1, 0.0, 1.0))[:rows]
    return float(np.mean(y > 0.45))


def analyse(path: Path) -> tuple[list[Check], dict]:
    img = np.asarray(Image.open(path).convert("RGB"), dtype=np.float32) / 255.0
    y = luma(img)
    stats = {
        "mean": float(np.mean(y)),
        "p05": float(np.percentile(y, 5)),
        "p95": float(np.percentile(y, 95)),
        "std": float(np.std(y)),
    }
    checks: list[Check] = []

    # 1. Кадр не должен быть чёрным или выбеленным.
    checks.append(Check(stats["mean"] >= 0.025,
                        "Средняя яркость", f"{stats['mean']:.3f}", "критический"))
    checks.append(Check(stats["p95"] >= 0.10,
                        "Есть светлые акценты", f"p95={stats['p95']:.3f}"))

    # 2. Большие полностью чёрные зоны — частая причина «пустого» кадра.
    cells = []
    for gy in range(3):
        for gx in range(3):
            cell = y[gy * y.shape[0] // 3 : (gy + 1) * y.shape[0] // 3,
                     gx * y.shape[1] // 3 : (gx + 1) * y.shape[1] // 3]
            cells.append(float(np.percentile(cell, 95)))
    black_cells = sum(1 for c in cells if c < 0.02)
    checks.append(Check(black_cells == 0,
                        "Нет полностью чёрных третей кадра",
                        f"чёрных ячеек: {black_cells}/9", "низкий"))

    # 3. Контраст HUD в левом верхнем углу. На меню, настройках и паузе
    # там не HUD, а оверлей — эту проверку к ним не применяем.
    if path.stem == "03_bunker" or path.stem.startswith(("07_", "08_", "10_")):
        hud = hud_contrast(img, 0.01, 0.22, 0.015, 0.105)
        checks.append(Check(hud >= 4.5, "Контраст заголовка HUD",
                            f"{hud:.1f}:1 (норма >= 4.5:1)", "средний"))

    # 4. Подсказка в бункере не должна касаться верхнего края.
    if path.stem == "03_bunker":
        clipped = edge_text_pixels(img, 0.70, 0.995)
        checks.append(Check(clipped < 0.002, "Подсказка не обрезана сверху",
                            f"ярких пикселей в кромке: {clipped:.4f}", "средний"))

    # 5. Кнопка «Выйти на путь» после прибытия.
    if path.stem == "06_transit_arrived":
        btn = region(img, 0.83, 0.995, 0.90, 0.995)
        by = luma(btn)
        checks.append(Check(float(np.percentile(by, 99)) > 0.40 and float(np.std(by)) > 0.02,
                            "Кнопка выхода видна", f"p99={np.percentile(by, 99):.2f}"))

    # 6. Новые площадки: в центре кадра должна быть геометрия, а не пустота.
    if path.stem.startswith("10_"):
        centre = luma(region(img, 0.18, 0.82, 0.18, 0.78))
        checks.append(Check(float(np.std(centre)) > 0.03,
                            "Площадка читается в центре",
                            f"std={np.std(centre):.3f}"))

    return checks, stats


def compare_aim(shots: dict[str, np.ndarray]) -> list[Check]:
    a = shots.get("07_expedition")
    b = shots.get("08_expedition_aim")
    if a is None or b is None:
        return [Check(False, "Кадры прицела сняты", "нет 07/08", "критический")]
    diff = np.abs(a - b)
    changed = float(np.mean(np.max(diff, axis=2) > 0.05))
    mean_diff = float(np.mean(diff))
    return [
        Check(changed > 0.02, "Прицел меняет кадр",
              f"изменено {changed * 100:.1f}% пикселей", "критический"),
        Check(mean_diff > 0.01, "Прицел заметно смещает камеру",
              f"средняя разница {mean_diff:.3f}", "средний"),
    ]


def contact_sheet(paths: list[Path]) -> None:
    if not paths:
        return
    thumb_w, thumb_h = 480, 270
    cols = 3
    rows = (len(paths) + cols - 1) // cols
    sheet = Image.new("RGB", (cols * thumb_w, rows * (thumb_h + 28)), (12, 14, 13))
    draw = ImageDraw.Draw(sheet)
    try:
        font = ImageFont.truetype("arial.ttf", 18)
    except OSError:
        font = ImageFont.load_default()
    for i, p in enumerate(paths):
        im = Image.open(p).convert("RGB")
        im.thumbnail((thumb_w, thumb_h))
        x = (i % cols) * thumb_w
        y = (i // cols) * (thumb_h + 28)
        sheet.paste(im, (x + (thumb_w - im.width) // 2, y))
        label = SHOT_TITLES.get(p.stem, p.stem)
        draw.text((x + 8, y + thumb_h + 3), label, fill=(210, 205, 190), font=font)
    sheet.save(SHEET)


def run_shots(timeout: int = 300) -> tuple[int, str]:
    godot = os.environ.get("GODOT_BIN", "").strip()
    if not godot:
        godot = shutil.which("godot")
    if not godot:
        return -1, "godot не найден в PATH (задайте GODOT_BIN)"
    if SHOTS.exists():
        shutil.rmtree(SHOTS, ignore_errors=True)
    SHOTS.mkdir(parents=True, exist_ok=True)
    env = os.environ.copy()
    env["SZ_SHOTS"] = str(SHOTS)
    try:
        p = subprocess.run(
            [godot, "--path", str(GODOT_DIR), "--", "--shots"],
            cwd=str(ROOT), env=env, capture_output=True, text=True,
            encoding="utf-8", errors="replace", timeout=timeout,
        )
        return p.returncode, (p.stdout or "") + "\n" + (p.stderr or "")
    except subprocess.TimeoutExpired:
        return -9, f"Таймаут {timeout} с"
    except OSError as exc:
        return -1, str(exc)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--no-run", action="store_true", help="не запускать игру")
    args = parser.parse_args()

    REPORTS.mkdir(parents=True, exist_ok=True)
    log = ""
    if not args.no_run:
        print("VISUAL CRITIC: снимаю кадры...")
        code, log = run_shots()
        if code != 0:
            print(f"VISUAL CRITIC: игра завершилась с кодом {code}")

    paths = sorted(SHOTS.glob("*.png"), key=lambda p: p.name)
    if not paths:
        print("VISUAL CRITIC: кадров нет")
        return 1

    all_checks: dict[str, list[Check]] = {}
    stats: dict[str, dict] = {}
    raw: dict[str, np.ndarray] = {}
    for p in paths:
        checks, st = analyse(p)
        all_checks[p.stem] = checks
        stats[p.stem] = st
        raw[p.stem] = np.asarray(Image.open(p).convert("RGB"), dtype=np.float32) / 255.0

    if "07_expedition" in all_checks:
        all_checks["07_expedition"].extend(compare_aim(raw))

    contact_sheet(paths)

    failed = [c for checks in all_checks.values() for c in checks if not c.ok]
    critical = [c for c in failed if c.severity == "критический"]
    warnings = [c for c in failed if c.severity != "критический"]

    lines: list[str] = [
        "# STATION ZERO: DEAD LINE — визуальный критик",
        "",
        f"Дата: {dt.datetime.now().isoformat(timespec='seconds')}",
        "",
        "## Сводка",
        "",
        f"- Кадров: **{len(paths)}**",
        f"- Провалов: **{len(failed)}**",
        f"- Критических: **{len(critical)}**",
        f"- Предупреждений: **{len(warnings)}**",
        f"- Контактный лист: `{SHEET.relative_to(ROOT)}`",
        "",
    ]

    if failed:
        lines.append("## Что чинить")
        lines.append("")
        for c in failed:
            lines.append(f"- **{c.severity.capitalize()}** · {c.name}" + (f" — {c.detail}" if c.detail else ""))
        lines.append("")

    lines.append("## Кадры")
    lines.append("")
    for p in paths:
        st = stats[p.stem]
        lines.append(f"### {SHOT_TITLES.get(p.stem, p.stem)} (`{p.name}`)")
        lines.append("")
        lines.append(f"Яркость: mean={st['mean']:.3f}, p05={st['p05']:.3f}, "
                     f"p95={st['p95']:.3f}, std={st['std']:.3f}")
        lines.append("")
        for c in all_checks[p.stem]:
            lines.append(c.line())
        lines.append("")

    lines.extend([
        "## Как читать отчёт",
        "",
        "- `[ ]` — эвристика не прошла; смотри кадр и решай, баг это или замысел.",
        "- Контраст HUD считается по формуле WCAG: 4.5:1 — комфортный минимум для мелкого текста.",
        "- «Нет чёрных третей» — мягкая проверка: в бункере ночь может быть замыслом.",
        "- Разница 07/08 доказывает, что прицел действительно меняет камеру, а не только HUD.",
        "",
    ])

    if log.strip():
        lines.extend(["## Лог запуска", "", "```", log.strip()[-4000:], "```", ""])

    REPORT.write_text("\n".join(lines), encoding="utf-8")
    print(f"VISUAL CRITIC REPORT: {REPORT}")
    print(f"VISUAL CRITIC: shots={len(paths)} failed={len(failed)} critical={len(critical)}")
    return 0 if not critical else 1


if __name__ == "__main__":
    sys.exit(main())

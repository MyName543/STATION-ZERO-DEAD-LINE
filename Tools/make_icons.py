"""Генерация иконок игры/лаунчера и загрузочных экранов.

Запуск:  python Tools/make_icons.py
Требует Pillow. Источник — фото "С текстом.jpeg" в корне проекта:
иконки — квадратный кроп, загрузочные экраны — логотип с фото
(фон вырезается, чёрное перекрашивается в кремовый) и текстом.
"""

from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
GODOT = ROOT / "Godot"
LAUNCHER = ROOT / "Launcher"

SIZES = [(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)]

ICON_SOURCE = ROOT / "С текстом.jpeg"

BG_TOP = (17, 21, 17)
BG_BOTTOM = (6, 8, 7)
FRAME = (46, 52, 45, 255)
CREAM = (222, 215, 198, 255)
AMBER = (224, 163, 74, 255)
LINE = (200, 118, 26, 255)
DIM = (142, 136, 120, 255)

# Границы логотипа на исходном фото: символ + надпись STATION ZERO.
LOGO_BOX = (40, 145, 977, 829)

FONT_BOLD = "C:/Windows/Fonts/bahnschrift.ttf"
FONT_MONO = "C:/Windows/Fonts/consola.ttf"


def load_icon_source(size: int = 1024) -> Image.Image:
    """Иконка из фото: центральный квадратный кроп и ресайз."""
    img = Image.open(ICON_SOURCE).convert("RGBA")
    side = min(img.size)
    left = (img.width - side) // 2
    top = (img.height - side) // 2
    img = img.crop((left, top, left + side, top + side))
    return img.resize((size, size), Image.LANCZOS)


def load_logo() -> Image.Image:
    """Логотип с фото без белого фона, перекрашенный в кремовый."""
    img = Image.open(ICON_SOURCE).convert("RGB")
    gray = img.convert("L")
    alpha = gray.point(lambda v: 0 if v >= 240 else 255 - v)
    logo = Image.new("RGBA", img.size, CREAM)
    logo.putalpha(alpha)
    return logo.crop(LOGO_BOX)


def save_ico(img: Image.Image, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    img.save(path, format="ICO", sizes=SIZES)


def _font(path: str, size: int) -> ImageFont.FreeTypeFont:
    try:
        return ImageFont.truetype(path, size)
    except Exception:
        return ImageFont.truetype("C:/Windows/Fonts/arialbd.ttf", size)


def _spaced_text(draw: ImageDraw.ImageDraw, text: str, font, center_x: int,
                 y: int, fill, spacing: int) -> None:
    widths = [draw.textlength(ch, font=font) for ch in text]
    total = int(sum(widths) + spacing * (len(text) - 1))
    x = center_x - total / 2
    for ch, cw in zip(text, widths):
        draw.text((x, y), ch, font=font, fill=fill)
        x += cw + spacing


def _splash(width: int, height: int, logo_ratio: float, logo_top: int,
            subtitle: str, sub_y: int, line_y: int, foot_y: int,
            foot: str, logo: Image.Image) -> Image.Image:
    img = Image.new("RGB", (width, height), BG_TOP)
    draw = ImageDraw.Draw(img)

    for y in range(height):
        t = y / (height - 1)
        draw.line(
            [(0, y), (width, y)],
            fill=tuple(int(BG_TOP[i] + (BG_BOTTOM[i] - BG_TOP[i]) * t) for i in range(3)),
        )

    draw.rectangle([54, 54, width - 54, height - 54], outline=FRAME, width=2)

    logo_w = int(width * logo_ratio)
    logo_h = int(logo.height * logo_w / logo.width)
    logo = logo.resize((logo_w, logo_h), Image.LANCZOS)
    img.paste(logo, ((width - logo_w) // 2, logo_top), logo)

    sub_size = int(height * 0.05)
    sub_font = _font(FONT_BOLD, sub_size)
    _spaced_text(draw, subtitle, sub_font, width // 2, sub_y, AMBER, int(sub_size * 0.32))

    draw.line([(int(width / 2 - width * 0.11), line_y),
               (int(width / 2 + width * 0.11), line_y)], fill=LINE, width=3)

    foot_font = _font(FONT_MONO, int(height * 0.022))
    foot_w = draw.textlength(foot, font=foot_font)
    draw.text(((width - foot_w) / 2, foot_y), foot, font=foot_font, fill=DIM)

    return img


def build_splash(logo: Image.Image) -> Image.Image:
    """Загрузочный экран игры: пропорции окна 1600×900."""
    return _splash(
        1920, 1080, 0.43, 130, "DEAD LINE", 748, 838, 900,
        "БУНКЕР-ДЕПО «УГОЛЬНАЯ»  ·  СЕКТОР 07", logo,
    )


def build_launcher_splash(logo: Image.Image) -> Image.Image:
    """Загрузочный экран лаунчера: пропорции его окна 780×460."""
    return _splash(
        1560, 920, 0.40, 85, "LAUNCHER", 610, 682, 760,
        "ПАНЕЛЬ ОБНОВЛЕНИЙ  ·  GITHUB RELEASES", logo,
    )


def main() -> None:
    logo = load_icon_source(1024)
    save_ico(logo, GODOT / "icon.ico")
    save_ico(logo, LAUNCHER / "icon.ico")
    logo.save(GODOT / "icon.png")
    logo.save(LAUNCHER / "icon.png")

    # PNG 256 нужен для README/документации и как запасной вариант
    logo.resize((256, 256), Image.LANCZOS).save(GODOT / "icon_256.png")

    mark = load_logo()
    build_splash(mark).save(GODOT / "assets" / "ui" / "boot_splash.png")
    (LAUNCHER / "assets").mkdir(parents=True, exist_ok=True)
    build_launcher_splash(mark).save(LAUNCHER / "assets" / "boot_splash.png")

    print("icons:", (GODOT / "icon.ico").stat().st_size,
          (LAUNCHER / "icon.ico").stat().st_size)
    print("splash:", (GODOT / "assets" / "ui" / "boot_splash.png").stat().st_size,
          (LAUNCHER / "assets" / "boot_splash.png").stat().st_size)


if __name__ == "__main__":
    main()

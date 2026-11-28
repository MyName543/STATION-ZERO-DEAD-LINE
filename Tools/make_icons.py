"""Генерация иконок игры/лаунчера и загрузочного экрана.

Запуск:  python Tools/make_icons.py
Требует Pillow. Никаких внешних ассетов: всё рисуется кодом,
поэтому иконки можно пересобрать в любой момент.
"""

from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
GODOT = ROOT / "Godot"
LAUNCHER = ROOT / "Launcher"

DARK = (18, 19, 15, 255)
AMBER = (200, 118, 26, 255)
AMBER_HI = (224, 163, 74, 255)
TEAL = (46, 111, 112, 255)
GRAY = (141, 138, 126, 255)
BORDER = (64, 70, 62, 255)
TEXT = (222, 215, 198, 255)
DIM = (142, 136, 120, 255)

SIZES = [(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)]


def draw_logo(size: int = 1024) -> Image.Image:
    """Знак: рельсы, тоннель и шеврон — читается даже в 16 px."""
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    k = size / 1024.0

    def p(x: float, y: float) -> tuple[float, float]:
        return (x * k, y * k)

    def w(v: float) -> int:
        return max(1, int(round(v * k)))

    d.rounded_rectangle(
        [28 * k, 28 * k, 996 * k, 996 * k],
        radius=196 * k,
        fill=DARK,
        outline=BORDER,
        width=w(9),
    )

    # Мягкое свечение под основными линиями
    glow = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    for y in (416, 672):
        gd.line([p(144, y), p(880, y)], fill=(200, 118, 26, 90), width=w(64))
    gd.line([p(512, 96), p(512, 928)], fill=(46, 111, 112, 90), width=w(56))
    glow = glow.filter(ImageFilter.GaussianBlur(radius=18 * k))
    img.alpha_composite(glow)

    # Рельсы
    for y in (416, 672):
        d.line([p(144, y), p(880, y)], fill=AMBER, width=w(34))
    # Ось тоннеля
    d.line([p(512, 96), p(512, 928)], fill=TEAL, width=w(28))
    # Кольцо
    r = 176 * k
    cx, cy = 512 * k, 416 * k
    d.ellipse([cx - r, cy - r, cx + r, cy + r], outline=AMBER_HI, width=w(46))
    # Шеврон
    d.line([p(336, 672), p(512, 416), p(688, 672)], fill=GRAY, width=w(32), joint="curve")

    return img


def save_ico(img: Image.Image, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    img.save(path, format="ICO", sizes=SIZES)


def font(path: str, size: int) -> ImageFont.FreeTypeFont:
    try:
        f = ImageFont.truetype(path, size)
        try:
            f.set_variation_by_name("Bold")
        except Exception:
            pass
        return f
    except Exception:
        return ImageFont.truetype("C:/Windows/Fonts/arialbd.ttf", size)


def spaced_text(draw: ImageDraw.ImageDraw, text: str, fnt, center_x: int,
                y: int, fill, spacing: int) -> tuple[int, int, int, int]:
    widths = [draw.textlength(ch, font=fnt) for ch in text]
    total = int(sum(widths) + spacing * (len(text) - 1))
    x = center_x - total / 2
    for ch, cw in zip(text, widths):
        draw.text((x, y), ch, font=fnt, fill=fill)
        x += cw + spacing
    return (int(center_x - total / 2), y, int(center_x + total / 2), y + fnt.size)


def build_splash() -> Image.Image:
    width, height = 1920, 1080
    img = Image.new("RGB", (width, height), (9, 11, 9))

    # Вертикальный градиент
    top = (17, 21, 17)
    bottom = (6, 8, 7)
    grad = Image.new("RGB", (1, height))
    for y in range(height):
        t = y / (height - 1)
        grad.putpixel((0, y), tuple(
            int(top[i] + (bottom[i] - top[i]) * t) for i in range(3)))
    img = grad.resize((width, height))

    # Виньетка
    vignette = Image.new("L", (width, height), 0)
    vd = ImageDraw.Draw(vignette)
    vd.ellipse([-width * 0.25, -height * 0.35, width * 1.25, height * 1.35], fill=255)
    vignette = vignette.filter(ImageFilter.GaussianBlur(220))
    black = Image.new("RGB", (width, height), (0, 0, 0))
    img = Image.composite(img, black, vignette)

    draw = ImageDraw.Draw(img)

    # Тонкая рамка
    draw.rectangle([54, 54, width - 54, height - 54], outline=(46, 52, 45), width=2)

    logo = draw_logo(320)
    img.paste(logo, ((width - 320) // 2, 200), logo)

    title_font = font("C:/Windows/Fonts/bahnschrift.ttf", 116)
    spaced_text(draw, "STATION ZERO", title_font, width // 2, 560, TEXT, 10)

    sub_font = font("C:/Windows/Fonts/bahnschrift.ttf", 54)
    spaced_text(draw, "DEAD LINE", sub_font, width // 2, 700, AMBER_HI, 22)

    draw.line([(width // 2 - 210, 800), (width // 2 + 210, 800)], fill=AMBER, width=2)

    foot_font = font("C:/Windows/Fonts/consola.ttf", 24)
    foot = "БУНКЕР-ДЕПО «УГОЛЬНАЯ»  ·  СЕКТОР 07"
    fw = draw.textlength(foot, font=foot_font)
    draw.text(((width - fw) / 2, 842), foot, font=foot_font, fill=DIM)

    tiny_font = font("C:/Windows/Fonts/consola.ttf", 18)
    tiny = "ПРОТОТИП  ·  GODOT 4.7"
    tw = draw.textlength(tiny, font=tiny_font)
    draw.text(((width - tw) / 2, 982), tiny, font=tiny_font, fill=(78, 84, 74))

    return img


def build_launcher_splash() -> Image.Image:
    """Загрузочный экран лаунчера: пропорции его окна 780×460."""
    width, height = 1560, 920
    top = (16, 20, 16)
    bottom = (6, 8, 7)
    grad = Image.new("RGB", (1, height))
    for y in range(height):
        t = y / (height - 1)
        grad.putpixel((0, y), tuple(
            int(top[i] + (bottom[i] - top[i]) * t) for i in range(3)))
    img = grad.resize((width, height))

    vignette = Image.new("L", (width, height), 0)
    vd = ImageDraw.Draw(vignette)
    vd.ellipse([-width * 0.25, -height * 0.35, width * 1.25, height * 1.35], fill=255)
    vignette = vignette.filter(ImageFilter.GaussianBlur(200))
    img = Image.composite(img, Image.new("RGB", (width, height), (0, 0, 0)), vignette)

    draw = ImageDraw.Draw(img)
    draw.rectangle([44, 44, width - 44, height - 44], outline=(46, 52, 45), width=2)

    logo = draw_logo(260)
    img.paste(logo, ((width - 260) // 2, 150), logo)

    title_font = font("C:/Windows/Fonts/bahnschrift.ttf", 84)
    spaced_text(draw, "STATION ZERO", title_font, width // 2, 448, TEXT, 8)

    sub_font = font("C:/Windows/Fonts/bahnschrift.ttf", 40)
    spaced_text(draw, "LAUNCHER", sub_font, width // 2, 566, AMBER_HI, 18)

    draw.line([(width // 2 - 170, 648), (width // 2 + 170, 648)], fill=AMBER, width=2)

    foot_font = font("C:/Windows/Fonts/consola.ttf", 22)
    foot = "ПАНЕЛЬ ОБНОВЛЕНИЙ  ·  GITHUB RELEASES"
    fw = draw.textlength(foot, font=foot_font)
    draw.text(((width - fw) / 2, 686), foot, font=foot_font, fill=DIM)

    tiny_font = font("C:/Windows/Fonts/consola.ttf", 18)
    tiny = "STATION ZERO: DEAD LINE"
    tw = draw.textlength(tiny, font=tiny_font)
    draw.text(((width - tw) / 2, 806), tiny, font=tiny_font, fill=(78, 84, 74))

    return img


def main() -> None:
    logo = draw_logo(1024)

    save_ico(logo, GODOT / "icon.ico")
    save_ico(logo, LAUNCHER / "icon.ico")

    # PNG 256 нужен для README/документации и как запасной вариант
    logo.resize((256, 256), Image.LANCZOS).save(GODOT / "icon_256.png")

    splash = build_splash()
    splash.save(GODOT / "assets" / "ui" / "boot_splash.png")

    launcher_splash = build_launcher_splash()
    (LAUNCHER / "assets").mkdir(parents=True, exist_ok=True)
    launcher_splash.save(LAUNCHER / "assets" / "boot_splash.png")

    print("icons:", (GODOT / "icon.ico").stat().st_size,
          (LAUNCHER / "icon.ico").stat().st_size)
    print("splash:", (GODOT / "assets" / "ui" / "boot_splash.png").stat().st_size,
          (LAUNCHER / "assets" / "boot_splash.png").stat().st_size)


if __name__ == "__main__":
    main()

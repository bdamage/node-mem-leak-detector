import argparse
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont


def build_from_source(source_path: Path, size: int = 1024, padding_ratio: float = 0.06) -> Image.Image:
    source = Image.open(source_path).convert("RGBA")

    canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(canvas)

    margin = int(size * padding_ratio)
    inner_size = size - (margin * 2)

    source.thumbnail((inner_size, inner_size), Image.Resampling.LANCZOS)
    x = (size - source.width) // 2
    y = (size - source.height) // 2
    canvas.paste(source, (x, y), source)

    alpha_bbox = source.getchannel("A").getbbox()
    if alpha_bbox is not None:
        bg = Image.new("RGBA", (size, size), (0, 0, 0, 0))
        bg_draw = ImageDraw.Draw(bg)
        for y_idx in range(size):
            t = y_idx / (size - 1)
            r = int(10 + (22 * (1 - t) + 8 * t))
            g = int(20 + (45 * (1 - t) + 65 * t))
            b = int(40 + (95 * (1 - t) + 120 * t))
            bg_draw.line([(0, y_idx), (size, y_idx)], fill=(r, g, b, 255))

        mask = Image.new("L", (size, size), 0)
        mask_draw = ImageDraw.Draw(mask)
        mask_draw.rounded_rectangle((40, 40, size - 40, size - 40), radius=220, fill=255)
        rounded_bg = Image.new("RGBA", (size, size), (0, 0, 0, 0))
        rounded_bg.paste(bg, (0, 0), mask)
        rounded_bg.alpha_composite(canvas)
        return rounded_bg

    return canvas


def build_classic_icon(size: int = 1024) -> Image.Image:
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)

    bg = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    bg_draw = ImageDraw.Draw(bg)
    for y in range(size):
        t = y / (size - 1)
        r = int(25 + (16 * (1 - t) + 10 * t))
        g = int(45 + (90 * (1 - t) + 130 * t))
        b = int(100 + (170 * (1 - t) + 100 * t))
        bg_draw.line([(0, y), (size, y)], fill=(r, g, b, 255))

    mask = Image.new("L", (size, size), 0)
    mask_draw = ImageDraw.Draw(mask)
    mask_draw.rounded_rectangle((40, 40, size - 40, size - 40), radius=220, fill=255)
    img.paste(bg, (0, 0), mask)

    glow = Image.new("RGBA", (size, size), (255, 255, 255, 0))
    glow_draw = ImageDraw.Draw(glow)
    glow_draw.rounded_rectangle((90, 90, size - 90, size - 90), radius=180, fill=(255, 255, 255, 20))
    img.alpha_composite(glow)

    draw.rounded_rectangle((190, 240, 834, 660), radius=70, fill=(255, 255, 255, 46))
    for i in range(1, 5):
        y = 240 + i * 420 // 5
        draw.line((218, y, 806, y), fill=(255, 255, 255, 54), width=8)

    points = [(230, 565), (300, 575), (380, 535), (470, 500), (550, 455), (620, 430), (690, 410), (760, 340)]
    draw.line(points, fill=(244, 78, 98, 255), width=36, joint="curve")
    draw.ellipse((724, 303, 792, 371), fill=(255, 104, 120, 255))

    draw.rounded_rectangle((245, 705, 779, 857), radius=76, fill=(255, 255, 255, 60))

    font = None
    for font_path in [
        "/System/Library/Fonts/SFNS.ttf",
        "/System/Library/Fonts/Supplemental/Arial Bold.ttf",
        "/Library/Fonts/Arial Bold.ttf",
    ]:
        try:
            font = ImageFont.truetype(font_path, 108)
            break
        except Exception:
            continue
    if font is None:
        font = ImageFont.load_default()

    text = "NODE"
    text_bbox = draw.textbbox((0, 0), text, font=font)
    text_w = text_bbox[2] - text_bbox[0]
    text_h = text_bbox[3] - text_bbox[1]
    text_x = 245 + (534 - text_w) // 2
    text_y = 705 + (152 - text_h) // 2 - 8
    draw.text((text_x, text_y), text, font=font, fill=(245, 250, 255, 245))

    return img


def build_minimal_icon(size: int = 1024) -> Image.Image:
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)

    bg = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    bg_draw = ImageDraw.Draw(bg)
    for y in range(size):
        t = y / (size - 1)
        r = int(12 + (10 * (1 - t) + 6 * t))
        g = int(18 + (28 * (1 - t) + 45 * t))
        b = int(36 + (85 * (1 - t) + 105 * t))
        bg_draw.line([(0, y), (size, y)], fill=(r, g, b, 255))

    mask = Image.new("L", (size, size), 0)
    mask_draw = ImageDraw.Draw(mask)
    mask_draw.rounded_rectangle((40, 40, size - 40, size - 40), radius=220, fill=255)
    img.paste(bg, (0, 0), mask)

    panel_rect = (176, 184, 848, 848)
    draw.rounded_rectangle(panel_rect, radius=145, fill=(255, 255, 255, 24), outline=(255, 255, 255, 55), width=5)

    for x in range(250, 790, 90):
        draw.line((x, 250, x, 788), fill=(255, 255, 255, 22), width=3)
    for y in range(260, 790, 90):
        draw.line((246, y, 790, y), fill=(255, 255, 255, 22), width=3)

    bars = [
        (286, 310, 352, 760),
        (382, 390, 448, 760),
        (478, 455, 544, 760),
        (574, 530, 640, 760),
        (670, 610, 736, 760),
    ]
    for index, bar in enumerate(bars):
        alpha = 120 + index * 22
        draw.rounded_rectangle(bar, radius=22, fill=(74, 203, 255, alpha))

    trend_points = [(270, 666), (365, 618), (450, 566), (535, 520), (625, 452), (740, 360)]
    draw.line(trend_points, fill=(255, 98, 126, 255), width=30, joint="curve")
    draw.ellipse((706, 326, 782, 402), fill=(255, 120, 145, 255))

    badge = (250, 104, 780, 228)
    draw.rounded_rectangle(badge, radius=62, fill=(255, 255, 255, 42))

    font = None
    for font_path in [
        "/System/Library/Fonts/SFNS.ttf",
        "/System/Library/Fonts/Supplemental/Arial Bold.ttf",
        "/Library/Fonts/Arial Bold.ttf",
    ]:
        try:
            font = ImageFont.truetype(font_path, 84)
            break
        except Exception:
            continue
    if font is None:
        font = ImageFont.load_default()

    text = "NODE MEM"
    text_bbox = draw.textbbox((0, 0), text, font=font)
    text_w = text_bbox[2] - text_bbox[0]
    text_h = text_bbox[3] - text_bbox[1]
    text_x = badge[0] + (badge[2] - badge[0] - text_w) // 2
    text_y = badge[1] + (badge[3] - badge[1] - text_h) // 2 - 5
    draw.text((text_x, text_y), text, font=font, fill=(242, 249, 255, 245))

    return img


def build_base_icon(variant: str, size: int = 1024) -> Image.Image:
    if variant == "minimal":
        return build_minimal_icon(size)
    return build_classic_icon(size)


def main() -> None:
    parser = argparse.ArgumentParser(description="Generate macOS app icon assets.")
    parser.add_argument(
        "--variant",
        choices=["classic", "minimal"],
        default="classic",
        help="Icon style variant to generate.",
    )
    parser.add_argument(
        "--source",
        type=Path,
        help="Path to a source image to use for icon generation (overrides --variant).",
    )
    parser.add_argument(
        "--padding",
        type=float,
        default=0.06,
        help="Relative padding (0.0-0.3) when using --source. Default: 0.06",
    )
    args = parser.parse_args()

    out_dir = Path("NodeMemLeakDetector/Assets.xcassets/AppIcon.appiconset")
    out_dir.mkdir(parents=True, exist_ok=True)

    sizes = {
        "app-icon-16.png": 16,
        "app-icon-16@2x.png": 32,
        "app-icon-32.png": 32,
        "app-icon-32@2x.png": 64,
        "app-icon-128.png": 128,
        "app-icon-128@2x.png": 256,
        "app-icon-256.png": 256,
        "app-icon-256@2x.png": 512,
        "app-icon-512.png": 512,
        "app-icon-512@2x.png": 1024,
    }

    if args.source is not None:
        if not args.source.exists():
            raise FileNotFoundError(f"Source image not found: {args.source}")
        padding = max(0.0, min(0.3, args.padding))
        base_icon = build_from_source(args.source, 1024, padding)
        mode_label = f"source:{args.source.name}"
    else:
        base_icon = build_base_icon(args.variant, 1024)
        mode_label = args.variant

    for filename, size in sizes.items():
        resized = base_icon.resize((size, size), Image.Resampling.LANCZOS)
        resized.save(out_dir / filename, format="PNG", optimize=True)
        print(f"wrote {filename} ({size}x{size}) [{mode_label}]")


if __name__ == "__main__":
    main()

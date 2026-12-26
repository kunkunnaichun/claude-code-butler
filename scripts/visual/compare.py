"""Produce a compact review sheet and optionally compare against an earlier run."""
import argparse
from itertools import product
from pathlib import Path
from PIL import Image, ImageChops, ImageStat, ImageDraw

backgrounds = ("light", "dark", "mixed")
styles = ("liquid", "classic", "aqua", "platinum", "paper", "graphite", "sequoia")
clients = ("terminal", "desktop")


def read(path):
    with Image.open(path) as image:
        rgb = image.convert("RGB")
    if ImageStat.Stat(rgb.convert("L")).stddev[0] < 8:
        raise ValueError(f"Unexpectedly flat capture: {path}")
    return rgb


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("current", type=Path)
    parser.add_argument("--reference", type=Path)
    parser.add_argument("--originals", action="store_true", help="Check only the two v0.2.2 appearances")
    args = parser.parse_args()
    targets = styles[:2] if args.originals else styles
    sheet = Image.new("RGB", (3 * 304, len(targets) * len(clients) * 384), "#212124")
    draw = ImageDraw.Draw(sheet)
    failed = []
    for row, (client, style) in enumerate(product(clients, targets)):
        previous = None
        for col, bg in enumerate(backgrounds):
            name = f"{client}-{style}-{bg}.png"
            image = read(args.current / name)
            if previous and not ImageChops.difference(previous, image).getbbox():
                raise ValueError(f"Background did not change: {name}")
            previous = image
            if args.reference:
                original = read(args.reference / name)
                if image.size != original.size:
                    raise ValueError(f"Scale or geometry changed: {name}")
                delta = ImageChops.difference(original, image).convert("L")
                fraction = sum(delta.histogram()[17:]) / (image.width * image.height)
                print(f"{name}: {fraction:.2%} changed")
                if fraction > 0.01:
                    failed.append(name)
            thumb = image.copy()
            thumb.thumbnail((296, 352))
            x, y = col * 304 + 4, row * 384
            draw.text((x + 6, y + 6), name[:-4], fill="white")
            sheet.paste(thumb, (x, y + 24))
    sheet.save(args.current / "overview.jpg", quality=92)
    if failed:
        raise SystemExit("Review required: " + ", ".join(failed))


if __name__ == "__main__":
    main()

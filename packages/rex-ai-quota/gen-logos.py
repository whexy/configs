"""Turn provider logos into pixel masks for the terminal renderer.

    python3 gen-logos.py OUT.lua NAME=LOGO.png...

Each logo becomes a WIDTH x HEIGHT grid of "#" (ink) and "." (clear). The
renderer tints the ink with the provider's accent, so only alpha matters.
"""

import sys
from pathlib import Path

from PIL import Image

# Two mask pixels share one terminal cell vertically (half blocks), so a
# 12-cell by 6-row logo is 12 x 12 pixels and keeps the square aspect.
WIDTH = 12
HEIGHT = 12
THRESHOLD = 0.4


def mask(path: Path) -> list[str]:
    image = Image.open(path).convert("RGBA")
    bbox = image.getchannel("A").getbbox()
    if bbox:
        image = image.crop(bbox)
    # Pad to a square so wide marks are not stretched to fill the grid.
    side = max(image.size)
    square = Image.new("RGBA", (side, side))
    square.paste(image, ((side - image.width) // 2, (side - image.height) // 2))
    alpha = square.resize((WIDTH, HEIGHT), Image.Resampling.BOX).getchannel("A")
    return [
        "".join("#" if alpha.getpixel((x, y)) / 255 >= THRESHOLD else "." for x in range(WIDTH))
        for y in range(HEIGHT)
    ]


def main() -> None:
    target = Path(sys.argv[1])
    lines = ["return {"]
    for pair in sys.argv[2:]:
        name, path = pair.split("=", 1)
        lines.append(f'  ["{name}"] = {{')
        lines.extend(f'    "{row}",' for row in mask(Path(path)))
        lines.append("  },")
    lines.append("}")
    target.write_text("\n".join(lines) + "\n")


if __name__ == "__main__":
    main()

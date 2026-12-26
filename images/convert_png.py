#!/usr/bin/env python3
"""Convert a PNG to CGA 2-bpp sprite data in assembly db format.

Indexed PNGs must use palette indices 0 through 3. Other PNGs may contain
at most four RGB colors, which are assigned indices in sorted RGB order.
Rows are stored as even scanlines followed by odd scanlines.
Install Pillow with: python -m pip install Pillow
"""

import argparse
import sys
from itertools import chain

from PIL import Image


def convert(path):
	with Image.open(path) as image:
		width, height = image.size
		row_bytes = (width + 3) // 4
		if not (1 <= width <= 255 and 1 <= height <= 255):
			raise ValueError("image width and height must each be 1..255")

		if image.mode == "P":
			pixels = list(image.getdata())
			if any(pixel > 3 for pixel in pixels):
				raise ValueError("indexed images must use only indices 0..3")
		else:
			colors = list(image.convert("RGB").getdata())
			palette = sorted(set(colors))
			if len(palette) > 4:
				raise ValueError("image must contain at most four RGB colors")
			indices = {color: index for index, color in enumerate(palette)}
			pixels = [indices[color] for color in colors]

	lines = [f"    db {width}, {height}, {row_bytes}"]
	for y in chain(range(0, height, 2), range(1, height, 2)):
		row = pixels[y * width:(y + 1) * width]
		packed = []
		for x in range(0, width, 4):
			group = row[x:x + 4]
			value = sum(pixel << (6 - 2 * i) for i, pixel in enumerate(group))
			packed.append(f"0x{value:02X}")
		lines.append("    db " + ", ".join(packed))
	return "\n".join(lines) + "\n"


def main():
	parser = argparse.ArgumentParser(description=__doc__)
	parser.add_argument("image", help="input PNG image")
	parser.add_argument("-o", "--output", help="output assembly file (default: stdout)")
	args = parser.parse_args()
	try:
		result = convert(args.image)
		if args.output:
			with open(args.output, "w", encoding="utf-8") as output:
				output.write(result)
		else:
			sys.stdout.write(result)
	except (OSError, ValueError) as error:
		parser.error(str(error))


if __name__ == "__main__":
	main()

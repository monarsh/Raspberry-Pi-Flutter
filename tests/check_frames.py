#!/usr/bin/env python3
"""Check that recorded frames are black until the application shows."""
import pathlib
import sys

TEAL = (100, 255, 218)


def load(path):
    data = path.read_bytes()
    magic, size, _, pixels = data.split(b"\n", 3)
    width, height = map(int, size.split())
    return width, height, pixels


def near(frame, x, y, colour):
    width, _, pixels = frame
    at = (y * width + x) * 3
    return all(abs(a - b) < 40 for a, b in zip(pixels[at:at + 3], colour))


def lit_outside_app_text(frame):
    """Count lit pixels outside the centre. Boot text starts at the top left."""
    width, height, pixels = frame
    return sum(1 for y in range(height) for x in range(width)
               if not (250 < x < 774 and 200 < y < 400)
               and max(pixels[(y * width + x) * 3:(y * width + x) * 3 + 3]) > 16)


app_seen = touch_seen = dark = False
clean = True
last = None
for path in sorted(pathlib.Path(sys.argv[1]).glob("frame-*.ppm")):
    frame = load(path)
    width, height, pixels = frame
    lit = sum(1 for i in range(0, len(pixels), 3) if max(pixels[i:i + 3]) > 16)
    touch = (width, height) == (1024, 600) and near(frame, 200, 150, TEAL) and near(frame, 800, 450, TEAL)
    state = (width, height, lit, touch)
    if state != last:
        print(f"{path.name}: {width}x{height}, lit pixels {lit}, two touches {touch}")
        last = state
    touch_seen |= touch
    # Before the driver starts, QEMU draws its own 640x480 message. Ignore it.
    if (width, height) != (1024, 600) or app_seen:
        continue
    if lit == 0:
        dark = True
    elif touch or lit_outside_app_text(frame) == 0:
        app_seen = True
    else:
        clean = False
        print(f"{path.name}: unexpected pixels before the application")
print("dark until the application:", "ok" if dark and clean and app_seen else "FAIL")
print("two-finger touch:", "ok" if touch_seen else "FAIL")
sys.exit(not (dark and clean and app_seen and touch_seen))

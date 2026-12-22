#!/usr/bin/env python3
"""Write an Xcursor theme in which every cursor is transparent."""
import pathlib
import struct
import sys

NAMES = """default left_ptr arrow top_left_arrow pointer hand1 hand2 text xterm ibeam
wait watch progress left_ptr_watch crosshair cross move fleur grab grabbing all-scroll
not-allowed no-drop help context-menu cell copy alias col-resize row-resize none
n-resize s-resize e-resize w-resize ne-resize nw-resize se-resize sw-resize
ew-resize ns-resize nesw-resize nwse-resize zoom-in zoom-out vertical-text""".split()

root = pathlib.Path(sys.argv[1])
(root / "cursors").mkdir(parents=True, exist_ok=True)
(root / "index.theme").write_text("[Icon Theme]\nName=blank\n")
size = 24
image_type = 0xFFFD0002
header = struct.pack("<4sIII", b"Xcur", 16, 0x10000, 1)
toc = struct.pack("<III", image_type, size, 28)
image = struct.pack("<9I", 36, image_type, size, 1, size, size, 0, 0, 0)
(root / "cursors/default").write_bytes(header + toc + image + bytes(size * size * 4))
for name in NAMES[1:]:
    link = root / "cursors" / name
    link.unlink(missing_ok=True)
    link.symlink_to("default")

#!/usr/bin/env python3
"""Write a 256-byte EDID whose only mode is 1024x600 at 60 Hz (CVT, 49 MHz)."""
import sys


def checksum(block):
    return bytes(block) + bytes([-sum(block) % 256])


def descriptor(tag, text):
    return bytes([0, 0, 0, tag, 0]) + (text.encode() + b"\n").ljust(13, b" ")[:13]


def timing(clock_khz, h, v, mm, positive_vsync=True):
    ha, hs, he, ht = h
    va, vs, ve, vt = v
    hb, hfp, hsw = ht - ha, hs - ha, he - hs
    vb, vfp, vsw = vt - va, vs - va, ve - vs
    clock = clock_khz // 10
    return bytes([
        clock & 255, clock >> 8,
        ha & 255, hb & 255, (ha >> 8) << 4 | hb >> 8,
        va & 255, vb & 255, (va >> 8) << 4 | vb >> 8,
        hfp & 255, hsw & 255, (vfp & 15) << 4 | (vsw & 15),
        (hfp >> 8) << 6 | (hsw >> 8) << 4 | (vfp >> 4) << 2 | vsw >> 4,
        mm[0] & 255, mm[1] & 255, (mm[0] >> 8) << 4 | mm[1] >> 8,
        0, 0, 0x18 | (0x04 if positive_vsync else 0),
    ])


base = bytes.fromhex("00ffffffffffff00")
base += bytes([0x2D, 0x2F, 0x01, 0x00, 0, 0, 0, 0, 1, 36, 1, 3])  # maker KIO
base += bytes([0x80, 15, 9, 120, 0x0E])  # digital, 15x9 cm, gamma 2.2, sRGB
base += bytes.fromhex("ee91a3544c99260f5054")  # sRGB
base += bytes(3) + bytes([1, 1] * 8)
base += timing(49000, (1024, 1072, 1168, 1312), (600, 603, 613, 624), (154, 86))
base += descriptor(0xFC, "KIOSK 1024")
base += bytes([0, 0, 0, 0xFD, 0, 55, 65, 30, 45, 6, 0, 10]) + b" " * 6
base += descriptor(0xFF, "1")
base += bytes([1])

# The CTA block marks the display as HDMI, so HDMI audio stays available.
data = bytes([0x23, 0x09, 0x07, 0x01])  # LPCM, 2 channels, 32/44.1/48 kHz
data += bytes([0x83, 0x01, 0, 0])  # front speakers
data += bytes([0x65, 0x03, 0x0C, 0x00, 0x10, 0x00])  # HDMI vendor block
cta = (bytes([2, 3, 4 + len(data), 0x40]) + data).ljust(127, b"\0")

with open(sys.argv[1], "wb") as out:
    out.write(checksum(base) + checksum(cta))

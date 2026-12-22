#!/usr/bin/env python3
"""Create a virtual USB HID touchscreen with the Chito device name, then tap."""
import os
import struct
import time

NAME = b"Chito.Electronics I2CTouch-to_US"
FINGER = bytes.fromhex(
    "0922a102"            # Finger, logical collection
    "0942150025017501950181 02".replace(" ", "")  # tip switch
    + "95078103"          # padding
    + "0951250a75089501 8102".replace(" ", "")    # contact id
    + "0501"              # generic desktop
    + "2600047510 0930 8102".replace(" ", "")     # X, 0..1024
    + "265802 0931 8102".replace(" ", "")         # Y, 0..600
    + "050dc0")
DESCRIPTOR = (bytes.fromhex("050d0904a1018501") + FINGER * 2
              + bytes.fromhex("0954250a750895018102")    # contact count
              + bytes.fromhex("85020955250a75089501b102")  # contact count maximum
              + bytes.fromhex("c0"))

fd = os.open("/dev/uhid", os.O_RDWR)


def send(kind, payload):
    os.write(fd, struct.pack("<I", kind) + payload)


def report(contacts):
    data = b"\x01"
    for i in range(2):
        down, x, y = contacts[i] if i < len(contacts) else (0, 0, 0)
        data += struct.pack("<BBHH", down, i, x, y)
    data += bytes([len(contacts)])
    send(12, struct.pack("<H", len(data)) + data)  # UHID_INPUT2


send(11, struct.pack("<128s64s64sHHIIII4096s", NAME, b"", b"", len(DESCRIPTOR),
                     3, 0x1234, 0x5678, 0, 0, DESCRIPTOR))  # UHID_CREATE2
os.set_blocking(fd, False)
end = time.time() + 900
step = 0
while time.time() < end:
    try:
        event = os.read(fd, 4380)
        kind, request = struct.unpack("<II", event[:8])
        if kind == 9:  # UHID_GET_REPORT
            send(10, struct.pack("<IHH", request, 0, 2) + b"\x02\x02")
        elif kind == 13:  # UHID_SET_REPORT
            send(14, struct.pack("<IH", request, 0))
    except BlockingIOError:
        pass
    # Hold two fingers for 8 seconds, then release them for 2 seconds.
    phase = step % 100
    if phase < 80:
        report([(1, 200, 150), (1, 800, 450)])
    elif phase == 80:
        report([(0, 200, 150), (0, 800, 450)])
    step += 1
    time.sleep(0.1)

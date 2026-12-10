#!/usr/bin/env python3
"""Create an empty Android 4.4 (KitKat bionic) system property area.

Without it glgps crashes right after start with SIGSEGV (si_addr=0x90), because libc
cannot find /dev/__properties__ and ends up dereferencing a NULL pointer.

Format (bionic 4.4, system_properties.c):
  struct prop_area { u32 bytes_used; u32 serial; u32 magic; u32 version; u32 reserved[28]; }
  magic = 0x504f5250 ("PROP"), version = 0xfc6ed0ab
  the header is followed by the root prop_bt node (20 zero bytes) -> bytes_used = 20
Usage:  sudo python3 make-properties.py /opt/android-gps/properties
"""
import struct, sys, os

path = sys.argv[1] if len(sys.argv) > 1 else '/opt/android-gps/properties'
size = 128 * 1024
data = bytearray(size)
struct.pack_into('<IIII', data, 0, 20, 0, 0x504f5250, 0xfc6ed0ab)
with open(path, 'wb') as f:
    f.write(data)
os.chmod(path, 0o644)  # libc rejects the file if it is group/other writable
print('ok:', path)

#!/usr/bin/env python3
"""Check that the BCM4751 GPS chip is alive: wake it (GPIO 162), send autobaud (0x80 bytes)
and print the reply in the MEIF protocol (frames a5 93 ... a5 68), including CONFIG_VALUES
with vendor/product, e.g. "BROADCOM" / "4751A2".

Stop glgps first:  sudo rc-service android-glgps stop
Usage:  sudo python3 bcm4751-probe.py
"""
import os, termios, time, select

TTY = '/dev/ttyTHS2'                       # UART B (serial@70006040)
GPIO = '/sys/class/gpio/gpio162/value'     # PU2 = nSTANDBY

def gpio(v):
    with open(GPIO, 'w') as f:
        f.write(str(v))

if not os.path.isdir('/sys/class/gpio/gpio162'):
    open('/sys/class/gpio/export', 'w').write('162')
    open('/sys/class/gpio/gpio162/direction', 'w').write('out')

fd = os.open(TTY, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
a = termios.tcgetattr(fd)
a[0] = a[1] = a[3] = 0
a[2] = termios.CS8 | termios.CREAD | termios.CLOCAL | termios.CRTSCTS   # 115200 8N1 + RTS/CTS
a[4] = a[5] = termios.B115200
termios.tcsetattr(fd, termios.TCSANOW, a)
termios.tcflush(fd, termios.TCIOFLUSH)

def rd(t):
    out, end = b'', time.time() + t
    while time.time() < end:
        r, _, _ = select.select([fd], [], [], 0.05)
        if r:
            out += os.read(fd, 4096)
    return out

gpio(0); time.sleep(0.3); gpio(1); time.sleep(0.1)
got = b''
for _ in range(60):                       # autobaud: keep sending 0x80 until the chip answers
    os.write(fd, b'\x80' * 0x80)
    got += rd(0.05)
    if got:
        break
got += rd(1.5)
gpio(0)

print(len(got), 'bytes')
for frame in got.split(b'\xa5\x93')[1:]:
    body = frame.split(b'\xa5\x68')[0]
    print('MEIF', body.hex(' '))
txt = ''.join(chr(c) if 32 <= c < 127 else '.' for c in got)
print('ASCII:', txt)

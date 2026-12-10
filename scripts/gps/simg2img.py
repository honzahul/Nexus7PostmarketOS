#!/usr/bin/env python3
"""Minimal converter from an Android sparse image (system.img) to a raw ext4 image.

Usage:  python3 simg2img.py system.img system.raw
(Alternative: the android-tools package / simg2img.)
"""
import struct, sys

def main(src, dst):
    with open(src, 'rb') as f, open(dst, 'wb') as o:
        magic, major, minor, fhs, chs, blk, total_blks, total_chunks, _ = struct.unpack('<IHHHHIIII', f.read(28))
        if magic != 0xED26FF3A:
            raise SystemExit('not a sparse image')
        f.seek(fhs)
        for _ in range(total_chunks):
            ctype, _, csize, _ = struct.unpack('<HHII', f.read(12))
            f.seek(chs - 12, 1)
            n = csize * blk
            if ctype == 0xCAC1:      # raw
                left = n
                while left:
                    buf = f.read(min(left, 1 << 20)); o.write(buf); left -= len(buf)
            elif ctype == 0xCAC2:    # fill
                o.write(f.read(4) * (n // 4))
            elif ctype == 0xCAC3:    # don't care
                o.seek(n, 1)
            elif ctype == 0xCAC4:    # crc32
                f.read(4)
            else:
                raise SystemExit('unknown chunk %x' % ctype)
        o.truncate(total_blks * blk)
    print('ok', total_blks * blk, 'bytes')

if __name__ == '__main__':
    main(sys.argv[1], sys.argv[2])

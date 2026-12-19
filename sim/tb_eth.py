#!/usr/bin/env python3
"""tb_eth.py - helper for tb_eth.vhd (the Ethernet MAC testbench).

  python3 tb_eth.py make    writes rx_frames.txt: frames for the receiver,
                            each with its checksum worked out by zlib
  python3 tb_eth.py check   checks tx_out.txt (what the MAC sent): preamble,
                            padding to 60 bytes and the checksum
"""
import struct
import sys
import zlib

ME = bytes([0x02, 0x65, 0x02, 0x00, 0x00, 0x41])     # the MAC's default address


def frame(dst, payload, good=True):
    src = bytes([0x00, 0x11, 0x22, 0x33, 0x44, 0x55])
    d = dst + src + b'\x08\x00' + payload
    if len(d) < 60:
        d += bytes(60 - len(d))
    fcs = struct.pack('<I', zlib.crc32(d) & 0xffffffff)
    if not good:
        fcs = bytes([fcs[0] ^ 1]) + fcs[1:]
    return d + fcs


def make():
    frames = [
        frame(ME, bytes(range(100))),                   # 1 ours
        frame(ME, bytes(range(10)), good=False),        # 2 bad checksum
        frame(bytes([2, 0x65, 2, 0, 0, 9]), b'x' * 20), # 3 someone else's
        frame(b'\xff' * 6, b'BCAST' * 30),              # 4 broadcast
        frame(ME, b'third' * 4),                        # 5 ours (fills slot 2)
    ]
    with open('rx_frames.txt', 'w') as f:
        for fr in frames:
            f.write(fr.hex() + '\n')


def check():
    b = bytes.fromhex(open('tx_out.txt').read().strip())
    ok = b[:8] == bytes([0x55] * 7 + [0xD5])
    d, fcs = b[8:-4], b[-4:]
    ok = ok and len(d) == 60
    ok = ok and struct.pack('<I', zlib.crc32(d) & 0xffffffff) == fcs
    print('sent frame (preamble, 60 bytes, checksum):', 'ok' if ok else 'FAILED')
    sys.exit(0 if ok else 1)


if __name__ == '__main__':
    {'make': make, 'check': check}[sys.argv[1]]()

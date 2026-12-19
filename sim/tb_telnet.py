#!/usr/bin/env python3
"""tb_telnet.py - checks every frame the telnet engine sent in tb_telnet.vhd
(telnet_out.txt), separately from the testbench: the preamble, the Ethernet
CRC (zlib), and for IP frames the IP header checksum and the TCP or ICMP
checksum (with the TCP pseudo-header)."""
import struct
import sys
import zlib


def csum(b):
    if len(b) % 2:
        b += b'\0'
    s = sum(struct.unpack('>%dH' % (len(b) // 2), b))
    while s >> 16:
        s = (s & 0xFFFF) + (s >> 16)
    return s


fails = 0
frames = [bytes.fromhex(l.strip()) for l in open('telnet_out.txt') if l.strip()]
for n, w in enumerate(frames, 1):
    d, c = w[8:-4], w[-4:]
    ok = w[:8] == bytes([0x55] * 7 + [0xD5]) and struct.pack('<I', zlib.crc32(d) & 0xffffffff) == c
    what = 'ARP'
    if d[12:14] == b'\x08\x00':
        L = struct.unpack('>H', d[16:18])[0]
        ok = ok and csum(d[14:34]) == 0xFFFF
        if d[23] == 6:
            what = 'TCP flags %02X, %d data bytes' % (d[47], L - 40)
            pseudo = d[26:34] + bytes([0, 6]) + struct.pack('>H', L - 20)
            ok = ok and csum(pseudo + d[34:14 + L]) == 0xFFFF
        else:
            what = 'ICMP'
            ok = ok and csum(d[34:14 + L]) == 0xFFFF
    print(('ok      ' if ok else 'FAILED  ') + 'frame %2d: %s' % (n, what))
    fails += 0 if ok else 1
print('ALL %d FRAMES CHECKED OK' % len(frames) if not fails else '%d FAILED' % fails)
sys.exit(1 if fails else 0)

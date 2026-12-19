#!/usr/bin/env python3
"""net_sys.py - helper for tb_c25_net.vhd (NET65 on the whole 10CL025 build).

  python3 net_sys.py make    writes net_in.txt: an ARP question for
                             192.168.0.65 and two pings, with checksums
  python3 net_sys.py check   checks net_out.txt, what the SBC sent back:
                             the Ethernet checksum (zlib), the ARP answer,
                             and the ping replies (IP and ICMP checksums,
                             addresses, the data sent back unchanged)
The card image (netcard.img: the web simulator's card with NET65 saved on
drive A) is made by ../net65/mkcard.js.
"""
import struct
import sys
import zlib

ME_IP = bytes([192, 168, 0, 65])
ME_MAC = bytes([0x02, 0x65, 0x02, 0x00, 0x00, 65])     # NET65: last byte = IP
PC_IP = bytes([192, 168, 0, 10])
PC_MAC = bytes([0x00, 0x11, 0x22, 0x33, 0x44, 0x55])


def csum(b):
    if len(b) % 2:
        b += b'\0'
    s = sum(struct.unpack('>%dH' % (len(b) // 2), b))
    while s >> 16:
        s = (s & 0xFFFF) + (s >> 16)
    return s


def fcs(d):
    if len(d) < 60:
        d += bytes(60 - len(d))
    return d + struct.pack('<I', zlib.crc32(d) & 0xffffffff)


def arp_req():
    return (b'\xff' * 6 + PC_MAC + b'\x08\x06' + bytes([0, 1, 8, 0, 6, 4, 0, 1]) +
            PC_MAC + PC_IP + bytes(6) + ME_IP)


def echo_req(dlen, seq):
    data = bytes((i * 13 + 7) & 255 for i in range(dlen))
    icmp = bytes([8, 0, 0, 0, 0xAB, 0xCD, 0, seq]) + data
    c = 0xFFFF - csum(icmp)
    icmp = icmp[:2] + struct.pack('>H', c) + icmp[4:]
    ip = bytes([0x45, 0]) + struct.pack('>H', 20 + len(icmp)) + bytes([0x12, 0x34, 0x40, 0, 128, 1, 0, 0]) + PC_IP + ME_IP
    c = 0xFFFF - csum(ip)
    ip = ip[:10] + struct.pack('>H', c) + ip[12:]
    return ME_MAC + PC_MAC + b'\x08\x00' + ip + icmp


FRAMES = [arp_req(), echo_req(56, 1), echo_req(1, 2)]


def make():
    with open('net_in.txt', 'w') as f:
        for fr in FRAMES:
            f.write(fcs(fr).hex() + '\n')


def check():
    out = [bytes.fromhex(l.strip()) for l in open('net_out.txt') if l.strip()]
    fails = 0

    def ok(what, cond):
        nonlocal fails
        print(('ok      ' if cond else 'FAILED  ') + what)
        fails += 0 if cond else 1

    ok('3 frames sent', len(out) == 3)
    for i, w in enumerate(out):
        ok('frame %d: preamble' % (i + 1), w[:8] == bytes([0x55] * 7 + [0xD5]))
        d, c = w[8:-4], w[-4:]
        ok('frame %d: Ethernet checksum' % (i + 1), struct.pack('<I', zlib.crc32(d) & 0xffffffff) == c)
        out[i] = d
    if len(out) >= 1:
        a = out[0]
        ok('ARP answer', a[:6] == PC_MAC and a[6:12] == ME_MAC and a[12:14] == b'\x08\x06' and
           a[20:22] == b'\x00\x02' and a[22:28] == ME_MAC and a[28:32] == ME_IP and
           a[32:38] == PC_MAC and a[38:42] == PC_IP)
    for n, (q, r) in enumerate(zip(FRAMES[1:], out[1:])):
        L = 14 + struct.unpack('>H', q[16:18])[0]
        tag = 'ping %d' % (n + 1)
        ok(tag + ': addresses', r[:6] == PC_MAC and r[6:12] == ME_MAC and r[26:30] == ME_IP and r[30:34] == PC_IP)
        ok(tag + ': IP checksum', csum(r[14:34]) == 0xFFFF)
        ok(tag + ': ICMP reply, checksum', r[34] == 0 and csum(r[34:L]) == 0xFFFF)
        ok(tag + ': data unchanged', r[38:L] == q[38:L])
    print('ALL NET SYSTEM CHECKS PASSED' if not fails else '%d FAILED' % fails)
    sys.exit(1 if fails else 0)


if __name__ == '__main__':
    {'make': make, 'check': check}[sys.argv[1]]()

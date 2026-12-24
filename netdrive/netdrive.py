#!/usr/bin/env python3
"""netdrive.py - the network drive server for the SBC65 (10CL025 board).

The SBC's network drive is one OS-65D disk image on this machine, in the
same format as one drive on the SD card (rom/SD.S): 3200 blocks of 512
bytes, block = track*80 + (sector-1)*5 + part, 1,638,400 bytes in all.
The SBC asks for one block at a time by UDP on port 6502 (rom/XROM.S):

  request  "N" "D" op seq block_hi block_lo [512 bytes to write]
           op 1 = read, 2 = write
  answer   "N" "D" op+$80 seq block_hi block_lo status [512 bytes read]
           status 0 = done, 1 = refused (bad block, or read-only)

Usage:
  python3 netdrive.py IMAGE                serve IMAGE (made, empty, if it
                                           doesn't exist)
  python3 netdrive.py IMAGE --from-card CARD --drive B
                                           first copy drive B (as the SBC
                                           mounts it after start-up: drive
                                           letter = slot) out of an SD card
                                           image made by hfe2sd -r
  python3 netdrive.py IMAGE --to-card CARD --drive B
                                           copy IMAGE into a card image's
                                           drive B, then stop
  options: --port 6502   --read-only   --allow 192.168.0.65 (only this SBC)
           --quiet
           --web 8065    also a web page on this port: the disk's files, to
                         download, upload, rename and delete (ndweb.py)
           --printer 192.168.1.50   the SBC's printer (device #4) goes to
                         this network printer; also --print-cmd, --print-dir,
                         --paper letter (ndprint.py)

On the SBC: these lines in the MENU file on drive A (WP65 document),
read at start-up and after a reset:
  ;SERVER 192.168.0.59      this machine's address
  ;DRIVE P                  the drive letter to use for it
"""
import argparse
import contextlib
import os
import socket
import struct
import sys
import threading
import time

try:
    import fcntl
except ImportError:
    fcntl = None

BLK = 512
NBLK = 3200                 # 40 tracks * 80 blocks
SIZE = BLK * NBLK
FIRST = 2048                # the first drive's block on a card (SD.S)


def blank_image():
    """an empty disk: no sectors except the directory on track 12, sectors
    1 and 2 (a page each), 32 entries of 14 '#' and two zero bytes"""
    img = bytearray(SIZE)
    ents = (b'#' * 14 + b'\0\0') * 16
    for sec in (1, 2):
        b = 12 * 80 + (sec - 1) * 5
        img[b * BLK:b * BLK + 4] = bytes([0xA5, 0x12, sec, 1])
        img[(b + 1) * BLK:(b + 1) * BLK + 256] = ents
    return img


def card_slot(card, letter):
    off = (FIRST + (ord(letter.upper()) - ord('A')) * NBLK) * BLK
    return off


def main():
    ap = argparse.ArgumentParser(description='SBC65 network drive server')
    ap.add_argument('image')
    ap.add_argument('--port', type=int, default=6502)
    ap.add_argument('--read-only', action='store_true')
    ap.add_argument('--allow', help='answer only this IP address')
    ap.add_argument('--from-card', metavar='CARD')
    ap.add_argument('--to-card', metavar='CARD')
    ap.add_argument('--drive', default='A')
    ap.add_argument('--quiet', action='store_true')
    ap.add_argument('--web', type=int, metavar='PORT', nargs='?', const=8065,
                    help='also serve a web page of the files (port 8065)')
    ap.add_argument('--web-bind', default='0.0.0.0', metavar='ADDRESS',
                    help='the web page only on this address (e.g. 127.0.0.1)')
    import ndprint
    ndprint.add_args(ap)
    a = ap.parse_args()

    if a.from_card:
        with open(a.from_card, 'rb') as f:
            f.seek(card_slot(a.from_card, a.drive))
            data = f.read(SIZE)
        if len(data) != SIZE:
            sys.exit('the card image has no drive %s' % a.drive)
        with open(a.image, 'wb') as f:
            f.write(data)
        print('drive %s of %s copied to %s' % (a.drive.upper(), a.from_card, a.image))
    if a.to_card:
        with open(a.image, 'rb') as f:
            data = f.read()
        with open(a.to_card, 'r+b') as f:
            f.seek(card_slot(a.to_card, a.drive))
            f.write(data)
        print('%s copied into drive %s of %s' % (a.image, a.drive.upper(), a.to_card))
        return
    if not os.path.exists(a.image):
        with open(a.image, 'wb') as f:
            f.write(blank_image())
        print('made an empty disk image:', a.image)
    if os.path.getsize(a.image) < SIZE:
        with open(a.image, 'ab') as f:
            f.write(bytes(SIZE - os.path.getsize(a.image)))

    img = open(a.image, 'rb' if a.read_only else 'r+b')
    # one thing at a time on the image: a block for the SBC, a change from the
    # web page, or ndfiles.py (which takes the file lock)
    tlock = threading.Lock()

    @contextlib.contextmanager
    def guard():
        with tlock:
            if fcntl:
                fcntl.flock(img, fcntl.LOCK_EX)
            try:
                yield
            finally:
                if not a.read_only:
                    img.flush()
                if fcntl:
                    fcntl.flock(img, fcntl.LOCK_UN)

    if a.web:
        import ndweb
        ndweb.start(img, guard, a.web, a.web_bind, a.read_only, a.image)
        print('web page: http://%s:%d/' % (a.web_bind if a.web_bind != '0.0.0.0'
                                          else socket.gethostname(), a.web))
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.bind(('0.0.0.0', a.port))
    # Answer from the address the SBC asked: a computer with two addresses
    # on one network (cable and Wi-Fi, say) would otherwise answer from
    # whichever one Linux chooses, and the SBC ignores an answer from an
    # address it didn't ask.  (IP_PKTINFO: Linux; elsewhere plain sendto.)
    pktinfo = getattr(socket, 'IP_PKTINFO', 8 if sys.platform.startswith('linux') else None)
    try:
        sock.setsockopt(socket.IPPROTO_IP, pktinfo, 1)
    except (OSError, TypeError):
        pktinfo = None
    prn = ndprint.Printer(a, a.image)
    print('serving %s on UDP port %d%s' % (a.image, a.port,
          ' (read-only)' if a.read_only else ''))
    print('printing to', prn.describe())
    sys.stdout.flush()
    last = {}
    while True:
        if pktinfo:
            pkt, anc, _, addr = sock.recvmsg(2048, 256)
            local = None
            for lev, typ, data in anc:
                if lev == socket.IPPROTO_IP and typ == pktinfo and len(data) >= 12:
                    local = data[8:12]          # the address it was sent to
        else:
            pkt, addr = sock.recvfrom(2048)
            local = None

        def answer(data):
            if local:
                sock.sendmsg([data], [(socket.IPPROTO_IP, pktinfo,
                               struct.pack('=i4s4s', 0, local, bytes(4)))], 0, addr)
            else:
                sock.sendto(data, addr)
        if a.allow and addr[0] != a.allow:
            continue
        if len(pkt) >= 6 and pkt[0:2] == b'NP' and pkt[2] == 3:
            # print data: "N" "P" 3 seq 0 0 text -> "N" "P" $83 seq 0 0 0
            prn.data(addr[0], pkt[3], pkt[6:])
            answer(b'NP' + bytes([0x83, pkt[3], 0, 0, 0]))
            continue
        if len(pkt) < 6 or pkt[0:2] != b'ND' or pkt[2] not in (1, 2):
            continue
        op, seq, blk = pkt[2], pkt[3], pkt[4] << 8 | pkt[5]
        head = b'ND' + bytes([op | 0x80, seq, blk >> 8, blk & 255])
        if blk >= NBLK:
            answer(head + b'\x01')
            continue
        if op == 1:
            with guard():
                img.seek(blk * BLK)
                data = img.read(BLK)
            answer(head + b'\x00' + data)
            what = 'read '
        else:
            if a.read_only or len(pkt) < 6 + BLK:
                answer(head + b'\x01')
                continue
            # a repeat of the last write (its answer was lost): answer again
            if last.get(addr[0]) != (seq, blk):
                with guard():
                    img.seek(blk * BLK)
                    img.write(pkt[6:6 + BLK])
                last[addr[0]] = (seq, blk)
            answer(head + b'\x00')
            what = 'write'
        if not a.quiet:
            t, r = divmod(blk, 80)
            s, k = divmod(r, 5)
            print('%s %s  block %4d  track %2d sector %2d part %d' %
                  (time.strftime('%H:%M:%S'), what, blk, t, s + 1, k))
            sys.stdout.flush()


if __name__ == '__main__':
    main()

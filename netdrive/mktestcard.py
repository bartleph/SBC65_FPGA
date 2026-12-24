#!/usr/bin/env python3
"""mktestcard.py IN.img OUT.img [--only] LINE... - a copy of an SD card image
whose MENU file (drive A) has these lines added at its start (for the tests);
with --only, the MENU file is just these lines."""
import sys
sys.path.insert(0, __file__.rsplit('/', 2)[0] + '/sim/web/card')
from mkcard import Card, Disk, document, BLK

src, dst, lines = sys.argv[1], sys.argv[2], sys.argv[3:]
only = lines[:1] == ['--only']
if only:
    lines = lines[1:]
raw = open(src, 'rb').read()
c = Card()
for n in range(len(raw) // BLK):
    b = raw[n * BLK:(n + 1) * BLK]
    if any(b):
        c.b[n] = b
d = Disk(c, 0)
old = None
for e in d.dirents():
    if e[:14].rstrip() == b'MENU':
        t = (e[14] >> 4) * 10 + (e[14] & 15)
        data = c.get(0, t, 1)
        end = data[2] | data[3] << 8
        old = data[5:5 + end - 0x3A7E].decode('latin-1').replace('\r', '\n')
assert old is not None, 'no MENU on drive A'
d.delete('MENU')
d.add('MENU', document('\n'.join(lines) + '\n' + ('' if only else old)))
nslots = raw[16] | raw[17] << 8          # (the card's label, as hfe2sd)
img = c.image(nslots)
open(dst, 'wb').write(img + raw[len(img):])
print('MENU now starts:', lines)

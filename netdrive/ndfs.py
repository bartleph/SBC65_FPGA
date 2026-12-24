"""ndfs.py - the files on an OS-65D disk kept in the SD card's layout: a
network drive image (netdrive.img) or one drive of an SD card image made by
hfe2sd. Used by ndfiles.py (the command line) and netdrive.py --web.

The disk: 40 tracks; block = track*80 + (sector-1)*5 + part (512 bytes).
Part 0 of a sector is its info block ($A5, track BCD, sector, pages), parts
1-4 its data, two pages each. The directory is track 12, sectors 1 and 2:
32 entries of name[14], first track, last track (BCD); "#" = a free entry.

Files are converted by kind:
  BASIC program  (starts $327F)  <->  a text listing   NAME.BAS.txt
  WP65 document  (starts $3A7D)  <->  plain text       NAME.txt
  Forth screens  (*.FTH)         <->  64-column text   NAME.FTH.txt
  anything else                  <->  an exact copy    NAME.65d
"""
import os
import re

BLK = 512
CARD_FIRST, CARD_SLOT = 2048, 3200          # SD card: drive images from block 2048
NTRACKS = 40
DIRTRACK = 12

# BASIC's keywords: token $80 + index (from BASIC's own table). $BA (ATN)
# isn't in this BASIC's table; $91 (EDIT) is how "!" is kept.
TOKENS = ['END', 'FOR', 'NEXT', 'DATA', 'INPUT', 'DIM', 'READ', 'LET', 'GOTO',
          'RUN', 'IF', 'RESTORE', 'GOSUB', 'RETURN', 'REM', 'STOP', 'ON', 'EDIT',
          'TRAP', 'EXIT', 'DISK', 'DEF', 'POKE', 'PRINT', 'CONT', 'LIST', 'CLEAR',
          'NEW', 'TAB(', 'TO', 'FN', 'SPC(', 'THEN', 'NOT', 'STEP', '+', '-', '*',
          '/', '^', 'AND', 'OR', '>', '=', '<', 'SGN', 'INT', 'ABS', 'USR', 'FRE',
          'POS', 'SQR', 'RND', 'LOG', 'EXP', 'COS', 'SIN', 'TAN', None, 'PEEK',
          'LEN', 'STR$', 'VAL', 'ASC', 'CHR$', 'LEFT$', 'RIGHT$', 'MID$']
T_DATA, T_REM, T_BANG, T_PRINT, T_THEN = 0x83, 0x8E, 0x91, 0x97, 0xA0

BAS_BASE, BAS_START = 0x3279, 0x327F        # BASIC's workspace
DOC_BASE, DOC_START = 0x3A79, 0x3A7D        # WP65's
TRACK_BYTES = 2048                           # one sector of 8 pages a track,
                                             # as BASIC.SYS and MENU are kept
RAW_MAGIC = b'OS65D-FILE\x1a\x00'


def bcd(n):
    return (n // 10) << 4 | (n % 10)


def unbcd(b):
    return (b >> 4) * 10 + (b & 15)


class DiskError(Exception):
    pass


class Disk:
    """f: the image, opened 'r+b' (or 'rb'). drive: None for a network drive
    image, or 'A'-'P'... for an SD card image: which disk image of the card
    (A = the first, B = the second, as the SBC mounts them after start-up)."""

    def __init__(self, f, drive=None):
        self.f = f
        self.base = 0
        if drive is not None:
            f.seek(0)
            label = f.read(BLK)
            if not label.startswith(b'SBC65 SD CARD'):
                raise DiskError('not an SD card image (no SBC65 label)')
            slot = ord(drive.upper()) - ord('A')
            nslots = label[16] | label[17] << 8
            if not 0 <= slot < nslots:
                raise DiskError('the card has %d disk images' % nslots)
            self.base = CARD_FIRST + slot * CARD_SLOT

    # ---- blocks and sectors
    def _rd(self, n):
        self.f.seek((self.base + n) * BLK)
        b = self.f.read(BLK)
        return b + bytes(BLK - len(b))

    def _wr(self, n, data):
        data = bytes(data) + bytes(BLK - len(data))
        self.f.seek((self.base + n) * BLK)
        self.f.write(data[:BLK])

    @staticmethod
    def _blk(t, s, k):
        return t * 80 + (s - 1) * 5 + k

    def sector(self, t, s):
        """the data of sector s of track t, or None if there is none"""
        i = self._rd(self._blk(t, s, 0))
        if i[0] != 0xA5 or unbcd(i[1]) != t or i[2] != s or not 1 <= i[3] <= 15:
            return None
        n = i[3]
        d = b''.join(self._rd(self._blk(t, s, 1 + k)) for k in range((n + 1) // 2))
        return d[:n * 256]

    def put_sector(self, t, s, data):
        pages = len(data) // 256
        assert len(data) % 256 == 0 and 1 <= pages <= 8
        for k in range((pages + 1) // 2):
            self._wr(self._blk(t, s, 1 + k), data[k * 512:(k + 1) * 512])
        self._wr(self._blk(t, s, 0), bytes([0xA5, bcd(t), s, pages]))

    def track(self, t):
        """the whole track: its sectors in order, from sector 1"""
        out = []
        for s in range(1, 16):
            d = self.sector(t, s)
            if d is None:
                break
            out.append(d)
        return out

    # ---- the directory
    def _dir(self):
        a, b = self.sector(DIRTRACK, 1), self.sector(DIRTRACK, 2)
        if a is None or b is None or len(a) < 256 or len(b) < 256:
            raise DiskError('no directory (track 12): not an OS-65D disk?')
        d = a[:256] + b[:256]
        return [bytearray(d[i * 16:i * 16 + 16]) for i in range(32)]

    def _setdir(self, ents):
        d = b''.join(bytes(e) for e in ents)
        self.put_sector(DIRTRACK, 1, d[:256])
        self.put_sector(DIRTRACK, 2, d[256:])

    def files(self):
        """[(name, first track, last track)]"""
        out = []
        for e in self._dir():
            if e[0] != ord('#'):
                name = e[:14].decode('latin-1').rstrip(' \0')
                out.append((name, unbcd(e[14]), unbcd(e[15])))
        return out

    def find(self, name):
        name = name.upper()
        for n, a, b in self.files():
            if n.upper() == name:
                return n, a, b
        raise DiskError('no file %s' % name)

    def free_tracks(self):
        used = {0, DIRTRACK}
        for n, a, b in self.files():
            used.update(range(a, b + 1))
        return [t for t in range(1, NTRACKS) if t not in used]

    def read(self, name):
        """the file's tracks: [[sector data, ...] for each track]"""
        n, a, b = self.find(name)
        return [self.track(t) for t in range(a, b + 1)]

    def delete(self, name):
        n, a, b = self.find(name)
        ents = self._dir()
        for e in ents:
            if e[0] != ord('#') and e[:14].decode('latin-1').rstrip(' \0') == n:
                e[:] = b'#' * 14 + b'\0\0'
        self._setdir(ents)

    def write(self, name, tracks, replace=False):
        """tracks: [[sector data, ...] for each track] (sector 1 first; data
        whole pages, 8 pages at most a sector). Returns the first track."""
        name = check_name(name)
        ents = self._dir()
        existing = [n for n, a, b in self.files() if n.upper() == name]
        if existing and not replace:
            raise DiskError('%s is already on the disk' % name)
        if not any(e[0] == ord('#') for e in ents) and not existing:
            raise DiskError('the directory is full (32 files)')
        if existing:
            self.delete(existing[0])
            ents = self._dir()
        free = set(self.free_tracks())
        n = len(tracks)
        t0 = next((t for t in range(1, NTRACKS - n + 1)
                   if all(t + i in free for i in range(n))), None)
        if t0 is None:
            raise DiskError('not enough free tracks together (%d needed)' % n)
        for i, secs in enumerate(tracks):
            t = t0 + i
            for s, d in enumerate(secs, 1):
                self.put_sector(t, s, d)
            for s in range(len(secs) + 1, 16):
                if self._rd(self._blk(t, s, 0))[0] == 0xA5:
                    self._wr(self._blk(t, s, 0), bytes(4))
        k = next(i for i, e in enumerate(ents) if e[0] == ord('#'))
        ents[k][:] = name.encode('latin-1').ljust(14)[:14] + bytes([bcd(t0), bcd(t0 + n - 1)])
        self._setdir(ents)
        self.f.flush()
        return t0

    def rename(self, old, new):
        n, a, b = self.find(old)
        new = check_name(new)
        if new != n.upper() and any(x.upper() == new for x, _, _ in self.files()):
            raise DiskError('%s is already on the disk' % new)
        ents = self._dir()
        for e in ents:
            if e[0] != ord('#') and e[:14].decode('latin-1').rstrip(' \0') == n:
                e[:14] = new.encode('latin-1').ljust(14)[:14]
        self._setdir(ents)
        self.f.flush()


def check_name(name):
    name = name.strip().upper()
    if not re.fullmatch(r'[A-Z0-9][A-Z0-9.\-_$]{0,13}', name):
        raise DiskError('a file name is 1-14 letters, digits and . - _ $, '
                        'starting with a letter or digit: %r' % name)
    return name


# ---------------------------------------------------------------- kinds
def kind(name, tracks):
    """'basic', 'doc', 'forth' or 'raw'"""
    first = tracks[0][0] if tracks and tracks[0] else b''
    if first[:2] == bytes([BAS_START & 255, BAS_START >> 8]) and len(first) > 6 and first[5] == 0:
        return 'basic'
    if first[:2] == bytes([DOC_START & 255, DOC_START >> 8]):
        return 'doc'
    if name.upper().endswith('.FTH'):
        return 'forth'
    return 'raw'


def _image(tracks):
    return b''.join(b''.join(t) for t in tracks)


def _tracks_of(data):
    """a workspace image as tracks of one 2048-byte sector"""
    data = data + bytes(-len(data) % TRACK_BYTES)
    return [[data[i:i + TRACK_BYTES]] for i in range(0, len(data), TRACK_BYTES)]


# ---- BASIC
def basic_list(img):
    """a BASIC program file -> its listing (lines separated by '\\n')"""
    end = img[2] | img[3] << 8
    lines, p, guard = [], BAS_START, 0
    while True:
        o = p - BAS_BASE
        if o + 4 > len(img):
            break
        link = img[o] | img[o + 1] << 8
        if link == 0 or link <= p or link - BAS_BASE > len(img) or guard > 10000:
            break
        ln = img[o + 2] | img[o + 3] << 8
        body = img[o + 4:link - BAS_BASE - 1]
        out, q = [], False
        for c in body:
            if c == 0x22:
                q = not q
            if c >= 0x80 and not q:
                t = TOKENS[c - 0x80] if c - 0x80 < len(TOKENS) else None
                if c == T_BANG:
                    t = '!'
                elif c == 0xBA:
                    t = 'ATN'
                out.append(t or '{%02X}' % c)
            else:
                out.append(chr(c))
        lines.append('%d %s' % (ln, ''.join(out)))
        p, guard = link, guard + 1
    return '\n'.join(lines) + '\n'


def _stmt_start(out):
    """at the start of a statement? (only spaces since the line's start, a ":"
    or THEN)"""
    i = len(out) - 1
    while i >= 0 and out[i] == 0x20:
        i -= 1
    return i < 0 or out[i] in (ord(':'), T_THEN)


def _crunch(text):
    """one line's text (after the line number) -> its tokenised bytes, as
    BASIC's tokeniser does it (keywords anywhere, in the table's order;
    not inside quotes, after REM, or after DATA up to a ":")"""
    out = bytearray()
    i, n = 0, len(text)
    data = False
    while i < n:
        c = text[i]
        if c == '"':                        # a string, as it is
            j = text.find('"', i + 1)
            j = n if j < 0 else j + 1
            out += text[i:j].encode('latin-1')
            i = j
            continue
        if data:
            if c == ':':
                data = False
            out.append(ord(c))
            i += 1
            continue
        if c == '?':
            out.append(T_PRINT)
            i += 1
            continue
        if c == '!' and _stmt_start(out):   # graphics: the word after it as typed
            out.append(T_BANG)
            i += 1
            while i < n and text[i].isalpha():
                out.append(ord(text[i].upper()))
                i += 1
            continue
        u = text[i:].upper()
        for k, t in enumerate(TOKENS):
            if t and u.startswith(t):
                out.append(0x80 + k)
                i += len(t)
                if 0x80 + k == T_REM:       # the rest as it is
                    out += text[i:].encode('latin-1')
                    i = n
                elif 0x80 + k == T_DATA:
                    data = True
                break
        else:
            out.append(ord(c.upper()) if c.isalpha() else ord(c))
            i += 1
    return bytes(out)


def basic_file(text):
    """a listing -> a BASIC program file (as PU saves it)"""
    lines = {}
    for raw in text.replace('\r\n', '\n').replace('\r', '\n').split('\n'):
        s = raw.rstrip()
        if not s.strip():
            continue
        m = re.match(r'\s*(\d+)\s?(.*)$', s)
        if not m:
            raise DiskError('a line without a line number: %r' % raw)
        ln = int(m.group(1))
        if ln > 63999:
            raise DiskError('line number over 63999: %d' % ln)
        lines[ln] = _crunch(m.group(2))
    prog, p = bytearray(), BAS_START
    for ln in sorted(lines):
        body = lines[ln]
        if len(body) > 250:
            raise DiskError('line %d is too long' % ln)
        link = p + 4 + len(body) + 1
        prog += bytes([link & 255, link >> 8, ln & 255, ln >> 8]) + body + b'\0'
        p = link
    prog += b'\0\0'
    end = p + 2                             # (as PU saves it)
    size = end - BAS_BASE
    ntr = (size + TRACK_BYTES - 1) // TRACK_BYTES
    head = bytes([BAS_START & 255, BAS_START >> 8, end & 255, end >> 8, ntr, 0])
    return head + bytes(prog)


# ---- WP65 documents
def doc_text(img):
    end = img[2] | img[3] << 8
    t = img[5:5 + max(0, end - (DOC_START + 1))]
    return t.decode('latin-1').replace('\r', '\n')


def doc_file(text):
    t = text.replace('\r\n', '\n').replace('\n', '\r').encode('latin-1', 'replace')
    end = DOC_START + 1 + len(t)
    n = (5 + len(t) + TRACK_BYTES - 1) // TRACK_BYTES
    return bytes([DOC_START & 255, DOC_START >> 8, end & 255, end >> 8, n]) + t


# ---- Forth screens: 1K each, 16 lines of 64
def forth_text(img):
    out = []
    for s in range(0, len(img) - len(img) % 1024, 1024):
        for l in range(16):
            out.append(img[s + l * 64:s + l * 64 + 64].decode('latin-1').rstrip(' \0'))
    while out and not out[-1]:
        out.pop()
    while len(out) % 16:
        out.append('')
    return '\n'.join(out) + '\n'


def forth_file(text):
    lines = text.replace('\r\n', '\n').replace('\r', '\n').split('\n')
    if lines and lines[-1] == '':
        lines.pop()
    while len(lines) % 16:
        lines.append('')
    b = b''.join(l[:64].ljust(64).encode('latin-1', 'replace') for l in lines)
    return b if b else b' ' * 1024


# ---- raw: every track's sectors, exactly
def raw_pack(name, tracks):
    out = bytearray(RAW_MAGIC + name.encode('latin-1').ljust(14)[:14] + bytes([len(tracks)]))
    for secs in tracks:
        out.append(len(secs))
        for d in secs:
            out.append(len(d) // 256)
            out += d
    return bytes(out)


def raw_unpack(data):
    if not data.startswith(RAW_MAGIC):
        raise DiskError('not a .65d file')
    p = len(RAW_MAGIC)
    name = data[p:p + 14].decode('latin-1').rstrip()
    p += 14
    nt = data[p]; p += 1
    tracks = []
    for _ in range(nt):
        ns = data[p]; p += 1
        secs = []
        for _ in range(ns):
            pg = data[p]; p += 1
            secs.append(data[p:p + pg * 256]); p += pg * 256
        tracks.append(secs)
    return name, tracks


# ---------------------------------------------------------------- export, import
def export(disk, name):
    """-> (suggested file name, bytes, kind)"""
    n, a, b = disk.find(name)
    tracks = disk.read(n)
    k = kind(n, tracks)
    img = _image(tracks)
    if k == 'basic':
        return n + '.txt' if n.upper().endswith('.BAS') else n + '.BAS.txt', \
            basic_list(img).replace('\n', '\r\n').encode('latin-1'), k
    if k == 'doc':
        return n + '.txt', doc_text(img).replace('\n', '\r\n').encode('latin-1'), k
    if k == 'forth':
        return n + '.txt', forth_text(img).replace('\n', '\r\n').encode('latin-1'), k
    return n + '.65d', raw_pack(n, tracks), k


def guess_import(filename):
    """a PC file name -> (the name on the disk, kind)"""
    base = os.path.basename(filename)
    low = base.lower()
    if low.endswith('.65d'):
        return base[:-4], 'raw'
    if low.endswith('.txt'):
        stem = base[:-4]
    else:
        stem = base
    up = stem.upper()
    if up.endswith('.BAS') or low.endswith('.bas'):
        return stem, 'basic'
    if up.endswith('.FTH'):
        return stem, 'forth'
    if low.endswith('.txt'):
        return stem, 'doc'
    return stem, 'raw-bytes'


def make_tracks(kindname, data):
    """the file's contents (bytes) of this kind -> tracks to write"""
    if kindname == 'basic':
        return _tracks_of(basic_file(data.decode('latin-1')))
    if kindname == 'doc':
        return _tracks_of(doc_file(data.decode('latin-1')))
    if kindname == 'forth':
        return _tracks_of(forth_file(data.decode('latin-1')))
    if kindname == 'raw':
        return raw_unpack(data)[1]
    if kindname == 'raw-bytes':                 # any other file: its bytes, as tracks
        if not data:
            raise DiskError('an empty file')
        return _tracks_of(data)
    raise DiskError('unknown kind ' + kindname)


def import_file(disk, filename, data, name=None, kindname=None, replace=False):
    """put a PC file on the disk; returns (the name on the disk, kind, first track)"""
    gname, gkind = guess_import(filename)
    name = check_name(name or gname)
    kindname = kindname or gkind
    tracks = make_tracks(kindname, data)
    t0 = disk.write(name, tracks, replace=replace)
    return name, kindname, t0

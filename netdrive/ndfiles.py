#!/usr/bin/env python3
"""ndfiles.py - the files on an SBC65 disk, from a PC or the Pi.

  python3 ndfiles.py IMAGE ls
  python3 ndfiles.py IMAGE get NAME [PCFILE]       copy a file off the disk
  python3 ndfiles.py IMAGE get --all [FOLDER]      every file
  python3 ndfiles.py IMAGE put PCFILE [NAME]       copy a file onto the disk
  python3 ndfiles.py IMAGE cat NAME                show it (as text)
  python3 ndfiles.py IMAGE rm NAME
  python3 ndfiles.py IMAGE mv NAME NEWNAME

IMAGE is a network drive image (netdrive.img), or an SD card image made by
hfe2sd with --drive B (which disk image of the card: A = the first).

Files are converted as they go:
  BASIC programs   a listing        HELLO.BAS  <->  HELLO.BAS.txt (or .bas)
  WP65 documents   plain text       MENU       <->  MENU.txt
  Forth screens    64-column text   STEP.FTH   <->  STEP.FTH.txt
  anything else    an exact copy    NET65      <->  NET65.65d
put chooses by the PC file's name: NAME.BAS.txt or NAME.bas is a BASIC
listing, NAME.FTH.txt Forth, other .txt a WP65 document, .65d a copy made by
get; any other file goes on as its bytes. --as basic|doc|forth|raw-bytes
chooses yourself; --replace writes over a file of the same name.

It is safe to use on the image netdrive.py is serving: each change is made
while the server waits (a lock on the file). Don't save from the SBC to the
same disk at the same moment.
"""
import argparse
import contextlib
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ndfs  # noqa: E402

try:
    import fcntl
except ImportError:                              # Windows: no server shares the file
    fcntl = None


@contextlib.contextmanager
def locked(f):
    if fcntl:
        fcntl.flock(f, fcntl.LOCK_EX)
    try:
        yield
    finally:
        if fcntl:
            f.flush()
            fcntl.flock(f, fcntl.LOCK_UN)


def describe(k):
    return {'basic': 'BASIC program', 'doc': 'WP65 document',
            'forth': 'Forth screens', 'raw': 'other'}[k]


def main():
    ap = argparse.ArgumentParser(description='The files on an SBC65 disk image.',
                                 formatter_class=argparse.RawDescriptionHelpFormatter,
                                 epilog=__doc__.split('\n', 2)[2])
    ap.add_argument('image')
    ap.add_argument('command', choices=['ls', 'get', 'put', 'cat', 'rm', 'mv'])
    ap.add_argument('args', nargs='*')
    ap.add_argument('--drive', help='an SD card image: which disk (A, B, ...)')
    ap.add_argument('--all', action='store_true', help='get: every file')
    ap.add_argument('--as', dest='kind', choices=['basic', 'doc', 'forth', 'raw-bytes'],
                    help='put: what the file is')
    ap.add_argument('--replace', action='store_true', help='put: write over a file of the same name')
    a = ap.parse_args()

    writing = a.command in ('put', 'rm', 'mv')
    try:
        f = open(a.image, 'r+b' if writing else 'rb')
    except OSError as e:
        sys.exit(str(e))
    try:
        with locked(f):
            d = ndfs.Disk(f, a.drive)
            run(a, d)
    except ndfs.DiskError as e:
        sys.exit('ndfiles: ' + str(e))
    finally:
        f.close()


def run(a, d):
    c, args = a.command, a.args
    if c == 'ls':
        files = d.files()
        for n, t0, t1 in sorted(files):
            k = ndfs.kind(n, [d.track(t0)])
            tr = 'track %02d' % t0 if t0 == t1 else 'tracks %02d-%02d' % (t0, t1)
            print('%-14s  %-14s  %s' % (n, tr, describe(k)))
        free = d.free_tracks()
        print('%d file%s, %d free track%s' % (len(files), '' if len(files) == 1 else 's',
                                             len(free), '' if len(free) == 1 else 's'))
    elif c == 'get':
        if a.all:
            folder = args[0] if args else '.'
            os.makedirs(folder, exist_ok=True)
            for n, _, _ in d.files():
                fn, data, k = ndfs.export(d, n)
                open(os.path.join(folder, fn), 'wb').write(data)
                print(fn)
            return
        if not args:
            raise ndfs.DiskError('get: which file?')
        fn, data, k = ndfs.export(d, args[0])
        out = args[1] if len(args) > 1 else fn
        if os.path.isdir(out):
            out = os.path.join(out, fn)
        open(out, 'wb').write(data)
        print('%s -> %s (%s)' % (args[0].upper(), out, describe(k) if k != 'raw' else 'exact copy'))
    elif c == 'cat':
        if not args:
            raise ndfs.DiskError('cat: which file?')
        fn, data, k = ndfs.export(d, args[0])
        if k == 'raw':
            raise ndfs.DiskError('%s is not text (use get)' % args[0].upper())
        sys.stdout.write(data.decode('latin-1').replace('\r\n', '\n'))
    elif c == 'put':
        if not args:
            raise ndfs.DiskError('put: which PC file?')
        data = open(args[0], 'rb').read()
        name, k, t0 = ndfs.import_file(d, args[0], data, args[1] if len(args) > 1 else None,
                                       a.kind, a.replace)
        n, t0, t1 = d.find(name)
        print('%s -> %s, %s %s' % (args[0], name, 'track %02d' % t0 if t0 == t1 else
                                   'tracks %02d-%02d' % (t0, t1),
                                   '(%s)' % (describe(k) if k in ('basic', 'doc', 'forth') else
                                             'copy' if k == 'raw' else 'its bytes')))
    elif c == 'rm':
        if not args:
            raise ndfs.DiskError('rm: which file?')
        n, _, _ = d.find(args[0])
        d.delete(n)
        print('deleted', n)
    elif c == 'mv':
        if len(args) != 2:
            raise ndfs.DiskError('mv NAME NEWNAME')
        d.rename(args[0], args[1])
        print('%s -> %s' % (args[0].upper(), args[1].upper()))


if __name__ == '__main__':
    main()

"""ndprint.py - the SBC's printer (output device #4), for netdrive.py.

The SBC sends what it prints a line at a time ("N" "P" 3 seq 0 0 text, see
rom/XROM.S XPRCH). The text is collected into a job; when nothing more has
come for a few seconds (--print-idle, 5), the job is finished and goes to:

  --printer HOST[:PORT]   a network printer's raw port (9100), as text with
                          PCL settings: A4 (or --paper letter), Courier 10
                          characters an inch, 6 lines an inch, 66 lines a
                          page as WP65 prints them; the last page is ejected
  --print-cmd "lp -d X"   a command that takes the text (CUPS, for example)
  --print-dir DIR         a text file for each job, in DIR

With none of these, jobs are kept in a folder "prints" beside the image.
The terminal's colour codes (ESC [ ... ) are taken out, and so are DOS prompts
with an IO command ("A*IO ,01", the printer being switched off); line ends
become CR LF. A job with nothing left isn't printed.
"""
import os
import re
import socket
import subprocess
import threading
import time

ANSI = re.compile(rb'\x1b\[[0-9;?]*[ -/]*[@-~]')


def clean(data):
    """the SBC's output -> plain text with CR LF line ends (FF kept)"""
    data = ANSI.sub(b'', data)
    data = data.replace(b'\0', b'')
    data = re.sub(rb'\r+\n', b'\n', data)  # (CR CR LF is one line end, as on a terminal)
    data = data.replace(b'\n\r', b'\n').replace(b'\r', b'\n')
    # the DOS prompt with an IO command (switching the printer on or off,
    # "A*IO ,01") is only echoed because the printer was on: not wanted
    data = re.sub(rb'(?m)^[A-P]\*\s*IO\b[^\n]*\n?', b'', data)
    return data.replace(b'\n', b'\r\n')


def pcl(text, paper='a4'):
    size = {'a4': b'26', 'letter': b'2'}[paper]
    setup = (b'\x1bE'                      # reset
             b'\x1b&l' + size + b'A'       # paper
             b'\x1b&l0O'                   # portrait
             b'\x1b&l6D'                   # 6 lines an inch
             b'\x1b&l2E'                   # top margin: 2 lines
             b'\x1b&l66F'                  # 66 lines a page
             b'\x1b(8U\x1b(s0p10h12v0s0b3T')   # Courier, 10 an inch
    return setup + text + b'\x1bE'         # (eject the last page)


class Printer:
    def __init__(self, a, image):
        self.printer = a.printer
        self.cmd = a.print_cmd
        self.dir = a.print_dir
        if not (self.printer or self.cmd or self.dir):
            self.dir = os.path.join(os.path.dirname(os.path.abspath(image)), 'prints')
        self.paper = a.paper
        self.idle = a.print_idle
        self.quiet = a.quiet
        self.buf = bytearray()
        self.last = 0.0
        self.seq = {}
        self.lock = threading.Lock()
        threading.Thread(target=self._watch, daemon=True).start()

    def describe(self):
        where = []
        if self.printer:
            where.append('printer %s' % self.printer)
        if self.cmd:
            where.append('"%s"' % self.cmd)
        if self.dir:
            where.append('files in %s' % self.dir)
        return ', '.join(where)

    def data(self, addr, seq, text):
        """a packet of print data; False if it repeats the last one (already had)"""
        with self.lock:
            if self.seq.get(addr) == seq:
                return False
            self.seq[addr] = seq
            self.buf += text
            self.last = time.time()
            return True

    def _watch(self):
        while True:
            time.sleep(0.5)
            with self.lock:
                if not self.buf or time.time() - self.last < self.idle:
                    continue
                job = bytes(self.buf)
                self.buf.clear()
            threading.Thread(target=self._print, args=(job,), daemon=True).start()

    def _print(self, job):
        text = clean(job)
        if not text.strip():
            return
        lines = text.count(b'\r\n')
        stamp = time.strftime('%H:%M:%S')
        if self.dir:
            try:
                os.makedirs(self.dir, exist_ok=True)
                fn = os.path.join(self.dir, time.strftime('print-%Y%m%d-%H%M%S.txt'))
                with open(fn, 'wb') as f:
                    f.write(text)
                print('%s print job: %d lines -> %s' % (stamp, lines, fn))
            except OSError as e:
                print('%s print job: could not save it: %s' % (stamp, e))
        if self.cmd:
            try:
                r = subprocess.run(self.cmd, shell=True, input=text.replace(b'\r\n', b'\n'),
                                   capture_output=True, timeout=60)
                print('%s print job: %d lines -> %s%s' % (
                    stamp, lines, self.cmd,
                    '' if r.returncode == 0 else ' FAILED: ' + r.stderr.decode(errors='replace').strip()))
            except (OSError, subprocess.SubprocessError) as e:
                print('%s print job: %s failed: %s' % (stamp, self.cmd, e))
        if self.printer:
            host, _, port = self.printer.partition(':')
            try:
                with socket.create_connection((host, int(port or 9100)), timeout=20) as s:
                    s.sendall(pcl(text, self.paper))
                print('%s print job: %d lines -> printer %s' % (stamp, lines, self.printer))
            except OSError as e:
                print('%s print job: printer %s: %s' % (stamp, self.printer, e))


def add_args(ap):
    ap.add_argument('--printer', metavar='HOST[:PORT]',
                    help="the printer's address (raw port 9100)")
    ap.add_argument('--print-cmd', metavar='COMMAND', help='or: print with this command')
    ap.add_argument('--print-dir', metavar='DIR', help='and/or: keep each job as a text file here')
    ap.add_argument('--paper', choices=['a4', 'letter'], default='a4')
    ap.add_argument('--print-idle', type=float, default=5.0, metavar='SECONDS',
                    help='a job ends after this long with nothing more to print')

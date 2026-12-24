"""ndweb.py - the network drive's files as a web page (netdrive.py --web).

  GET  /                     the page
  GET  /api/ls               the directory, as JSON
  GET  /get/NAME             a file, converted (see ndfs.py), to download
  GET  /view/NAME            a text file, as text
  POST /put?file=PCNAME&name=NAME&replace=1   the body: the PC file
  POST /rm?name=NAME
  POST /mv?name=NAME&new=NEWNAME

No password: it is for your own network. Don't publish it through a
Cloudflare tunnel or a router port; --web-bind 127.0.0.1 keeps it on the Pi.
"""
import json
import threading
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import ndfs

MAXUP = 200000                       # a disk holds 39 tracks of 2K: plenty


def start(img, guard, port, bind, read_only, title):
    class H(Handler):
        pass
    H.img, H.guard, H.read_only, H.title = img, staticmethod(guard), read_only, title
    srv = ThreadingHTTPServer((bind, port), H)
    srv.daemon_threads = True
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    return srv


class Handler(BaseHTTPRequestHandler):
    server_version = 'netdrive'

    def log_message(self, *args):    # (quiet)
        pass

    def _send(self, code, body, ctype='application/json', extra=None):
        if isinstance(body, str):
            body = body.encode('utf-8')
        self.send_response(code)
        self.send_header('Content-Type', ctype)
        self.send_header('Content-Length', str(len(body)))
        self.send_header('Cache-Control', 'no-store')
        for k, v in (extra or {}).items():
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(body)

    def _json(self, obj, code=200):
        self._send(code, json.dumps(obj))

    def _err(self, msg, code=400):
        self._json({'error': msg}, code)

    def _disk(self):
        return ndfs.Disk(self.img)

    def do_GET(self):
        u = urllib.parse.urlparse(self.path)
        path = urllib.parse.unquote(u.path)
        try:
            if path in ('/', '/index.html'):
                return self._send(200, PAGE.replace('{{TITLE}}', _esc(self.title))
                                  .replace('{{RO}}', 'true' if self.read_only else 'false'),
                                  'text/html; charset=utf-8')
            if path == '/api/ls':
                with self.guard():
                    d = self._disk()
                    files = []
                    for n, t0, t1 in sorted(d.files()):
                        files.append({'name': n, 'first': t0, 'last': t1,
                                      'kind': ndfs.kind(n, [d.track(t0)])})
                    free = d.free_tracks()
                return self._json({'files': files, 'free': free, 'readOnly': self.read_only})
            if path.startswith('/get/') or path.startswith('/view/'):
                name = path.split('/', 2)[2]
                with self.guard():
                    fn, data, k = ndfs.export(self._disk(), name)
                if path.startswith('/view/'):
                    if k == 'raw':
                        return self._err('not a text file')
                    return self._send(200, data, 'text/plain; charset=iso-8859-1')
                q = urllib.parse.quote(fn)
                return self._send(200, data, 'application/octet-stream',
                                  {'Content-Disposition':
                                   "attachment; filename=\"%s\"; filename*=UTF-8''%s" % (fn, q)})
            self._err('not found', 404)
        except ndfs.DiskError as e:
            self._err(str(e))

    def do_POST(self):
        u = urllib.parse.urlparse(self.path)
        q = {k: v[0] for k, v in urllib.parse.parse_qs(u.query).items()}
        n = int(self.headers.get('Content-Length') or 0)
        if n > MAXUP:
            return self._err('too big for a disk')
        body = self.rfile.read(n) if n else b''
        if self.read_only:
            return self._err('the server is read-only')
        try:
            with self.guard():
                d = self._disk()
                if u.path == '/put':
                    name, k, t0 = ndfs.import_file(d, q.get('file', 'FILE'), body,
                                                   q.get('name') or None, q.get('kind') or None,
                                                   q.get('replace') == '1')
                    return self._json({'ok': True, 'name': name, 'kind': k, 'first': t0})
                if u.path == '/rm':
                    nm, _, _ = d.find(q.get('name', ''))
                    d.delete(nm)
                    return self._json({'ok': True})
                if u.path == '/mv':
                    d.rename(q.get('name', ''), q.get('new', ''))
                    return self._json({'ok': True})
            self._err('not found', 404)
        except (ndfs.DiskError, UnicodeError, IndexError, ValueError) as e:
            self._err(str(e))


def _esc(s):
    return (str(s).replace('&', '&amp;').replace('<', '&lt;')
            .replace('>', '&gt;').replace('"', '&quot;'))


PAGE = r'''<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>SBC65 network drive</title>
<style>
:root { --bg:#0f1512; --panel:#16201b; --line:#26352d; --fg:#d7e6dc; --dim:#8aa294;
        --acc:#5fd38d; --warn:#ff8a65; --mono: ui-monospace, "Cascadia Mono", Consolas, monospace; }
* { box-sizing: border-box; }
body { margin:0; background:var(--bg); color:var(--fg); font: 15px/1.45 system-ui, "Segoe UI", sans-serif; }
main { max-width: 900px; margin: 0 auto; padding: 28px 20px 60px; }
h1 { font: 600 22px var(--mono); margin: 0; letter-spacing: .02em; }
h1 span { color: var(--acc); }
.sub { color: var(--dim); margin: 4px 0 22px; font-size: 14px; }
.map { display:grid; grid-template-columns: repeat(40, 1fr); gap:2px; margin: 0 0 6px; }
.map div { height: 18px; border-radius: 2px; background: var(--line); }
.map .sys { background: #3c4a43; }
.map .used { background: var(--acc); opacity:.8; cursor: pointer; }
.map .hi { opacity: 1; outline: 2px solid #fff; }
.legend { display:flex; justify-content: space-between; color: var(--dim); font: 12px var(--mono); margin-bottom: 22px; }
table { width:100%; border-collapse: collapse; background: var(--panel); border:1px solid var(--line); border-radius: 8px; overflow:hidden; }
th, td { text-align:left; padding: 9px 12px; border-bottom: 1px solid var(--line); }
th { font-weight: 600; color: var(--dim); font-size: 12px; text-transform: uppercase; letter-spacing: .06em; }
tr:last-child td { border-bottom: 0; }
tbody tr:hover { background: #1b2822; }
td.n { font: 600 14px var(--mono); }
td.t { font: 13px var(--mono); color: var(--dim); white-space: nowrap; }
td.k { color: var(--dim); font-size: 13px; }
td.a { text-align: right; white-space: nowrap; }
button, .btn { font: inherit; font-size: 13px; color: var(--fg); background: transparent; border: 1px solid var(--line);
         border-radius: 6px; padding: 4px 10px; cursor: pointer; text-decoration: none; display: inline-block; }
button:hover, .btn:hover { border-color: var(--acc); color: var(--acc); }
button.del:hover { border-color: var(--warn); color: var(--warn); }
.empty { color: var(--dim); text-align:center; padding: 26px; }
.drop { margin-top: 22px; border: 2px dashed var(--line); border-radius: 10px; padding: 22px; text-align:center; color: var(--dim); }
.drop.over { border-color: var(--acc); color: var(--fg); background: #15241c; }
.drop label { color: var(--acc); cursor: pointer; text-decoration: underline; }
.opts { margin-top: 10px; font-size: 13px; }
.note { color: var(--dim); font-size: 13px; margin-top: 14px; }
#msg { min-height: 1.4em; margin-top: 12px; font-size: 14px; }
#msg.err { color: var(--warn); } #msg.ok { color: var(--acc); }
dialog { background: var(--panel); color: var(--fg); border: 1px solid var(--line); border-radius: 10px; padding: 0;
         width: min(860px, 94vw); max-height: 86vh; }
dialog::backdrop { background: rgba(0,0,0,.6); }
dialog header { display:flex; justify-content: space-between; align-items:center; padding: 10px 14px; border-bottom: 1px solid var(--line); font: 600 14px var(--mono); }
dialog pre { margin:0; padding: 14px; overflow:auto; max-height: calc(86vh - 50px); font: 13px/1.4 var(--mono); }
.ro .w { display: none; }
</style></head>
<body><main>
<h1>SBC65 <span>network drive</span></h1>
<div class="sub">{{TITLE}} &middot; <span id="sum">&hellip;</span></div>
<div class="map" id="map"></div>
<div class="legend"><span>track 0</span><span>12 = directory</span><span>39</span></div>
<table><thead><tr><th>Name</th><th>Tracks</th><th>Kind</th><th></th></tr></thead><tbody id="list"></tbody></table>
<div class="drop w" id="drop">Drop files here, or <label for="pick">choose files</label>
  <input type="file" id="pick" multiple hidden>
  <div class="opts"><label style="color:inherit;text-decoration:none;cursor:pointer"><input type="checkbox" id="rep"> write over a file of the same name</label></div>
</div>
<div id="msg"></div>
<p class="note">Downloads: BASIC programs come as listings, WP65 documents and Forth screens as text,
anything else as a <code>.65d</code> copy that this page (or ndfiles.py) can put back exactly.
Uploads go by name: <code>NAME.BAS.txt</code> or <code>.bas</code> is BASIC, <code>NAME.FTH.txt</code> Forth,
other <code>.txt</code> a WP65 document, <code>.65d</code> a copy; other files as their bytes.
Don't save from the SBC at the same moment as changing files here.</p>
</main>
<dialog id="dlg"><header><span id="dlgt"></span><button onclick="dlg.close()">Close</button></header><pre id="dlgp"></pre></dialog>
<script>
const RO = {{RO}};
if (RO) document.body.classList.add('ro');
const KIND = {basic:'BASIC program', doc:'WP65 document', forth:'Forth screens', raw:'other'};
const $ = id => document.getElementById(id);
const msg = (t, ok) => { const m = $('msg'); m.textContent = t; m.className = ok ? 'ok' : 'err'; };
const tr = f => f.first === f.last ? String(f.first).padStart(2,'0') : String(f.first).padStart(2,'0') + '-' + String(f.last).padStart(2,'0');
async function call(url, body) {
  const r = await fetch(url, {method: 'POST', body});
  const j = await r.json().catch(() => ({error: 'no answer'}));
  if (j.error) throw new Error(j.error);
  return j;
}
function el(tag, props, ...kids) { const e = Object.assign(document.createElement(tag), props || {}); e.append(...kids); return e; }
async function load() {
  let j;
  try { j = await (await fetch('/api/ls')).json(); } catch (e) { msg('the server did not answer'); return; }
  if (j.error) { msg(j.error); return; }
  const map = $('map'); map.textContent = '';
  const owner = {};
  j.files.forEach(f => { for (let t = f.first; t <= f.last; t++) owner[t] = f.name; });
  for (let t = 0; t < 40; t++) {
    const c = el('div');
    if (t === 0 || t === 12) c.className = 'sys';
    else if (owner[t]) { c.className = 'used'; c.title = 'track ' + t + ': ' + owner[t]; c.dataset.f = owner[t]; }
    else c.title = 'track ' + t + ': free';
    map.append(c);
  }
  $('sum').textContent = j.files.length + ' file' + (j.files.length === 1 ? '' : 's') + ', ' +
     j.free.length + ' free track' + (j.free.length === 1 ? '' : 's') + (j.readOnly ? ' (read-only)' : '');
  const list = $('list'); list.textContent = '';
  if (!j.files.length) list.append(el('tr', {}, el('td', {colSpan: 4, className: 'empty', textContent: 'No files yet.'})));
  for (const f of j.files) {
    const enc = encodeURIComponent(f.name);
    const acts = el('td', {className: 'a'});
    if (f.kind !== 'raw') acts.append(el('button', {textContent: 'View', onclick: () => view(f.name)}), ' ');
    acts.append(el('a', {className: 'btn', textContent: 'Download', href: '/get/' + enc}));
    if (!RO) {
      acts.append(' ', el('button', {textContent: 'Rename', onclick: async () => {
        const n = prompt('New name for ' + f.name, f.name);
        if (!n || n === f.name) return;
        try { await call('/mv?name=' + enc + '&new=' + encodeURIComponent(n)); msg(f.name + ' is now ' + n.toUpperCase(), true); } catch (e) { msg(e.message); }
        load(); }}));
      acts.append(' ', el('button', {className: 'del', textContent: 'Delete', onclick: async () => {
        if (!confirm('Delete ' + f.name + ' from the disk?')) return;
        try { await call('/rm?name=' + enc); msg(f.name + ' deleted', true); } catch (e) { msg(e.message); }
        load(); }}));
    }
    const row = el('tr', {},
      el('td', {className: 'n', textContent: f.name}),
      el('td', {className: 't', textContent: tr(f)}),
      el('td', {className: 'k', textContent: KIND[f.kind]}), acts);
    row.onmouseenter = () => map.querySelectorAll('[data-f]').forEach(c => c.classList.toggle('hi', c.dataset.f === f.name));
    row.onmouseleave = () => map.querySelectorAll('.hi').forEach(c => c.classList.remove('hi'));
    list.append(row);
  }
}
async function view(name) {
  const r = await fetch('/view/' + encodeURIComponent(name));
  if (!r.ok) { msg((await r.json()).error); return; }
  $('dlgt').textContent = name; $('dlgp').textContent = await r.text(); $('dlg').showModal();
}
async function upload(files) {
  for (const f of files) {
    try {
      const j = await call('/put?file=' + encodeURIComponent(f.name) + ($('rep').checked ? '&replace=1' : ''), f);
      msg(f.name + ' \u2192 ' + j.name + (KIND[j.kind] ? ' (' + KIND[j.kind] + ')' : '') + ', track ' + j.first, true);
    } catch (e) { msg(f.name + ': ' + e.message); }
  }
  load();
}
const drop = $('drop');
drop.ondragover = e => { e.preventDefault(); drop.classList.add('over'); };
drop.ondragleave = () => drop.classList.remove('over');
drop.ondrop = e => { e.preventDefault(); drop.classList.remove('over'); upload(e.dataTransfer.files); };
$('pick').onchange = e => { upload(e.target.files); e.target.value = ''; };
load();
setInterval(() => { if (!document.hidden && !$('dlg').open) load(); }, 5000);
</script>
</body></html>
'''

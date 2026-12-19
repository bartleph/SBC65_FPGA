// SBC65 FPGA web simulator: screen, keyboard, SD card panel, controls.
'use strict';
(async function () {
  const $ = id => document.getElementById(id);
  const unb64 = s => { const b = atob(s); const u = new Uint8Array(b.length); for (let i = 0; i < b.length; i++) u[i] = b.charCodeAt(i); return u; };
  async function gunzip(u8) {
    const ds = new DecompressionStream('gzip');
    const buf = await new Response(new Blob([u8]).stream().pipeThrough(ds)).arrayBuffer();
    return new Uint8Array(buf);
  }
  const rom = await gunzip(unb64(ROM_GZ));
  const font = await gunzip(unb64(FONT_GZ));
  const m = new SBCMachine(rom);
  m.eth.host();          // a pretend PC at 192.168.0.1 for NET65's ping
  window.sbc = m;

  // ------------------------------------------------------------ the card
  const NSLOTS = 8;
  async function demoBlocks() {
    const raw = await gunzip(unb64(CARD_GZ));
    const map = new Map();
    for (let p = 0; p + 516 <= raw.length; p += 516) {
      const n = raw[p] | (raw[p + 1] << 8) | (raw[p + 2] << 16) | (raw[p + 3] << 24);
      map.set(n >>> 0, raw.slice(p + 4, p + 516));
    }
    return map;
  }
  // IndexedDB: the card is kept in this browser between visits
  const DB = { db: null };
  try {
    DB.db = await new Promise((res, rej) => {
      const r = indexedDB.open('sbc65fpga', 1);
      r.onupgradeneeded = () => r.result.createObjectStore('card');
      r.onsuccess = () => res(r.result); r.onerror = () => rej(r.error);
    });
  } catch (e) { DB.db = null; }
  const dbGet = () => new Promise(res => {
    if (!DB.db) return res(null);
    const r = DB.db.transaction('card').objectStore('card').get('blocks');
    r.onsuccess = () => res(r.result || null); r.onerror = () => res(null);
  });
  let saveTimer = 0;
  function dbSave() {
    if (!DB.db) return;
    clearTimeout(saveTimer);
    saveTimer = setTimeout(() => {
      const arr = [...m.sd.blocks.entries()];
      DB.db.transaction('card', 'readwrite').objectStore('card').put(arr, 'blocks');
    }, 800);
  }
  const stored = await dbGet();
  m.sd.blocks = stored ? new Map(stored) : await demoBlocks();
  m.sd.onChange = () => { dbSave(); cardDirty = true; };

  // ------------------------------------------------------------ screen
  const cv = $('screen'), cx = cv.getContext('2d');
  const img = cx.createImageData(640, 480), px = new Uint32Array(img.data.buffer);
  const rgb = (r, g, b) => (255 << 24) | (b << 16) | (g << 8) | r;
  const c5 = v => Math.round(v * 255 / 31), c6 = v => Math.round(v * 255 / 63);
  const PAL = [[0, 0, 0], [21, 0, 0], [0, 42, 0], [21, 21, 0], [0, 0, 21], [21, 0, 21], [0, 42, 21], [21, 42, 21],
    [10, 21, 10], [31, 21, 10], [10, 63, 10], [31, 63, 10], [10, 21, 31], [31, 21, 31], [10, 63, 31], [31, 63, 31]]
    .map(([r, g, b]) => rgb(c5(r), c6(g), c5(b)));
  const DEFAULT = [rgb(255, 255, 255), rgb(c5(3), 255, c5(3)), rgb(255, c6(47), 0)];
  let colourSel = 0;
  try { colourSel = +localStorage.getItem('sbc65fpga.colour') || 0; } catch (e) {}
  let blink = 0, lastBlink = 0;
  function draw() {
    const t = m.term, osi = m.osiMode();
    const cols = osi ? 64 : 80, x0 = osi ? 64 : 0;
    const dflt = DEFAULT[colourSel];
    px.fill(PAL[0]);
    // the graphics (10CL025): under the text, double size at lines 40-439
    const gs = m.gfxState(), gon = !osi && (gs.mode & 1), toff = gs.mode & 2, gfx = m.gfx;
    const gpal = gs.pal.map(i => PAL[i]);
    for (let r = 0; r < 32; r++) {
      const base = ((r + t.top) & 31) << 7;
      for (let c = 0; c < cols; c++) {
        const code = t.chr[base + c], at = osi ? 0x87 : t.attr[base + c];
        const fg = at & 0x80 ? dflt : PAL[at & 15], bg = PAL[(at >> 4) & 7];
        let inv = !osi && (code & 0x80);
        if (!osi && r === t.row && c === t.col && blink) inv = !inv;
        const g = (osi ? code : code & 0x7F) * 8;
        for (let l = 0; l < 15; l++) {
          let bits = font[g + (l === 14 ? 7 : l >> 1)];
          if (inv) bits = ~bits;
          const y = r * 15 + l;
          let p = y * 640 + x0 + c * 8;
          if (gon && y >= 40 && y < 440) {
            for (let b = 0x80, k = 0; b; b >>= 1, k++) {
              const gx = (c * 8 + k) >> 1;                   // graphics x
              const gv = (gfx[((y - 40) >> 1) * 80 + (gx >> 2)] >> (6 - 2 * (gx & 3))) & 3;
              px[p++] = (bits & b) && !toff ? fg : (gv || toff ? gpal[gv] : bg);
            }
          } else if (toff) {
            p += 8;
          } else {
            for (let b = 0x80; b; b >>= 1) px[p++] = bits & b ? fg : bg;
          }
        }
      }
    }
    cx.putImageData(img, 0, 0);
    t.dirty = false;
  }

  // ------------------------------------------------------------ keyboard
  const kbd = $('kbd');
  let caps = true;
  const paste = [];
  function send(code) { m.key(code); }
  // OSI matrix positions (osi_kbd.vhd): [row, bit]
  const OSI = {
    KeyQ: [1, 7], KeyA: [1, 6], KeyZ: [1, 5], Space: [1, 4], Slash: [1, 3], Semicolon: [1, 2], KeyP: [1, 1],
    KeyX: [2, 7], KeyC: [2, 6], KeyV: [2, 5], KeyB: [2, 4], KeyN: [2, 3], KeyM: [2, 2], Comma: [2, 1],
    KeyS: [3, 7], KeyD: [3, 6], KeyF: [3, 5], KeyG: [3, 4], KeyH: [3, 3], KeyJ: [3, 2], KeyK: [3, 1],
    KeyW: [4, 7], KeyE: [4, 6], KeyR: [4, 5], KeyT: [4, 4], KeyY: [4, 3], KeyU: [4, 2], KeyI: [4, 1],
    Period: [5, 7], KeyL: [5, 6], KeyO: [5, 5], BracketLeft: [5, 4], Enter: [5, 3], NumpadEnter: [5, 3],
    Digit8: [6, 7], Digit9: [6, 6], Digit0: [6, 5], Minus: [6, 4], Equal: [6, 3], Backspace: [6, 2],
    Digit1: [7, 7], Digit2: [7, 6], Digit3: [7, 5], Digit4: [7, 4], Digit5: [7, 3], Digit6: [7, 2], Digit7: [7, 1],
    Escape: [0, 5], Tab: [0, 5], ControlLeft: [0, 6], ControlRight: [0, 6], ShiftLeft: [0, 2], ShiftRight: [0, 1],
    Backslash: [0, 7], Backquote: [0, 7],
  };
  function osiKey(code, down) {
    const k = OSI[code];
    if (!k) return;
    if (down) m.osiKeys[k[0]] |= 1 << k[1]; else m.osiKeys[k[0]] &= ~(1 << k[1]);
  }
  function keydown(e) {
    if (e.key === 'F10') { e.preventDefault(); reset(false); return; }
    if (e.key === 'F9') { e.preventDefault(); colourSel = (colourSel + 1) % 3; try { localStorage.setItem('sbc65fpga.colour', colourSel); } catch (x) {} draw(); return; }
    if (e.metaKey) return;
    if (e.ctrlKey && (e.key === 'v' || e.key === 'V')) return;    // paste goes through the paste event
    osiKey(e.code, true);
    let c = -1, seq = null;
    const k = e.key;
    if (k === 'Enter') c = 13;
    else if (k === 'Backspace') c = 8;
    else if (k === 'Delete') c = 0x7F;
    else if (k === 'Tab') c = 9;
    else if (k === 'Escape') c = 27;
    else if (k === 'ArrowUp') seq = '\x1b[A';
    else if (k === 'ArrowDown') seq = '\x1b[B';
    else if (k === 'ArrowRight') seq = '\x1b[C';
    else if (k === 'ArrowLeft') seq = '\x1b[D';
    else if (e.ctrlKey && k.length === 1 && /[a-z@\[\\\]^_]/i.test(k)) c = k.toUpperCase().charCodeAt(0) & 0x1F;
    else if (k.length === 1) {
      c = k === '£' ? 0x23 : k.charCodeAt(0);
      if (c > 0x7E) c = -1;
      else if (caps && c >= 0x61 && c <= 0x7A) c -= 0x20;
      else if (caps && c >= 0x41 && c <= 0x5A && e.shiftKey) c += 0x20;   // as a PS/2 keyboard with Caps Lock
    }
    if (c >= 0) { send(c); e.preventDefault(); }
    else if (seq) { for (const ch of seq) send(ch.charCodeAt(0)); e.preventDefault(); }
    kbd.value = '';
  }
  kbd.addEventListener('keydown', keydown);
  kbd.addEventListener('keyup', e => osiKey(e.code, false));
  kbd.addEventListener('blur', () => { m.osiKeys.fill(0); $('screenbox').classList.add('blur'); });
  kbd.addEventListener('focus', () => $('screenbox').classList.remove('blur'));
  kbd.addEventListener('input', () => {        // phones: text arrives as input
    for (const ch of kbd.value) { let c = ch.charCodeAt(0); if (caps && c >= 0x61 && c <= 0x7A) c -= 0x20; if (c < 0x7F) send(c === 10 ? 13 : c); }
    kbd.value = '';
  });
  kbd.addEventListener('paste', e => { e.preventDefault(); queuePaste(e.clipboardData.getData('text')); });
  $('screenbox').addEventListener('mousedown', e => { e.preventDefault(); kbd.focus(); });
  function queuePaste(text) {
    for (const ch of text.replace(/\r\n/g, '\r').replace(/\n/g, '\r')) {
      let c = ch.charCodeAt(0); if (c > 0x7E) continue;
      if (caps && c >= 0x61 && c <= 0x7A) c -= 0x20;
      paste.push(c);
    }
    showPaste();
  }
  function showPaste() { $('sPaste').textContent = paste.length ? 'typing… ' + paste.length + ' to go' : ''; }
  document.querySelectorAll('[data-k]').forEach(b => b.addEventListener('click', () => {
    const v = b.dataset.k;
    if (v === 'up') for (const ch of '\x1b[A') send(ch.charCodeAt(0));
    else if (v === 'down') for (const ch of '\x1b[B') send(ch.charCodeAt(0));
    else if (v === 'left') for (const ch of '\x1b[D') send(ch.charCodeAt(0));
    else if (v === 'right') for (const ch of '\x1b[C') send(ch.charCodeAt(0));
    else send(+v);
    kbd.focus();
  }));
  $('bCaps').addEventListener('click', () => { caps = !caps; m.capsLock = caps; $('bCaps').classList.toggle('on', caps); kbd.focus(); });
  $('fType').addEventListener('change', async e => {
    const f = e.target.files[0]; e.target.value = '';
    if (f) { queuePaste(await f.text()); kbd.focus(); }
  });

  // ------------------------------------------------------------ controls
  function reset(cold) {
    paste.length = 0; showPaste();
    m.reset(cold);
    kbd.focus();
  }
  $('bReset').addEventListener('click', () => reset(false));
  $('bPower').addEventListener('click', () => reset(true));
  $('bCopy').addEventListener('click', async () => {
    try { await navigator.clipboard.writeText(m.term.text()); toast('Screen copied'); } catch (e) { toast('Copy failed'); }
  });
  function toast(s) { const t = $('toast'); t.textContent = s; t.classList.add('show'); setTimeout(() => t.classList.remove('show'), 1800); }

  // ------------------------------------------------------------ SD card panel
  let cardDirty = true, led = 0;
  m.sd.onAccess = (n, what) => { led = what === 'write' ? 2 : Math.max(led, 1); };
  const blk = (s, t, sec, k) => 2048 + s * 3200 + t * 80 + (sec - 1) * 5 + k;
  function sector(s, t, sec) {
    const i = m.sd.blocks.get(blk(s, t, sec, 0));
    if (!i || i[0] !== 0xA5) return null;
    const out = new Uint8Array(i[3] * 256);
    for (let k = 0; k < 4 && k * 512 < out.length; k++) { const d = m.sd.blocks.get(blk(s, t, sec, k + 1)); if (d) out.set(d.subarray(0, Math.min(512, out.length - k * 512)), k * 512); }
    return out;
  }
  function directory(s) {
    const a = sector(s, 12, 1), b = sector(s, 12, 2);
    if (!a || !b) return null;
    const d = new Uint8Array(512); d.set(a.subarray(0, 256)); d.set(b.subarray(0, 256), 256);
    const files = [];
    for (let e = 0; e < 32; e++) {
      if (d[e * 16] === 0x23) continue;
      let name = ''; for (let i = 0; i < 14; i++) name += String.fromCharCode(d[e * 16 + i] & 0x7F);
      const h = x => x.toString(16).padStart(2, '0');
      files.push([name.trimEnd(), h(d[e * 16 + 14]) + '-' + h(d[e * 16 + 15])]);
    }
    return files.sort((x, y) => x[1] < y[1] ? -1 : 1);
  }
  function drawCard() {
    const host = $('drives'); host.innerHTML = '';
    // the mount table at $35F0 (drives A-P), signature $5A $A5 at $3571
    const mounted = m.ram[0x3571] === 0x5A && m.ram[0x3572] === 0xA5;
    for (let d = 0; d < 16; d++) {
      const slot = mounted ? m.ram[0x35F0 + d] : d;
      const ram = mounted && m.ram[0x3573] === d + 1;
      if (!ram && slot >= NSLOTS && !m.sd.blocks.has(blk(slot, 12, 1, 0))) continue;
      const files = ram ? null : directory(slot);
      if (!ram && !files && d >= NSLOTS) continue;
      const div = document.createElement('details');
      div.className = 'drive';
      const n = files ? files.length : 0;
      div.innerHTML = '<summary><span class="letter">' + String.fromCharCode(65 + d) + '</span><span class="name">' +
        (ram ? 'RAM disk' : 'slot ' + slot + ' · ' + (files ? n + ' file' + (n === 1 ? '' : 's') : 'not formatted')) + '</span></summary>';
      if (files && n) {
        const tb = document.createElement('table');
        for (const [name, tr] of files) { const row = tb.insertRow(); row.insertCell().textContent = name; row.insertCell().textContent = tr; }
        div.appendChild(tb);
      }
      if (openDrives.has(d)) div.open = true;
      div.addEventListener('toggle', () => { if (div.open) openDrives.add(d); else openDrives.delete(d); });
      host.appendChild(div);
    }
    cardDirty = false;
  }
  const openDrives = new Set([0]);
  $('bSaveCard').addEventListener('click', () => {
    let n = NSLOTS;
    for (const k of m.sd.blocks.keys()) if (k >= 2048) n = Math.max(n, Math.floor((k - 2048) / 3200) + 1);
    const size = (2048 + n * 3200) * 512;
    const out = new Uint8Array(size);
    const lab = new TextEncoder().encode('SBC65 SD CARD'); out.set(lab, 0); out[16] = n & 255; out[17] = n >> 8;
    for (const [k, v] of m.sd.blocks) if (k > 0 && k * 512 < size) out.set(v, k * 512);
    const a = document.createElement('a');
    a.href = URL.createObjectURL(new Blob([out], { type: 'application/octet-stream' }));
    a.download = 'sbc65-card.img'; a.click();
    setTimeout(() => URL.revokeObjectURL(a.href), 5000);
  });
  $('fCard').addEventListener('change', async e => {
    const f = e.target.files[0]; e.target.value = '';
    if (!f) return;
    const buf = new Uint8Array(await f.arrayBuffer());
    const map = new Map();
    for (let b = 0; b * 512 < buf.length; b++) {
      const d = buf.subarray(b * 512, b * 512 + 512);
      for (let i = 0; i < d.length; i++) if (d[i]) { map.set(b, d.slice()); break; }
    }
    m.sd.blocks = map; m.sd.onChange();
    reset(true);
    toast('Card image loaded: ' + f.name);
  });
  $('bDemoCard').addEventListener('click', async () => {
    if (!confirm('Put the original demo card back? Everything saved on the simulated card is lost.')) return;
    m.sd.blocks = await demoBlocks(); m.sd.onChange();
    reset(true);
  });

  // ------------------------------------------------------------ run loop
  const speedSel = $('speed');
  try { const s = localStorage.getItem('sbc65fpga.speed'); if (s !== null) speedSel.value = s; } catch (e) {}
  speedSel.addEventListener('change', () => { try { localStorage.setItem('sbc65fpga.speed', speedSel.value); } catch (e) {} kbd.focus(); });
  let last = performance.now(), hzCycles = 0, hzT = last, ledOn = 0;
  function frame(now) {
    const dt = Math.min(100, now - last); last = now;
    const hz = +speedSel.value;
    const budget = hz ? hz * dt / 1000 : 0;
    const start = m.cpu.cycles;
    if (hz) {
      let left = budget;
      while (left > 0) {
        if (paste.length && m.rx.length === 0 && m.waitingForKey()) { send(paste.shift()); showPaste(); }
        const step = Math.min(left, 5000); m.run(step); left -= step;
      }
    } else {
      const tEnd = performance.now() + 12;
      while (performance.now() < tEnd) {
        if (paste.length && m.rx.length === 0 && m.waitingForKey()) { send(paste.shift()); showPaste(); }
        m.run(20000);
      }
    }
    hzCycles += m.cpu.cycles - start;
    if (now - hzT > 1000) {
      $('sHz').textContent = (hzCycles / (now - hzT) / 1000).toFixed(2) + ' MHz';
      hzCycles = 0; hzT = now;
    }
    $('sPC').textContent = m.cpu.pc.toString(16).toUpperCase().padStart(4, '0');
    const b = Math.floor(now / 500) & 1;
    if (b !== blink) { blink = b; m.term.dirty = true; }
    if (m.term.dirty) draw();
    if (led) { $('led').className = 'led ' + (led === 2 ? 'write' : 'read'); ledOn = now; led = 0; cardDirty = true; }
    else if (ledOn && now - ledOn > 150) { $('led').className = 'led'; ledOn = 0; }
    if (cardDirty && (!ledOn)) drawCard();
    requestAnimationFrame(frame);
  }
  draw(); drawCard();
  kbd.focus();
  requestAnimationFrame(frame);
})();

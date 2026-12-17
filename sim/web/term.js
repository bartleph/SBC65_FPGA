// The hardware terminal (rtl/terminal.vhd with COLOUR => true): every byte
// the CPU sends through the console ACIA is drawn on the 80 x 32 screen.
// Screen RAM: 32 rows of 128 cells; the row on screen is (row + top) & 31.
// OSI mode: 64 columns, and the CPU's $D000-$D7FF writes land in the same RAM.
'use strict';
function Terminal() {
  const t = this;
  const ATTR0 = 0x87;
  t.chr = new Uint8Array(4096);
  t.attr = new Uint8Array(4096);
  t.top = 0; t.row = 0; t.col = 0;
  t.osi = 0;
  t.dirty = true;
  let wrapPend = 0, inverse = 0, attr = ATTR0;
  let state = 0;                 // 0 idle, 1 ESC, 2 CSI
  let p1 = 0, p2 = 0, pidx = 0, pc = 0, attrN = ATTR0, invN = 0;
  const lastRow = 31;
  const lastCol = () => t.osi ? 63 : 79;
  const phys = cell => (cell + (t.top << 7)) & 4095;

  function clear(from, to) {     // logical cells [from, to)
    for (let c = from; c < to; c++) { const p = phys(c); t.chr[p] = 0x20; t.attr[p] = attr; }
    t.dirty = true;
  }
  function sgr(n, a, inv) {
    if (n === 0) return [ATTR0, 0];
    if (n === 1) return [a | 8, inv];
    if (n === 22) return [a & ~8, inv];
    if (n === 7) return [a, 1];
    if (n === 27) return [a, 0];
    if (n >= 30 && n <= 37) return [(a & 0x78) | (n - 30), inv];
    if (n === 39) return [(a & 0x78) | 0x87, inv];
    if (n >= 90 && n <= 97) return [(a & 0x70) | 8 | (n - 90), inv];
    if (n >= 40 && n <= 47) return [(a & 0x8F) | ((n - 40) << 4), inv];
    if (n === 49) return [a & 0x8F, inv];
    return [a, inv];
  }
  const t10 = (p, d) => Math.min(127, p * 10 + d);
  function newline() {
    if (t.row < lastRow) t.row++;
    else { t.top = (t.top + 1) & 31; clear(lastRow * 128, lastRow * 128 + 128); }
  }
  t.put = b => {
    t.dirty = true;
    let put = false;
    const n = p1 === 0 ? 1 : p1;
    if (state === 0) {
      switch (b) {
        case 0x0D: t.col = 0; wrapPend = 0; break;
        case 0x0A: wrapPend = 0; newline(); break;
        case 0x08: wrapPend = 0; if (t.col) t.col--; break;
        case 0x09: t.col = t.col < lastCol() - 7 ? ((t.col >> 3) + 1) << 3 : lastCol(); break;
        case 0x0C: t.row = 0; t.col = 0; wrapPend = 0; clear(0, 4096); break;
        case 0x1B: state = 1; break;
        default: if (b >= 0x20 && b !== 0x7F) put = true;
      }
    } else if (state === 1) {
      if (b === 0x5B) { p1 = p2 = pidx = pc = 0; attrN = attr; invN = inverse; state = 2; }
      else if (b === 0x63) { t.row = t.col = 0; wrapPend = 0; inverse = 0; attr = ATTR0; clear(0, 4096); state = 0; }
      else state = 0;
    } else {
      if (b >= 0x30 && b <= 0x39) {
        if (!pidx) p1 = t10(p1, b & 15); else p2 = t10(p2, b & 15);
        pc = t10(pc, b & 15);
      } else if (b === 0x3B) {
        pidx = 1; [attrN, invN] = sgr(pc, attrN, invN); pc = 0;
      } else if (b >= 0x40 && b <= 0x7E) {
        state = 0; wrapPend = 0;
        const cell = t.row * 128 + t.col;
        switch (b) {
          case 0x41: t.row = Math.max(0, t.row - n); break;
          case 0x42: t.row = Math.min(lastRow, t.row + n); break;
          case 0x43: t.col = Math.min(lastCol(), t.col + n); break;
          case 0x44: t.col = Math.max(0, t.col - n); break;
          case 0x48: case 0x66:
            t.row = p1 === 0 ? 0 : Math.min(lastRow, p1 - 1);
            t.col = p2 === 0 ? 0 : Math.min(lastCol(), p2 - 1); break;
          case 0x4A:
            if (p1 === 0) clear(cell, 4096); else if (p1 === 1) clear(0, cell + 1); else if (p1 === 2) clear(0, 4096); break;
          case 0x4B:
            if (p1 === 0) clear(cell, t.row * 128 + 128); else if (p1 === 1) clear(t.row * 128, cell + 1);
            else if (p1 === 2) clear(t.row * 128, t.row * 128 + 128); break;
          case 0x6D: [attr, inverse] = sgr(pc, attrN, invN); break;
        }
      } else if (b < 0x20) state = 0;
    }
    if (put) {
      if (wrapPend) { t.col = 0; wrapPend = 0; newline(); }
      const p = phys(t.row * 128 + t.col);
      t.chr[p] = (b & 0x7F) | ((b & 0x80) | (inverse ? 0x80 : 0));
      t.attr[p] = attr;
      if (t.col >= lastCol()) wrapPend = 1; else t.col++;
    }
  };
  t.setOSI = o => { t.osi = o; if (t.col > lastCol()) t.col = lastCol(); t.dirty = true; };
  t.reset = () => {
    t.top = t.row = t.col = 0; wrapPend = 0; inverse = 0; attr = ATTR0; state = 0; t.osi = 0;
    clear(0, 4096);
  };
  // the screen as text (for tests and "Copy text")
  t.text = () => {
    const cols = t.osi ? 64 : 80, lines = [];
    for (let r = 0; r < 32; r++) {
      let s = '';
      for (let c = 0; c < cols; c++) { const ch = t.chr[(((r + t.top) & 31) << 7) + c] & 0x7F; s += ch >= 0x20 && ch < 0x7F ? String.fromCharCode(ch) : ' '; }
      lines.push(s.replace(/\s+$/, ''));
    }
    return lines.join('\n').replace(/\s+$/, '');
  };
  t.reset();
}
if (typeof module !== 'undefined') module.exports = { Terminal };

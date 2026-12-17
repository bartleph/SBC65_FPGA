// W65C02S CPU core. read(addr) / write(addr, value) are supplied by the machine.
// step() executes one instruction and returns its cycle count.
function CPU65C02(read, write) {
  const c = this;
  c.a = 0; c.x = 0; c.y = 0; c.sp = 0xFD; c.pc = 0;
  c.n = 0; c.v = 0; c.d = 0; c.i = 1; c.z = 0; c.cy = 0;
  c.cycles = 0; c.waiting = false; c.stopped = false;

  const rd = read, wr = write;
  const rw = a => rd(a) | (rd((a + 1) & 0xFFFF) << 8);
  const rwz = a => rd(a & 0xFF) | (rd((a + 1) & 0xFF) << 8);
  const fetch = () => { const v = rd(c.pc); c.pc = (c.pc + 1) & 0xFFFF; return v; };
  const fetchw = () => { const v = rw(c.pc); c.pc = (c.pc + 2) & 0xFFFF; return v; };
  const push = v => { wr(0x100 | c.sp, v & 0xFF); c.sp = (c.sp - 1) & 0xFF; };
  const pull = () => { c.sp = (c.sp + 1) & 0xFF; return rd(0x100 | c.sp); };
  const nz = v => { c.n = v & 0x80; c.z = (v & 0xFF) === 0 ? 1 : 0; return v & 0xFF; };

  c.getP = () => (c.n ? 0x80 : 0) | (c.v ? 0x40 : 0) | 0x20 | 0x10 | (c.d ? 8 : 0) | (c.i ? 4 : 0) | (c.z ? 2 : 0) | (c.cy ? 1 : 0);
  c.setP = p => { c.n = p & 0x80; c.v = p & 0x40 ? 1 : 0; c.d = p & 8 ? 1 : 0; c.i = p & 4 ? 1 : 0; c.z = p & 2 ? 1 : 0; c.cy = p & 1; };
  c.reset = () => { c.sp = 0xFD; c.d = 0; c.i = 1; c.waiting = false; c.stopped = false; c.pc = rw(0xFFFC); };
  c.rts = () => { const lo = pull(), hi = pull(); c.pc = (((hi << 8) | lo) + 1) & 0xFFFF; };
  c.irq = () => {
    c.waiting = false;
    if (c.i) return;
    push(c.pc >> 8); push(c.pc); push(c.getP() & ~0x10); c.i = 1; c.d = 0; c.pc = rw(0xFFFE); c.cycles += 7;
  };
  c.nmi = () => {
    c.waiting = false;
    push(c.pc >> 8); push(c.pc); push(c.getP() & ~0x10); c.i = 1; c.d = 0; c.pc = rw(0xFFFA); c.cycles += 7;
  };

  // ---- addressing modes: return an effective address ----
  let extra = 0;
  const zp = () => fetch();
  const zpx = () => (fetch() + c.x) & 0xFF;
  const zpy = () => (fetch() + c.y) & 0xFF;
  const ab = () => fetchw();
  const abx = () => { const b = fetchw(), a = (b + c.x) & 0xFFFF; if ((a ^ b) & 0xFF00) extra = 1; return a; };
  const aby = () => { const b = fetchw(), a = (b + c.y) & 0xFFFF; if ((a ^ b) & 0xFF00) extra = 1; return a; };
  const izx = () => rwz((fetch() + c.x) & 0xFF);
  const izy = () => { const b = rwz(fetch()), a = (b + c.y) & 0xFFFF; if ((a ^ b) & 0xFF00) extra = 1; return a; };
  const izp = () => rwz(fetch());

  // ---- ALU ----
  function adc(v) {
    if (c.d) {
      let lo = (c.a & 0x0F) + (v & 0x0F) + c.cy;
      if (lo >= 0x0A) lo = ((lo + 0x06) & 0x0F) + 0x10;
      let r = (c.a & 0xF0) + (v & 0xF0) + lo;
      const s = (c.a & 0xF0) - ((c.a & 0x80) << 1) + (v & 0xF0) - ((v & 0x80) << 1) + lo;
      c.v = (s < -128 || s > 127) ? 1 : 0;
      if (r >= 0xA0) r += 0x60;
      c.cy = r >= 0x100 ? 1 : 0;
      c.a = nz(r);
      extra += 1;
    } else {
      const r = c.a + v + c.cy;
      c.v = (~(c.a ^ v) & (c.a ^ r) & 0x80) ? 1 : 0;
      c.cy = r > 0xFF ? 1 : 0;
      c.a = nz(r);
    }
  }
  function sbc(v) {
    if (c.d) {
      const b = c.a - v + c.cy - 1;
      c.v = ((c.a ^ v) & (c.a ^ b) & 0x80) ? 1 : 0;
      let lo = (c.a & 0x0F) - (v & 0x0F) + c.cy - 1;
      let r = c.a - v + c.cy - 1;
      if (r < 0) r -= 0x60;
      if (lo < 0) r -= 0x06;
      c.cy = b >= 0 ? 1 : 0;
      c.a = nz(r & 0xFF);
      extra += 1;
    } else {
      const r = c.a - v - (1 - c.cy);
      c.v = ((c.a ^ v) & (c.a ^ r) & 0x80) ? 1 : 0;
      c.cy = r >= 0 ? 1 : 0;
      c.a = nz(r & 0xFF);
    }
  }
  const cmp = (r, v) => { const t = r - v; c.cy = t >= 0 ? 1 : 0; nz(t & 0xFF); };
  const bit = v => { c.z = (c.a & v) === 0 ? 1 : 0; c.n = v & 0x80; c.v = v & 0x40 ? 1 : 0; };
  const asl = v => { c.cy = (v >> 7) & 1; return nz(v << 1); };
  const lsr = v => { c.cy = v & 1; return nz(v >> 1); };
  const rol = v => { const r = (v << 1) | c.cy; c.cy = (v >> 7) & 1; return nz(r); };
  const ror = v => { const r = (v >> 1) | (c.cy << 7); c.cy = v & 1; return nz(r); };
  const branch = cond => {
    const o = fetch();
    if (cond) {
      const t = (c.pc + (o < 128 ? o : o - 256)) & 0xFFFF;
      extra += ((t ^ c.pc) & 0xFF00) ? 2 : 1;
      c.pc = t;
    }
  };
  const rmw = (ea, f) => wr(ea, f(rd(ea)));

  const ops = new Array(256);
  const cyc = new Uint8Array(256);
  function op(code, n, f) { ops[code] = f; cyc[code] = n; }

  // loads / stores
  const LD = (reg, list) => list.forEach(([code, n, m]) => op(code, n, () => { c[reg] = nz(m === 'imm' ? fetch() : rd(m())); }));
  LD('a', [[0xA9, 2, 'imm'], [0xA5, 3, zp], [0xB5, 4, zpx], [0xAD, 4, ab], [0xBD, 4, abx], [0xB9, 4, aby], [0xA1, 6, izx], [0xB1, 5, izy], [0xB2, 5, izp]]);
  LD('x', [[0xA2, 2, 'imm'], [0xA6, 3, zp], [0xB6, 4, zpy], [0xAE, 4, ab], [0xBE, 4, aby]]);
  LD('y', [[0xA0, 2, 'imm'], [0xA4, 3, zp], [0xB4, 4, zpx], [0xAC, 4, ab], [0xBC, 4, abx]]);
  const ST = (val, list) => list.forEach(([code, n, m]) => op(code, n, () => { const ea = m(); extra = 0; wr(ea, val()); }));
  ST(() => c.a, [[0x85, 3, zp], [0x95, 4, zpx], [0x8D, 4, ab], [0x9D, 5, abx], [0x99, 5, aby], [0x81, 6, izx], [0x91, 6, izy], [0x92, 5, izp]]);
  ST(() => c.x, [[0x86, 3, zp], [0x96, 4, zpy], [0x8E, 4, ab]]);
  ST(() => c.y, [[0x84, 3, zp], [0x94, 4, zpx], [0x8C, 4, ab]]);
  ST(() => 0, [[0x64, 3, zp], [0x74, 4, zpx], [0x9C, 4, ab], [0x9E, 5, abx]]);

  // ALU group
  const ALU = (base, f) => {
    const m = [[0x09, 2, 'imm'], [0x05, 3, zp], [0x15, 4, zpx], [0x0D, 4, ab], [0x1D, 4, abx], [0x19, 4, aby], [0x01, 6, izx], [0x11, 5, izy], [0x12, 5, izp]];
    m.forEach(([o, n, mode]) => op(base + o, n, () => f(mode === 'imm' ? fetch() : rd(mode()))));
  };
  ALU(0x00, v => { c.a = nz(c.a | v); });
  ALU(0x20, v => { c.a = nz(c.a & v); });
  ALU(0x40, v => { c.a = nz(c.a ^ v); });
  ALU(0x60, adc);
  ALU(0xC0, v => cmp(c.a, v));
  ALU(0xE0, sbc);
  // ALU(base) placed opcodes at base+0x09 etc. -- fix-up: the helper adds base to each listed opcode
  [[0xE0, 2, 'imm'], [0xE4, 3, zp], [0xEC, 4, ab]].forEach(([o, n, m]) => op(o, n, () => cmp(c.x, m === 'imm' ? fetch() : rd(m()))));
  [[0xC0, 2, 'imm'], [0xC4, 3, zp], [0xCC, 4, ab]].forEach(([o, n, m]) => op(o, n, () => cmp(c.y, m === 'imm' ? fetch() : rd(m()))));
  [[0x24, 3, zp], [0x34, 4, zpx], [0x2C, 4, ab], [0x3C, 4, abx]].forEach(([o, n, m]) => op(o, n, () => bit(rd(m()))));
  op(0x89, 2, () => { const v = fetch(); c.z = (c.a & v) === 0 ? 1 : 0; });

  // shifts / inc / dec
  const SH = (codes, f) => {
    op(codes[0], 2, () => { c.a = f(c.a); });
    [[codes[1], 5, zp], [codes[2], 6, zpx], [codes[3], 6, ab], [codes[4], 6, abx]].forEach(([o, n, m]) => op(o, n, () => { const ea = m(); extra = 0; rmw(ea, f); }));
  };
  SH([0x0A, 0x06, 0x16, 0x0E, 0x1E], asl);
  SH([0x4A, 0x46, 0x56, 0x4E, 0x5E], lsr);
  SH([0x2A, 0x26, 0x36, 0x2E, 0x3E], rol);
  SH([0x6A, 0x66, 0x76, 0x6E, 0x7E], ror);
  const inc = v => nz(v + 1), dec = v => nz(v - 1);
  op(0x1A, 2, () => { c.a = inc(c.a); }); op(0x3A, 2, () => { c.a = dec(c.a); });
  [[0xE6, 5, zp], [0xF6, 6, zpx], [0xEE, 6, ab], [0xFE, 7, abx]].forEach(([o, n, m]) => op(o, n, () => { const ea = m(); extra = 0; rmw(ea, inc); }));
  [[0xC6, 5, zp], [0xD6, 6, zpx], [0xCE, 6, ab], [0xDE, 7, abx]].forEach(([o, n, m]) => op(o, n, () => { const ea = m(); extra = 0; rmw(ea, dec); }));
  op(0xE8, 2, () => { c.x = inc(c.x); }); op(0xCA, 2, () => { c.x = dec(c.x); });
  op(0xC8, 2, () => { c.y = inc(c.y); }); op(0x88, 2, () => { c.y = dec(c.y); });
  // TSB / TRB
  [[0x04, 5, zp], [0x0C, 6, ab]].forEach(([o, n, m]) => op(o, n, () => { const ea = m(), v = rd(ea); c.z = (v & c.a) ? 0 : 1; wr(ea, v | c.a); }));
  [[0x14, 5, zp], [0x1C, 6, ab]].forEach(([o, n, m]) => op(o, n, () => { const ea = m(), v = rd(ea); c.z = (v & c.a) ? 0 : 1; wr(ea, v & ~c.a & 0xFF); }));

  // transfers / stack / flags
  op(0xAA, 2, () => { c.x = nz(c.a); }); op(0x8A, 2, () => { c.a = nz(c.x); });
  op(0xA8, 2, () => { c.y = nz(c.a); }); op(0x98, 2, () => { c.a = nz(c.y); });
  op(0xBA, 2, () => { c.x = nz(c.sp); }); op(0x9A, 2, () => { c.sp = c.x; });
  op(0x48, 3, () => push(c.a)); op(0x68, 4, () => { c.a = nz(pull()); });
  op(0xDA, 3, () => push(c.x)); op(0xFA, 4, () => { c.x = nz(pull()); });
  op(0x5A, 3, () => push(c.y)); op(0x7A, 4, () => { c.y = nz(pull()); });
  op(0x08, 3, () => push(c.getP())); op(0x28, 4, () => c.setP(pull()));
  op(0x18, 2, () => { c.cy = 0; }); op(0x38, 2, () => { c.cy = 1; });
  op(0x58, 2, () => { c.i = 0; }); op(0x78, 2, () => { c.i = 1; });
  op(0xD8, 2, () => { c.d = 0; }); op(0xF8, 2, () => { c.d = 1; });
  op(0xB8, 2, () => { c.v = 0; });
  op(0xEA, 2, () => {});

  // jumps / branches
  op(0x4C, 3, () => { c.pc = fetchw(); });
  op(0x6C, 6, () => { c.pc = rw(fetchw()); });
  op(0x7C, 6, () => { c.pc = rw((fetchw() + c.x) & 0xFFFF); });
  op(0x20, 6, () => { const t = fetchw(); const r = (c.pc - 1) & 0xFFFF; push(r >> 8); push(r); c.pc = t; });
  op(0x60, 6, () => c.rts());
  op(0x40, 6, () => { c.setP(pull()); const lo = pull(), hi = pull(); c.pc = (hi << 8) | lo; });
  op(0x00, 7, () => { const r = (c.pc + 1) & 0xFFFF; push(r >> 8); push(r); push(c.getP() | 0x10); c.i = 1; c.d = 0; c.pc = rw(0xFFFE); });
  op(0x10, 2, () => branch(!c.n)); op(0x30, 2, () => branch(c.n));
  op(0x50, 2, () => branch(!c.v)); op(0x70, 2, () => branch(c.v));
  op(0x90, 2, () => branch(!c.cy)); op(0xB0, 2, () => branch(c.cy));
  op(0xD0, 2, () => branch(!c.z)); op(0xF0, 2, () => branch(c.z));
  op(0x80, 3, () => { const o = fetch(); const t = (c.pc + (o < 128 ? o : o - 256)) & 0xFFFF; if ((t ^ c.pc) & 0xFF00) extra = 1; c.pc = t; });

  // Rockwell / WDC bit instructions
  for (let b = 0; b < 8; b++) {
    op(0x07 + b * 16, 5, () => { const ea = zp(); wr(ea, rd(ea) & ~(1 << b)); });          // RMBb
    op(0x87 + b * 16, 5, () => { const ea = zp(); wr(ea, rd(ea) | (1 << b)); });           // SMBb
    op(0x0F + b * 16, 5, () => { const v = rd(zp()); branch(!(v & (1 << b))); });         // BBRb
    op(0x8F + b * 16, 5, () => { const v = rd(zp()); branch(v & (1 << b)); });            // BBSb
  }
  op(0xCB, 3, () => { c.waiting = true; });   // WAI
  op(0xDB, 3, () => { c.stopped = true; });   // STP

  // undefined opcodes are NOPs of the right length on the 65C02
  for (let o = 0; o < 256; o++) {
    if (ops[o]) continue;
    const lo = o & 0x0F;
    if (lo === 0x02) op(o, 2, () => { fetch(); });
    else if (lo === 0x03 || lo === 0x0B) op(o, 1, () => {});
    else if (o === 0x44) op(o, 3, () => { fetch(); });
    else if (o === 0x54 || o === 0xD4 || o === 0xF4) op(o, 4, () => { fetch(); });
    else if (o === 0x5C) op(o, 8, () => { fetchw(); });
    else if (o === 0xDC || o === 0xFC) op(o, 4, () => { fetchw(); });
    else op(o, 2, () => {});
  }

  c.step = () => {
    if (c.stopped || c.waiting) { c.cycles += 1; return 1; }
    const o = fetch();
    extra = 0;
    ops[o]();
    const n = cyc[o] + extra;
    c.cycles += n;
    return n;
  };
}

if (typeof module !== "undefined") module.exports = { CPU65C02 };

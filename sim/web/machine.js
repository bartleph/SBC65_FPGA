// SBC65 FPGA machine model (the 10CL025 / VGA build).
//   RAM       $0000-$BFFF (48K)
//   Forth ROM $A000-$BFFF when the bank latch bit 0 is set
//   I/O       $C080 ACIA (6850), $C090 VIA port B (SD card, bit-banged SPI),
//             $C0A0 bank latch (bit 0 Forth ROM, bit 1 OSI mode, bit 2 OSI
//             keyboard polarity), $C0B0 I2C clock, $C0C0-$C0C2 RAM disk,
//             $C0F0 Ethernet (EthPort below)
//   ROM       $C100-$FFFF (65C02D V4.2: SD driver, DOSX, DOS)
//   OSI mode  $D000-$D7FF screen, $DF00 keyboard matrix, for code run from
//             RAM (instruction fetches and DOSX commands still see the ROM)
// The SD card is emulated at the SPI level on the VIA pins, so the ROM's own
// driver runs unchanged. The clock (DS3231) is served by trapping the ROM's
// RTCGET / RTCSET routines ($E6E7 / $E718, also
// reached through $E4F9 / $E4FC) with the PC's own clock.
'use strict';

// ---------------------------------------------------------------- SD card
// Card contents: a sparse map of 512-byte blocks (missing blocks read as 0).
function SDCard() {
  const sd = this;
  sd.blocks = new Map();
  sd.onAccess = () => {};       // (block, 'read' | 'write')
  sd.onChange = () => {};
  let cs = 1, clk = 0, din = 1;
  let inb = 0, bits = 0;        // byte coming in
  let out = 0xFF, dobit = 1;    // byte going out, and the DO pin
  const q = [];                 // bytes to send
  let cmd = [], app = false, idle = true;
  let wrBlock = -1, wrBuf = null, wrPos = -1;   // CMD24 data phase
  sd.present = true;

  sd.read = n => sd.blocks.get(n) || null;
  sd.write = (n, data) => { sd.blocks.set(n, data); sd.onChange(n); };

  function respond(bytes) { for (const b of bytes) q.push(b); }
  function command(c) {
    const op = c[0] & 0x3F;
    const arg = ((c[1] << 24) | (c[2] << 16) | (c[3] << 8) | c[4]) >>> 0;
    q.push(0xFF);                                  // one byte before R1
    if (app && op === 41) {                        // ACMD41
      app = false; idle = false; respond([0x00]); return;
    }
    app = false;
    switch (op) {
      case 0: idle = true; respond([0x01]); break;
      case 8: respond([0x01, 0x00, 0x00, 0x01, arg & 0xFF]); break;
      case 55: app = true; respond([idle ? 0x01 : 0x00]); break;
      case 58: respond([idle ? 0x01 : 0x00, 0xC0, 0xFF, 0x80, 0x00]); break;   // SDHC
      case 16: respond([0x00]); break;
      case 17: {                                   // READ_SINGLE_BLOCK
        const d = sd.read(arg);
        sd.onAccess(arg, 'read');
        respond([0x00, 0xFF, 0xFE]);
        for (let i = 0; i < 512; i++) q.push(d ? d[i] : 0);
        respond([0xFF, 0xFF]);
        break;
      }
      case 24:                                     // WRITE_BLOCK
        respond([0x00]);
        wrBlock = arg; wrBuf = new Uint8Array(512); wrPos = -1;
        break;
      default: respond([0x04]);                    // illegal command
    }
  }
  function byteIn(b) {
    if (wrBlock >= 0) {                            // write data phase
      if (wrPos < 0) { if (b === 0xFE) wrPos = 0; return; }
      if (wrPos < 512) wrBuf[wrPos] = b;
      wrPos++;
      if (wrPos === 514) {                         // data + CRC
        sd.write(wrBlock, wrBuf); sd.onAccess(wrBlock, 'write');
        wrBlock = -1;
        respond([0x05, 0x00, 0xFF]);               // accepted, busy, ready
      }
      return;
    }
    if (cmd.length === 0 && (b & 0xC0) !== 0x40) return;
    cmd.push(b);
    if (cmd.length === 6) { const c = cmd; cmd = []; command(c); }
  }
  // VIA port B pins: PB0 CLK, PB1 DI, PB2 CS (outputs); DO comes back on PB7
  sd.pins = (nclk, ndi, ncs) => {
    if (!sd.present) return;
    if (ncs && !cs) {                              // deselected: the reply is dropped
      cmd = []; bits = 0; inb = 0; q.length = 0;
    }
    if (!ncs && cs) { bits = 0; inb = 0; out = q.length ? q.shift() : 0xFF; dobit = out >> 7 & 1; }
    cs = ncs;
    if (!cs) {
      if (nclk && !clk) {                          // rising edge: sample DI
        inb = ((inb << 1) | ndi) & 0xFF;
        bits++;
        if (bits === 8) { bits = 0; byteIn(inb); inb = 0; out = q.length ? q.shift() : 0xFF; }
      } else if (!nclk && clk) {                   // falling edge: next DO bit
        dobit = (out >> (7 - bits)) & 1;
      }
    }
    clk = nclk; din = ndi;
  };
  sd.dout = () => (!sd.present || cs) ? 1 : dobit;
  sd.powerOn = () => { q.length = 0; cmd = []; app = false; idle = true; wrBlock = -1; cs = 1; };
}

// Card layout (as rom/SD.S and tools/hfe2sd.c)
const CARD = {
  FIRST: 2048, SLOT: 3200,
  blk(slot, track, sector, k) { return 2048 + slot * 3200 + track * 80 + (sector - 1) * 5 + k; },
};

// ---------------------------------------------------------------- machine
// ---------------------------------------------------------------- Ethernet
// The 10CL025 build's Ethernet port at $C0F0-$C0FF (rtl/eth_mii.vhd), at the
// register level: two received-frame slots, a send buffer, the MAC address
// filter, the IP address page, and the RTL8211EG on MDIO (PHY address 1,
// link up at 100 Mbit/s). Frames reach the CPU only while $C0FF bit 1 is
// set, as in the hardware. The hardware's telnet server (and its own
// answers to ARP and ping) are not modelled: there is no network here.
// What the SBC sends goes to eth.onSend(frame); eth.receive(frame) delivers
// a frame (without its checksum) as if it came off the wire. eth.host()
// adds a pretend PC at 192.168.0.1 that answers ARP and ping.
function EthPort() {
  const e = this;
  e.mac = [0x02, 0x65, 0x02, 0x00, 0x00, 0x41];
  e.ip = [192, 168, 0, 65];
  e.promisc = 0; e.cpuRx = 0; e.cpuArp = 0; e.page = 0;
  e.rxq = [];                     // received frames waiting (2 slots)
  e.lost = 0;
  e.txbuf = new Uint8Array(2048);
  e.txLen = 0;
  e.onSend = () => {};
  let ptr = 0, ptrTx = 0, md = 0, rst = 0;
  e.reset = () => { e.rxq.length = 0; e.lost = 0; ptr = 0; ptrTx = 0; md = 0; rst = 0; e.promisc = 0; e.cpuRx = 0; e.cpuArp = 0; e.page = 0; };
  e.receive = f => {
    if (f.length < 60) { const g = new Uint8Array(60); g.set(f); f = g; }
    const bc = f.slice(0, 6).every(x => x === 0xFF);
    const me = e.mac.every((x, i) => f[i] === x);
    if (!bc && !me && !e.promisc) return false;
    if (!e.cpuRx) return false;
    if (e.rxq.length >= 2) { e.lost = 1; return false; }
    e.rxq.push(Uint8Array.from(f.slice(0, 2048)));
    return true;
  };
  // ---- the PHY on MDIO
  const phyRegs = new Map([[0, 0x1140], [1, 0x796D], [2, 0x001C], [3, 0xC915], [9, 0x0200], [0x11, 0x6C00]]);
  let mdc = 0, ones = 0, st = 'idle', sh = 0, nb = 0, rdData = 0, phyDrive = -1, op = 0, phyA = 0, regA = 0;
  function mdEdge(bit) {          // a rising MDC edge; bit = what the MAC drives (1 if not driving)
    switch (st) {
      case 'idle':
        if (bit) ones++;
        else { if (ones >= 32) st = 'start'; ones = 0; }
        break;
      case 'start':
        if (bit) { st = 'cmd'; sh = 0; nb = 0; } else st = 'idle';
        break;
      case 'cmd':
        sh = (sh << 1) | bit; nb++;
        if (nb === 12) {
          op = sh >> 10; phyA = (sh >> 5) & 31; regA = sh & 31;
          if (op === 2 && phyA === 1) { st = 'read'; nb = 0; rdData = phyRegs.get(regA) || 0; }
          else if (op === 1) { st = 'write'; nb = 0; sh = 0; }
          else st = 'idle';
        }
        break;
      case 'read':                // after edge 1 the PHY drives 0, then bits 15..0
        nb++;
        if (nb === 1) phyDrive = 0;
        else if (nb <= 17) phyDrive = (rdData >> (17 - nb)) & 1;
        else { phyDrive = -1; st = 'idle'; ones = bit ? 1 : 0; }
        break;
      case 'write':
        sh = (sh << 1) | bit; nb++;
        if (nb === 18) {
          if (phyA === 1 || phyA === 0) phyRegs.set(regA, sh & 0xFFFF);
          st = 'idle'; ones = 0;
        }
        break;
    }
  }
  e.read = r => {
    switch (r) {
      case 0: { const v = (e.rxq.length ? 1 : 0) | 4 | (e.lost << 3); e.lost = 0; return v; }
      case 1: return ptr & 0xFF;
      case 2: return (ptrTx << 7) | (ptr >> 8);
      case 3: {
        let v = 0;
        if (!ptrTx && e.rxq.length) v = ptr < e.rxq[0].length ? e.rxq[0][ptr] : 0;
        ptr = (ptr + 1) & 0x7FF; return v;
      }
      case 4: return e.rxq.length ? e.rxq[0].length & 0xFF : 0;
      case 5: return e.rxq.length ? e.rxq[0].length >> 8 : 0;
      case 6: return e.txLen & 0xFF;
      case 7: return e.txLen >> 8;
      case 8: {
        const pin = (md & 4) ? ((md >> 1) & 1) : (phyDrive >= 0 ? phyDrive : 1);
        return (pin << 4) | (rst << 3) | md;
      }
      case 15: return 0x45;
      default:
        if (!e.page) return e.mac[r - 9];
        if (r <= 12) return e.ip[r - 9];
        return r === 13 ? 0 : 0;               // no telnet connection here
    }
  };
  e.write = (r, v) => {
    switch (r) {
      case 0:
        if (v & 1) e.rxq.shift();
        if (v & 4) ptr = 0;
        if (v & 2) {
          const n = Math.max(e.txLen, 60);
          const f = new Uint8Array(n); f.set(e.txbuf.subarray(0, Math.min(e.txLen, 2048)));
          e.onSend(f);
        }
        break;
      case 1: ptr = (ptr & 0x700) | v; break;
      case 2: ptr = (ptr & 0xFF) | ((v & 7) << 8); ptrTx = v >> 7; break;
      case 3: if (ptrTx) e.txbuf[ptr] = v; ptr = (ptr + 1) & 0x7FF; break;
      case 6: e.txLen = (e.txLen & 0x700) | v; break;
      case 7: e.txLen = (e.txLen & 0xFF) | ((v & 7) << 8); break;
      case 8: {
        const nm = v & 1;
        md = v & 7; rst = (v >> 3) & 1;
        if (nm && !mdc) mdEdge((md & 4) ? (md >> 1) & 1 : 1);
        mdc = nm;
        break;
      }
      case 15: e.promisc = v & 1; e.cpuRx = (v >> 1) & 1; e.cpuArp = (v >> 2) & 1; e.page = v >> 7;
        if (!e.cpuRx) e.rxq.length = 0;   // (as eth_mii.vhd: frames waiting go when it stops asking)
        break;
      default:
        if (!e.page) e.mac[r - 9] = v;
        else if (r <= 12) e.ip[r - 9] = v;
    }
  };
  // ---- a pretend PC at 192.168.0.1 (02:00:00:00:00:01): answers ARP and ping
  e.host = (ip = [192, 168, 0, 1], hmac = [2, 0, 0, 0, 0, 1]) => {
    e.onSend = f => {
      const eq = (a, o, b) => b.every((x, i) => f[o + i] === x);
      if (f[12] === 8 && f[13] === 6 && f[21] === 1 && eq(f, 38, ip)) {
        const r = new Uint8Array(42);
        r.set(f.subarray(6, 12), 0); r.set(hmac, 6); r.set([8, 6, 0, 1, 8, 0, 6, 4, 0, 2], 12);
        r.set(hmac, 22); r.set(ip, 28); r.set(f.subarray(22, 32), 32);
        setTimeout(() => e.receive(r), 1);
      } else if (f[12] === 8 && f[13] === 0 && f[23] === 1 && f[34] === 8 && eq(f, 30, ip)) {
        const len = 14 + ((f[16] << 8) | f[17]);
        const r = Uint8Array.from(f.subarray(0, len));
        r.set(f.subarray(6, 12), 0); r.set(hmac, 6);
        r.set(f.subarray(30, 34), 26); r.set(f.subarray(26, 30), 30);
        r[34] = 0; r[36] = 0; r[37] = 0;
        const c = EthPort.cksum(r, 34, len - 34);
        r[36] = c >> 8; r[37] = c & 255;
        setTimeout(() => e.receive(r), 1);
      }
    };
  };
}
// the internet checksum of b[o .. o+n-1], ready to store (high byte first)
EthPort.cksum = (b, o, n) => {
  let s = 0;
  for (let i = 0; i < n; i += 2) s += (b[o + i] << 8) | (i + 1 < n ? b[o + i + 1] : 0);
  while (s > 0xFFFF) s = (s & 0xFFFF) + (s >> 16);
  return (~s) & 0xFFFF;
};

function SBCMachine(rom32k, font) {
  const m = this;
  const ram = new Uint8Array(0x10000);       // $0000-$BFFF used
  const rom = new Uint8Array(0x10000);
  for (let a = 0xA000; a < 0x10000; a++) rom[a] = rom32k[a - 0x8000];
  const xrom = rom32k.subarray(0, 0x1000);   // the extension ROM ($8000-$8FFF of the file), at $D000
  // the graphics (10CL025, rtl/gfx_plot.vhd): 320 x 200, 4 colours, 80 bytes a line
  m.gfx = new Uint8Array(16384);
  const gdef = [0, 9, 11, 15];
  const g = { mode: 0, x: 0, y: 0, col: 0, read: 0, pal: gdef.slice() };
  m.gfxState = () => g;
  function gcommand(c) {
    if (c === 2) { m.gfx.fill(g.col * 0x55); m.term.dirty = true; return; }
    if ((c === 1 || c === 3) && g.x < 320 && g.y < 200) {
      const i = g.y * 80 + (g.x >> 2), sh = 6 - 2 * (g.x & 3);
      g.read = (m.gfx[i] >> sh) & 3;
      if (c === 1) { m.gfx[i] = (m.gfx[i] & ~(3 << sh)) | (g.col << sh); m.term.dirty = true; }
    }
  }
  m.ram = ram;
  m.rdisk = new Uint8Array(0x10000);         // the RAM disk (upper 64K of the SRAM)
  let rdPtr = 0;
  m.sd = new SDCard();
  m.eth = new EthPort();
  m.term = new Terminal();
  m.rx = [];                                 // keys for the ACIA
  m.starve = 0;
  m.onOutput = () => {};                     // every byte the ACIA sends
  let fbank = 0, osi = 0, kbinv = 0, inDx = 0, xbank = 0;
  let spCol = 0, spRow = 0;                  // the screen port ($C0D0-$C0D7, 10CL025)
  let orb = 0, ddrb = 0;
  let okLatch = 0xFF;
  m.osiKeys = new Uint8Array(8);             // OSI matrix: row bits down
  m.capsLock = true;
  m.clockOffset = 0;                         // ms added to the PC's clock

  const osiAddr = a => ((((a >> 6) & 31) + m.term.top) & 31) * 128 + (a & 63);

  function kbdRead() {
    const rows = kbinv ? okLatch : (~okLatch & 0xFF);
    let v = 0;
    for (let r = 0; r < 8; r++) if (rows & (1 << r)) {
      let k = m.osiKeys[r];
      if (r === 0 && m.capsLock) k |= 1;     // SHIFT LOCK follows Caps Lock
      v |= k;
    }
    return kbinv ? v : (~v & 0xFF);
  }

  function read(a) {
    if (a < 0xC000) {
      if (a >= 0xA000 && fbank) return rom[a];
      return ram[a];
    }
    if (a >= 0xD000 && a < 0xE000 && xbank) return xrom[a - 0xD000];
    if (a >= 0xD000 && a < 0xE000 && osi && !inDx) {
      if (a < 0xD800) return m.term.chr[osiAddr(a)];
      if ((a & 1) === 0) return kbdRead();
      return 0;
    }
    if (a < 0xC100) {
      switch (a & 0xFFF0) {
        case 0xC080:
          if ((a & 1) === 0) { if (m.rx.length) m.starve = 0; else m.starve++; return 0x02 | (m.rx.length ? 1 : 0); }
          return m.rx.length ? m.rx.shift() : 0;
        case 0xC090:
          if ((a & 15) === 0) return ((orb & ddrb) | (~ddrb & 0x7F) | (m.sd.dout() << 7)) & 0xFF;
          if ((a & 15) === 2) return ddrb;
          return 0;
        case 0xC0A0: return 0xF0 | (xbank << 3) | (kbinv << 2) | (osi << 1) | fbank;
        case 0xC0D0:
          switch (a & 15) {
            case 0: return m.term.col;
            case 1: return m.term.row;
            case 2: return spCol;
            case 3: return spRow;
            case 4: { const v = m.term.chr[(((spRow + m.term.top) & 31) << 7) | spCol]; spCol = (spCol + 1) & 127; return v; }
            case 7: return 0xA5;
          }
          return 0xFF;
        case 0xC0E0:
          switch (a & 15) {
            case 0: return g.mode; case 1: return g.x & 255; case 2: return g.x >> 8;
            case 3: return g.y; case 4: return g.col; case 5: return 0; case 6: return g.read;
            case 8: case 9: case 10: case 11: return g.pal[(a & 15) - 8];
            case 15: return 0x47;
          }
          return 0xFF;
        case 0xC0B0: return 0xFF;
        case 0xC0F0: return m.eth.read(a & 15);
        case 0xC0C0:
          if ((a & 3) === 0) return rdPtr & 0xFF;
          if ((a & 3) === 1) return rdPtr >> 8;
          if ((a & 3) === 2) { const v = m.rdisk[rdPtr]; rdPtr = (rdPtr + 1) & 0xFFFF; return v; }
          return 0xFF;
      }
      return 0xFF;
    }
    return rom[a];
  }
  function write(a, v) {
    if (a < 0xC000) {
      if (a >= 0xA000 && fbank) return;
      ram[a] = v; return;
    }
    if (a >= 0xD000 && a < 0xE000 && osi && !inDx) {
      if (a < 0xD800) { m.term.chr[osiAddr(a)] = v; m.term.dirty = true; }
      else okLatch = v;                       // $D800-$DFFF: the keyboard row select
      return;
    }
    if (a >= 0xC100) return;
    switch (a & 0xFFF0) {
      case 0xC080:
        if (a & 1) { m.starve = 0; m.term.put(v); m.onOutput(v); }
        return;
      case 0xC090:
        if ((a & 15) === 0) orb = v;
        else if ((a & 15) === 2) ddrb = v;
        else return;
        { const p = (orb & ddrb) | (~ddrb & 0x7F); m.sd.pins(p & 1, (p >> 1) & 1, (p >> 2) & 1); }
        return;
      case 0xC0A0:
        fbank = v & 1; kbinv = (v >> 2) & 1; xbank = (v >> 3) & 1;
        if (((v >> 1) & 1) !== osi) { osi = (v >> 1) & 1; m.term.setOSI(osi); }
        return;
      case 0xC0E0:
        switch (a & 15) {
          case 0: g.mode = v & 3; m.term.dirty = true; break;
          case 1: g.x = (g.x & 256) | v; break;
          case 2: g.x = (g.x & 255) | ((v & 1) << 8); break;
          case 3: g.y = v; break;
          case 4: g.col = v & 3; break;
          case 5: gcommand(v & 3); break;
          case 8: case 9: case 10: case 11: g.pal[(a & 15) - 8] = v & 15; m.term.dirty = true; break;
        }
        return;
      case 0xC0F0: m.eth.write(a & 15, v); return;
      case 0xC0D0:
        if ((a & 15) === 2) spCol = v & 127;
        else if ((a & 15) === 3) spRow = v & 31;
        return;
      case 0xC0C0:
        if ((a & 3) === 0) rdPtr = (rdPtr & 0xFF00) | v;
        else if ((a & 3) === 1) rdPtr = (rdPtr & 0xFF) | (v << 8);
        else if ((a & 3) === 2) { m.rdisk[rdPtr] = v; rdPtr = (rdPtr + 1) & 0xFFFF; }
        return;
    }
  }
  const cpu = new CPU65C02(read, write);
  m.cpu = cpu;
  m.osiMode = () => osi;

  // ---- the clock: RTCGET ($E4F9) / RTCSET ($E4FC) ----
  const RTCB = 0x2E3E;
  const bcd = n => ((Math.floor(n / 10) % 10) << 4) | (n % 10);
  const unbcd = b => (b >> 4) * 10 + (b & 15);
  const hooks = new Map();
  const rtcGet = () => {
    const d = new Date(Date.now() + m.clockOffset);
    const v = [d.getSeconds(), d.getMinutes(), d.getHours(), d.getDay() + 1, d.getDate(), d.getMonth() + 1, d.getFullYear() % 100];
    v.forEach((x, i) => { ram[RTCB + i] = bcd(x); });
    cpu.cy = 0; cpu.rts();
  };
  const rtcSet = () => {
    const g = i => unbcd(ram[RTCB + i]);
    const t = new Date(2000 + g(6), g(5) - 1, g(4), g(2), g(1), g(0));
    m.clockOffset = t.getTime() - Date.now();
    cpu.cy = 0; cpu.rts();
  };
  // the jump table entries, and the routines themselves (TI calls them directly)
  hooks.set(0xE4F9, rtcGet); hooks.set(0xE6E7, rtcGet);
  hooks.set(0xE4FC, rtcSet); hooks.set(0xE718, rtcSet);
  const hookAt = new Uint8Array(0x10000);
  for (const a of hooks.keys()) hookAt[a] = 1;

  m.run = cycles => {
    const end = cpu.cycles + cycles;
    while (cpu.cycles < end) {
      const pc = cpu.pc;
      if (pc >= 0xD000) { if (pc < 0xE000) inDx = 1; }
      else if (pc < 0xC000) inDx = 0;
      if (hookAt[pc]) { hooks.get(pc)(); cpu.cycles += 20; continue; }
      cpu.step();
      if (cpu.stopped) break;
    }
  };
  m.waitingForKey = () => m.starve > 50;
  m.reset = cold => {
    if (cold) { ram.fill(0); m.rdisk.fill(0); m.sd.powerOn(); }
    fbank = 0; osi = 0; kbinv = 0; inDx = 0; xbank = 0; spCol = 0; spRow = 0;
    g.mode = 0; g.pal = gdef.slice(); orb = 0; ddrb = 0; okLatch = 0xFF;
    m.term.reset();
    m.eth.reset();
    m.rx.length = 0;
    cpu.reset();
  };
  m.key = code => { m.rx.push(code & 0xFF); };
  m.reset(true);
}

if (typeof module !== 'undefined') module.exports = { SBCMachine, SDCard, EthPort, CARD };

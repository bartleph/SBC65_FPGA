// test_netdrive.js - the network drive and the start-up settings, on the
// web simulator's machine model with the real ROM. This test plays the
// server (192.168.1.11): it answers ARP and the UDP block requests from
// an image in memory, built the same way as netdrive.py's.
//   node test_netdrive.js CARD.img [PORT]   (with PORT: the requests go to
//                                          the real netdrive.py on that UDP
//                                          port instead, through udpq.py)
//   CARD.img: a card whose MENU has the lines
//   ;IP 192.168.1.50 ;SERVER 192.168.1.11 ;drive p  (see mktestcard.py)
'use strict';
const fs = require('fs');
const S = require('../sim/web/nodesim.js');

const BLK = 512, NBLK = 3200;
const SRV_IP = [192, 168, 1, 11], SRV_MAC = [0x02, 0, 0, 0, 0, 0x11];
let fails = 0;
const check = (what, ok) => { console.log((ok ? 'ok      ' : 'FAILED  ') + what); if (!ok) fails++; };

// an empty disk, as netdrive.py makes it
function blankImage() {
  const img = Buffer.alloc(BLK * NBLK);
  const ents = Buffer.alloc(256);
  for (let i = 0; i < 16; i++) { ents.fill('#', i * 16, i * 16 + 14); }
  for (const sec of [1, 2]) {
    const b = 12 * 80 + (sec - 1) * 5;
    Buffer.from([0xA5, 0x12, sec, 1]).copy(img, b * BLK);
    ents.copy(img, (b + 1) * BLK);
  }
  return img;
}
const img = blankImage();
const PORT = process.argv[3];
let printed = '', lastPrintSeq = -1, dropPrint = 0;                  // the real server, if given
const { execFileSync } = require('child_process');
const stats = { arp: 0, read: 0, write: 0, dropped: 0, print: 0 };
let serverUp = true, dropNext = 0;

function ipcs(b, o, n) {
  let s = 0;
  for (let i = 0; i < n; i += 2) s += (b[o + i] << 8) | b[o + i + 1];
  while (s >> 16) s = (s & 0xFFFF) + (s >> 16);
  return s;
}

const m = S.make(process.argv[2]);
const queue = [];
m.eth.onSend = f => {
  const eq = (o, v) => v.every((x, i) => f[o + i] === x);
  if (!serverUp) return;
  if (f[12] === 8 && f[13] === 6 && f[21] === 1 && eq(38, SRV_IP)) {
    stats.arp++;
    const r = Buffer.alloc(42);
    Buffer.from(f.subarray(6, 12)).copy(r, 0); Buffer.from(SRV_MAC).copy(r, 6);
    Buffer.from([8, 6, 0, 1, 8, 0, 6, 4, 0, 2]).copy(r, 12);
    Buffer.from(SRV_MAC).copy(r, 22); Buffer.from(SRV_IP).copy(r, 28);
    Buffer.from(f.subarray(22, 32)).copy(r, 32);
    queue.push(r);
    return;
  }
  if (!(f[12] === 8 && f[13] === 0 && f[23] === 17 && eq(30, SRV_IP) && eq(0, SRV_MAC))) return;
  // a request: check the IP header's checksum and the UDP ports
  if (ipcs(f, 14, 20) !== 0xFFFF) { console.log('  bad IP checksum from the SBC'); fails++; return; }
  if (!(f[34] === 0x19 && f[35] === 0x66 && f[36] === 0x19 && f[37] === 0x66)) return;
  const p = f.subarray(42);
  if (p[0] !== 0x4E || (p[1] !== 0x44 && p[1] !== 0x50)) return;
  if (dropNext > 0) { dropNext--; stats.dropped++; return; }        // a lost packet
  const op = p[2], seq = p[3], blk = (p[4] << 8) | p[5];
  const ulen = (f[38] << 8) | f[39];                 // (the request's own length)
  let pay;
  if (p[1] === 0x50) {                                // "NP": printing
    if (dropPrint > 0) { dropPrint--; stats.dropped++; return; }
    if (PORT) {
      const ans = execFileSync('python3', [__dirname + '/udpq.py', PORT,
        Buffer.from(p.subarray(0, ulen - 8)).toString('hex')]).toString().trim();
      if (!ans) return;
      pay = Buffer.from(ans, 'hex');
    } else {
      pay = Buffer.from([0x4E, 0x50, 0x83, seq, 0, 0, 0]);
    }
    if (op === 3 && seq !== lastPrintSeq) { printed += Buffer.from(p.subarray(6, ulen - 8)).toString('latin1'); stats.print++; }
    lastPrintSeq = seq;
  } else if (PORT) {
    const ans = execFileSync('python3', [__dirname + '/udpq.py', PORT,
      Buffer.from(p.subarray(0, ulen - 8)).toString('hex')]).toString().trim();
    if (!ans) return;
    pay = Buffer.from(ans, 'hex');
    if (op === 1) stats.read++; else stats.write++;
    if (op === 2) Buffer.from(p.subarray(6, 6 + BLK)).copy(img, blk * BLK);   // (for the checks)
  } else {
    let data = Buffer.alloc(0), st = 0;
    if (blk >= NBLK) st = 1;
    else if (op === 1) { data = img.subarray(blk * BLK, (blk + 1) * BLK); stats.read++; }
    else { Buffer.from(p.subarray(6, 6 + BLK)).copy(img, blk * BLK); stats.write++; }
    pay = Buffer.concat([Buffer.from([0x4E, 0x44, op | 0x80, seq, blk >> 8, blk & 255, st]), data]);
  }
  const r = Buffer.alloc(42 + pay.length);
  Buffer.from(f.subarray(6, 12)).copy(r, 0); Buffer.from(SRV_MAC).copy(r, 6);
  r[12] = 8; r[13] = 0;
  const iplen = 28 + pay.length;
  Buffer.from([0x45, 0, iplen >> 8, iplen & 255, 0, 0, 0x40, 0, 64, 17, 0, 0]).copy(r, 14);
  Buffer.from(SRV_IP).copy(r, 26); Buffer.from(f.subarray(26, 30)).copy(r, 30);
  const c = 0xFFFF - ipcs(r, 14, 20); r[24] = c >> 8; r[25] = c & 255;
  Buffer.from([0x19, 0x66, 0x19, 0x66, (8 + pay.length) >> 8, (8 + pay.length) & 255, 0, 0]).copy(r, 34);
  pay.copy(r, 42);
  queue.push(r);
};
// deliver answers between CPU steps (as a real network would)
const run0 = m.run.bind(m);
m.run = n => {
  let left = n;
  while (left > 0) {
    const k = Math.min(left, 2000);
    run0(k);
    left -= k;
    while (queue.length && m.eth.rxq.length < 2) m.eth.receive(queue.shift());
  }
};

const out = () => m.term.text();
const last = n => out().split('\n').filter(l => l.trim()).slice(-n).join('\n');
const cmd = s => S.type(m, s + '\r');

// ---- start-up: the settings
S.idle(m);
const ram = a => m.ram[a];
check('the hardware IP address is 192.168.1.50 (from ;IP)', m.eth.ip.join('.') === '192.168.1.50');
check('  ...and the MAC ends with 50', m.eth.mac[5] === 50);
check('the server is 192.168.1.11 (from ;SERVER)', [0, 1, 2, 3].every(i => ram(0x3550 + i) === SRV_IP[i]));
check('drive P is the network drive (from ;drive p)', ram(0x3573) === 16 && (ram(0x3574) & 0x80));
check('the menu does not show the setting lines', !/;IP|;SERVER|;drive/.test(out()));
check('the menu is shown', /Choose/.test(out()));

// ---- the network drive
S.type(m, 'D');
cmd('SE P');
cmd('DI');
check('DI on P: an empty directory, read over the network', stats.arp === 1 && stats.read > 0 && !/ERR/.test(last(4)));
console.log('   ' + last(3).replace(/\n/g, '\n   '));
cmd('SE A');
cmd('BA');                       // (BASIC comes from drive A)
cmd('DISK!"SE P"');
cmd('10 PRINT "HELLO FROM THE NETWORK"');
cmd('20 FOR I=1 TO 3:PRINT I*I:NEXT');
cmd('DISK!"PU NETTEST.BAS"');
check('PU NETTEST.BAS on P: written over the network', stats.write > 0 && !/ERR/.test(last(3)));
cmd('NEW');
cmd('DISK!"LO NETTEST.BAS"');
cmd('RUN');
check('LO and RUN it back', /HELLO FROM THE NETWORK/.test(last(6)) && / 9/.test(last(3)));
cmd('EXIT');
cmd('SE P');
cmd('DI');
check('DI shows NETTEST.BAS', /NETTEST\.BAS/.test(last(8)));

// the image now holds the file: its directory entry, as netdrive.py sees it
const dir = Buffer.concat([12 * 80 + 1, 12 * 80 + 6].map(b => img.subarray(b * BLK, b * BLK + 256)));
check('the image\'s directory has NETTEST.BAS', dir.includes(Buffer.from('NETTEST.BAS')));

// ---- a lost packet: tried again
dropNext = 2;
const r0 = stats.read;
cmd('DI');
check('two lost packets: tried again, DI still works', stats.dropped === 2 && stats.read > r0 &&
  /NETTEST\.BAS/.test(last(8)) && !/ERR/.test(last(8)));

// ---- the server gone: a disk error, not a hang
serverUp = false;
cmd('DI');
check('server gone: DI gives an error and the prompt comes back', /ERR/.test(last(4)) && /P\*/.test(last(2).replace(/\x1b\[[0-9;]*m/g, '')));
console.log('   ' + last(2).replace(/\x1b\[[0-9;]*m/g, '').replace(/\n/g, '\n   '));
serverUp = true;
cmd('DI');
check('server back: works again', /NETTEST\.BAS/.test(last(8)));

// ---- CO: copy a track from the SD card (drive C) to the network drive
const w0 = stats.write;
cmd('CO C P 20'); S.type(m, 'Y');
cmd('SE P');
cmd('DI');
const t20 = (() => { const b = img.subarray(20 * 80 * BLK, 21 * 80 * BLK); return b.some(x => x); })();
check('CO C P 20: a track copied onto the network drive', stats.write > w0 && t20 && !/ERR/.test(last(12)));

// ---- the SD drives are unaffected
cmd('SE A');
cmd('DI');
check('drive A (the SD card) still works', /MENU/.test(last(30)));

// ---- MO P R gives the RAM disk back (no longer the network drive)
cmd('MO P R');
check('MO P R: P is the RAM disk again (the network drive is off)', ram(0x3573) === 16 && !(ram(0x3574) & 0x80));
cmd('MN');
S.idle(m);
S.type(m, 'D');
S.idle(m);
check('MN: the menu again, the settings not taken again (P stays the RAM disk)', /Choose/.test(out()) && !(ram(0x3574) & 0x80));

// ---- a reset (F10): the settings again, P the network drive again
m.reset();
S.idle(m);
check('after a reset: P is the network drive again', ram(0x3573) === 16 && (ram(0x3574) & 0x80));

// ---- machine code on the network drive: MS saves it, MR loads and runs it
// (ML/MR keep their working bytes at $3540-$354F: nothing of ours may be there)
S.idle(m);
S.type(m, 'D');
cmd('SE C');
cmd('ML WP65.APP');
cmd('SE P');
cmd('MS 3B00 6FFF WP65.APP');
cmd('DI');
check('MS saves a program on the network drive', /WP65\.APP/.test(last(10)) && !/ERR/.test(last(10)));
cmd('MR WP65.APP');
for (let i = 0; i < 10 && !/WP65 - \^J for help/.test(out()); i++) { m.run(2e6); S.idle(m); }
check('MR runs it from the network drive', /WP65 - \^J for help/.test(out()) && m.ram[0x3546] === 0 && m.ram[0x3547] === 0x3B);
S.type(m, '\x0bQ');
S.idle(m);
cmd('SE A');
cmd('MN');

// ---- printing: output device #4 goes to the server ("NP"), a line at a time
S.idle(m);
S.type(m, 'D');
cmd('BA');
cmd('PRINT #4,"HELLO PRINTER"');
check('BASIC PRINT #4 prints over the network', printed.includes('HELLO PRINTER\r\n'));
check('  ...and not on the screen', !/^HELLO PRINTER/m.test(out()));
cmd('10 PRINT "LINE ONE"');
cmd('20 FOR I=1 TO 2:PRINT I:NEXT');
printed = '';
cmd('LIST #4');
check('LIST #4 prints the program', /10 PRINT "LINE ONE"/.test(printed) && /20 FOR I=1 TO 2/.test(printed));
console.log('   printed: ' + JSON.stringify(printed));
cmd('EXIT');
printed = '';
cmd('IO ,09');
cmd('DI');
cmd('IO ,01');
check('IO ,09 at the DOS prompt: the screen and the printer', /DIRECTORY/.test(printed) && /DIRECTORY/.test(last(24)));
// a lost print packet is sent again, and not printed twice
S.type(m, 'BA\r');
printed = ''; dropPrint = 1;
cmd('PRINT #4,"ONCE"');
check('a lost print packet: sent again, printed once', printed === 'ONCE\r\n');
// no answer at all: dropped, and printing stays off without holding BASIC up
printed = ''; dropPrint = 99;
cmd('PRINT #4,"LOST"');
const c0 = m.cpu.cycles || 0;
cmd('PRINT #4,"ALSO LOST":PRINT "STILL HERE"');
check('no server: printing is dropped and BASIC goes on', printed === '' && /STILL HERE/.test(last(4)));
dropPrint = 0;
cmd('EXIT');
cmd('SE P');
cmd('DI');
cmd('SE A');
cmd('BA');
cmd('PRINT #4,"BACK AGAIN"');
check('after the network drive works again, printing is back', printed === 'BACK AGAIN\r\n');

// ---- WP65: ^KP N prints the document on the network printer
if (process.env.WP65_HEX) {
  cmd('EXIT');
  cmd('SE A');
  cmd('HL');
  S.type(m, fs.readFileSync(process.env.WP65_HEX, 'latin1').replace(/\r\n/g, '\n').replace(/\n/g, '\r'));
  m.run(3e6);
  S.idle(m);
  cmd('GO 3B00');
  S.idle(m);
  S.type(m, 'Dear Sir, this letter was printed on the network printer by WP65 on the SBC65.\r');
  S.type(m, 'Second paragraph.\r');
  printed = '';
  S.type(m, '\x0bP');
  S.type(m, 'N');
  for (let i = 0; i < 40 && !/Second paragraph[\s\S]*- 1 -/.test(printed); i++) m.run(1e6);   // (WP65 looks for ESC as it prints)
  S.idle(m);
  const pl = printed.split('\r\n');
  check('WP65 ^KP N: the document on the network printer', /Dear Sir, this letter/.test(printed) && /Second paragraph\./.test(printed));
  const first = pl.findIndex(l => l.trim());
  check('  ...a whole page of 66 lines, left margin 5', pl.length - 1 === 66 && /^     Dear Sir/.test(pl[first]));
  console.log('   lines: ' + (pl.length - 1) + ', text from line ' + (first + 1) + ':');
  check('  ...and nothing of it on the screen', !/^\s+Dear Sir/m.test(out().split('Printing')[1] || ''));
  console.log('   ' + pl.slice(first, first + 3).map(JSON.stringify).join('\n   ') + '\n   ... ' + JSON.stringify(pl.slice(-4)));
}

console.log(`(ARP ${stats.arp}, reads ${stats.read}, writes ${stats.write}, dropped ${stats.dropped}, print packets ${stats.print})`);
console.log(fails ? `${fails} FAILED` : 'ALL NETWORK DRIVE TESTS PASSED');
fs.writeFileSync('/tmp/netdrive_test.img', img);
process.exit(fails ? 1 : 0);

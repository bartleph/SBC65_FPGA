// test_net.js - runs NET65 on the web simulator's machine (node) and plays
// the other machines on the network. Checks:
//   - the link report over MDIO
//   - ARP: answers "who has 192.168.0.65?", ignores other addresses
//   - ping: answers an echo request (checksums checked here, separately),
//     odd-length data, and says who pinged it
//   - P: pings the pretend PC at 192.168.0.1 (ARP first, then 4 echoes)
// Usage: node test_net.js   (after building NET.BIN)
'use strict';
const fs = require('fs');
global.CPU65C02 = require('../sim/web/cpu.js').CPU65C02;
global.Terminal = require('../sim/web/term.js').Terminal;
const { SBCMachine, EthPort } = require('../sim/web/machine.js');

const rom = fs.readFileSync(__dirname + '/../rom/ROM_FPGA48.bin');
const m = new SBCMachine(rom);
const bin = fs.readFileSync(__dirname + '/NET.BIN');
m.ram.set(bin, 0x3B00);
// a return address to a STP so Q ends the run
m.ram[0x0300] = 0xDB;                       // STP
m.cpu.pc = 0x3B00;
m.cpu.sp = 0xFD;
m.ram[0x01FE] = 0xFF; m.ram[0x01FF] = 0x02;  // RTS -> $0300
m.cpu.sp = 0xFD;

let out = '';
m.onOutput = c => { out += String.fromCharCode(c); };
let sent = [];
m.eth.onSend = f => sent.push(f);

let fails = 0;
const check = (what, ok) => { console.log((ok ? 'ok      ' : 'FAILED  ') + what); if (!ok) fails++; };
const run = (n = 3e6) => m.run(n);
const type = s => { for (const ch of s) { m.key(ch.charCodeAt(0)); run(3e5); } };

// independent checksum (32-bit sum, folded)
function csum(b, o, n) {
  let s = 0;
  for (let i = 0; i < n; i++) s += (i & 1) ? b[o + i] : b[o + i] << 8;
  while (s >> 16) s = (s & 0xFFFF) + (s >> 16);
  return s;                                  // 0xFFFF when the data includes a correct checksum
}
const ME = [192, 168, 0, 65];
const MYMAC = [2, 0x65, 2, 0, 0, 65];
const PC_MAC = [0x00, 0x11, 0x22, 0x33, 0x44, 0x55];
const PC_IP = [192, 168, 0, 10];

function arpReq(target) {
  const f = new Uint8Array(42);
  f.fill(0xFF, 0, 6); f.set(PC_MAC, 6); f.set([8, 6, 0, 1, 8, 0, 6, 4, 0, 1], 12);
  f.set(PC_MAC, 22); f.set(PC_IP, 28); f.set(target, 38);
  return f;
}
function echoReq(dlen, seq) {
  const len = 14 + 20 + 8 + dlen;
  const f = new Uint8Array(len);
  f.set(MYMAC, 0); f.set(PC_MAC, 6); f.set([8, 0], 12);
  f.set([0x45, 0, (len - 14) >> 8, (len - 14) & 255, 0x12, 0x34, 0x40, 0, 128, 1, 0, 0], 14);
  f.set(PC_IP, 26); f.set(ME, 30);
  f.set([8, 0, 0, 0, 0xAB, 0xCD, 0, seq], 34);
  for (let i = 0; i < dlen; i++) f[42 + i] = (i * 13 + 7) & 255;
  let c = 0xFFFF - csum(f, 14, 20); f[24] = c >> 8; f[25] = c & 255;
  c = 0xFFFF - csum(f, 34, len - 34); f[36] = c >> 8; f[37] = c & 255;
  return f;
}

// start: it asks for the address; give 192.168.0.65 (RETURN takes the default)
run(5e6);
check('title and address question', /NET65/.test(out) && /RETURN = 192\.168\.0\.65\)/.test(out));
out = '';
type('\r');
run(5e6);
check('shows IP and MAC', /IP ADDRESS 192\.168\.0\.65, MAC ADDRESS 02:65:02:00:00:41/.test(out));
check('MAC register set from the IP', m.eth.mac[5] === 65);
check('default address taken from the hardware', m.eth.ip.join('.') === '192.168.0.65');
check('link report', /PHY 1: LINK UP, 100 MBIT\/S FULL DUPLEX/.test(out));
check('menu', /P PING/.test(out));

// ARP for us
sent = []; out = '';
m.eth.receive(arpReq(ME)); run(2e6);
check('ARP: one answer', sent.length === 1);
if (sent.length) {
  const r = sent[0];
  check('ARP answer: to the asker, from us', PC_MAC.every((x, i) => r[i] === x) && MYMAC.every((x, i) => r[6 + i] === x));
  check('ARP answer: op 2, our MAC and IP, their MAC and IP',
    r[21] === 2 && MYMAC.every((x, i) => r[22 + i] === x) && ME.every((x, i) => r[28 + i] === x) &&
    PC_MAC.every((x, i) => r[32 + i] === x) && PC_IP.every((x, i) => r[38 + i] === x));
}
sent = [];
m.eth.receive(arpReq([192, 168, 0, 66])); run(2e6);
check('ARP for another address: no answer', sent.length === 0);

// ping, several data lengths (56 is the usual; 1 and 1000 for odd / long)
for (const [dlen, seq] of [[56, 1], [1, 2], [1000, 3], [1472, 4]]) {
  sent = []; out = '';
  const q = echoReq(dlen, seq);
  m.eth.receive(q); run(4e6);
  const ok = sent.length === 1;
  check(`ping ${dlen} bytes: one reply`, ok);
  if (!ok) continue;
  const r = sent[0];
  const len = 14 + 28 + dlen;
  check(`  ...length ${Math.max(len, 60)}`, r.length === Math.max(len, 60));
  check('  ...addresses swapped',
    PC_MAC.every((x, i) => r[i] === x) && MYMAC.every((x, i) => r[6 + i] === x) &&
    ME.every((x, i) => r[26 + i] === x) && PC_IP.every((x, i) => r[30 + i] === x));
  check('  ...IP checksum good', csum(r, 14, 20) === 0xFFFF);
  check('  ...ICMP type 0, checksum good', r[34] === 0 && csum(r, 34, len - 34) === 0xFFFF);
  check('  ...id, sequence and data the same', r[38] === 0xAB && r[39] === 0xCD && r[41] === seq &&
    q.subarray(42).every((x, i) => r[42 + i] === x));
  check('  ...says who', /PINGED BY 192\.168\.0\.10/.test(out));
}
// a broken checksum is still answered by real hosts' rules? we answer it
// (no check), but a ping to someone else's IP is not
sent = [];
const other = echoReq(56, 9); other.set([192, 168, 0, 99], 30);
m.eth.receive(other); run(2e6);
check('ping for another IP: ignored', sent.length === 0);

// P: ping the pretend PC
m.eth.host();
const hostSend = m.eth.onSend;
const seen = [];
m.eth.onSend = f => { seen.push(f); hostSend(f); };
// node's setTimeout would deliver after the run: deliver at once instead
const realRecv = m.eth.receive;
global.setTimeout = (fn) => fn();
out = '';
type('P');
run(2e6);
type('192.168.0.1\r');
for (let i = 0; i < 20; i++) run(5e6);
check('P: ARP request first', seen.length > 0 && seen[0][12] === 8 && seen[0][13] === 6 && seen[0][21] === 1);
const replies = (out.match(/REPLY FROM 192\.168\.0\.1, NUMBER \d/g) || []);
check('P: 4 replies', replies.length === 4);
const echoes = seen.filter(f => f[12] === 8 && f[13] === 0);
check('P: echo requests have good checksums', echoes.length === 4 &&
  echoes.every(f => csum(f, 14, 20) === 0xFFFF && csum(f, 34, 40) === 0xFFFF));

// P to nobody: no ARP answer
out = '';
type('P');
run(2e6);
type('192.168.0.77\r');
for (let i = 0; i < 30; i++) run(5e6);
check('P to nobody: says so', /NO ANSWER/.test(out));

// I: bad address, then a good one
out = '';
type('I'); run(2e6);
type('300.1.1.1\r'); run(3e6);
check('I: 300.1.1.1 refused', /FOUR NUMBERS/.test(out));
type('10.0.0.5\r'); run(3e6);
check('I: 10.0.0.5 taken', /IP ADDRESS 10\.0\.0\.5, MAC ADDRESS 02:65:02:00:00:05/.test(out));
check('I: the hardware has the new address (for telnet)', m.eth.ip.join('.') === '10.0.0.5');
check('while running: frames to the CPU, it answers ARP and ping', m.eth.cpuRx === 1 && m.eth.cpuArp === 1);

// Q
type('Q'); run(2e6);
check('Q returns', m.cpu.stopped && m.cpu.pc >= 0x0300 && m.cpu.pc <= 0x0302);
check('Q: the hardware answers again', m.eth.cpuRx === 0 && m.eth.cpuArp === 0);

console.log(fails ? `${fails} FAILED` : 'ALL NET65 TESTS PASSED');
process.exit(fails ? 1 : 0);

// Node harness: the web simulator's machine, for tests and for building the card
const fs = require('fs');
global.CPU65C02 = require('./cpu.js').CPU65C02;
global.Terminal = require('./term.js').Terminal;
const { SBCMachine, CARD } = require('./machine.js');
function make(cardFile) {
  const rom = fs.readFileSync(__dirname + '/../../rom/ROM_FPGA48.bin');
  const m = new SBCMachine(rom);
  if (cardFile) loadImg(m, fs.readFileSync(cardFile));
  m.reset(true);
  return m;
}
function loadImg(m, buf) {
  m.sd.blocks.clear();
  for (let b = 0; b * 512 < buf.length; b++) {
    const d = buf.subarray(b * 512, b * 512 + 512);
    if (d.some(x => x)) m.sd.blocks.set(b, new Uint8Array(d));
  }
}
function saveImg(m) {
  let max = 0; for (const k of m.sd.blocks.keys()) max = Math.max(max, k);
  const out = Buffer.alloc((max + 1) * 512);
  for (const [k, v] of m.sd.blocks) out.set(v, k * 512);
  return out;
}
// run until the machine waits for a key (or the cycle limit)
function idle(m, max = 400e6) {
  let n = 0;
  m.starve = 0;
  while (n < max) { m.run(20000); n += 20000; if (m.waitingForKey() && m.rx.length === 0) return 'idle'; if (m.cpu.stopped) return 'stop'; }
  return 'timeout';
}
function type(m, s, max) { let r; for (const ch of s) { m.key(ch.charCodeAt(0)); r = idle(m, max); } return r; }
module.exports = { make, loadImg, saveImg, idle, type };

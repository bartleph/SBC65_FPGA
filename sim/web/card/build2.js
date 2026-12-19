// step 2: put the programs on the card with the DOS itself (HL + MS), type in
// DIRED.BAS, compile the CAVE adventure
const fs = require('fs');
const S = require('../nodesim.js');
const R = __dirname + '/../../../';
const DIRED = process.env.DIRED_BAS;   // optional: a newer DIRED.BAS to type in
const m = S.make(__dirname + '/step1.img');
const log = s => process.stdout.write(s + '\n');
const last = n => m.term.text().split('\n').slice(-n).join('\n');
S.idle(m);
log(last(16));
S.type(m, 'D');
function cmd(s) { const r = S.type(m, s + '\r'); return r; }
function hl(file) {
  cmd('HL');
  const txt = fs.readFileSync(file, 'latin1').replace(/\r\n/g, '\n').replace(/\n/g, '\r');
  S.type(m, txt);
  m.run(3e6);                 // HL's DRAIN waits for the line to go quiet
  S.idle(m);
  log(last(2));
}
function save(drive, hex, range, name) {
  cmd('SE ' + drive);
  hl(R + hex);
  cmd('MS ' + range + ' ' + name);
  log(last(2));
}
save('C', 'calc65/CALC65.HEX', '4000 6DFF', 'CALC65.APP');
save('C', 'db65/DB65.HEX', '3B00 85FF', 'DB65.APP');
save('C', 'wp65/WP65.HEX', '3B00 6FFF', 'WP65.APP');
save('C', 'games/chess/CHESS.HEX', '3B00 41FF', 'CHESS.APP');
save('C', 'games/invaders/INVADERS.HEX', '4000 49FF', 'INVADERS.MC');
save('E', 'asm65/ASM65.HEX', '3B00 86DF', 'ASM65.APP');
save('E', 'bug65/BUG65.HEX', 'A000 AFFF', 'BUG65');
save('A', 'btools/BTOOLS.HEX', 'B000 BDFF', 'BTOOLS');
save('A', 'net65/NET65.HEX', '3B00 45FF', 'NET65');
save('F', 'adv65/ADV65.HEX', '3B00 6FFF', 'ADV65');
// DIRED.BAS: make a 5-track file, then type the program into BASIC and PU it
if (DIRED) {
cmd('SE A');
cmd('MS 3A79 6278 DIRED.BAS');
cmd('BA');
cmd('NEW');
for (const line of fs.readFileSync(DIRED, 'latin1').split(/\r?\n/)) if (line.trim()) cmd(line);
cmd('DISK!"PU DIRED.BAS"');
log(last(3));
cmd('EXIT');
}
// GRDEMO.BAS (the 10CL025 graphics): a 1-track file, typed in and PU'd
{
cmd('SE A');
cmd('MS 3A79 4278 GRDEMO.BAS');
cmd('BA');
cmd('NEW');
for (const line of fs.readFileSync(__dirname + '/../../../basic/GRDEMO.BAS', 'latin1').split(/\r?\n/)) if (line.trim()) cmd(line);
cmd('DISK!"PU GRDEMO.BAS"');
log(last(3));
cmd('EXIT');
}
cmd('DI A'); log(last(16));
for (const d of 'CEF') { cmd('DI ' + d); log(last(12)); }
fs.writeFileSync(__dirname + '/step2.img', S.saveImg(m));

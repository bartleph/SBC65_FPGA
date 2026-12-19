// mkcard.js - the card image for tb_c25_net.vhd: the web simulator's card
// (sim/web/card/card.img) with NET65 loaded by HL and saved by MS on drive A.
// Usage: node mkcard.js out.img
'use strict';
const fs = require('fs');
const S = require('../sim/web/nodesim.js');
const m = S.make(__dirname + '/../sim/web/card/card.img');
S.idle(m);
S.type(m, 'D');
const cmd = s => S.type(m, s + '\r');
cmd('SE A');
cmd('HL');
S.type(m, fs.readFileSync(__dirname + '/NET65.HEX', 'latin1').replace(/\r\n/g, '\n').replace(/\n/g, '\r'));
m.run(3e6);
S.idle(m);
cmd('MS 3B00 45FF NET65');
fs.writeFileSync(process.argv[2], S.saveImg(m));
console.log(m.term.text().split('\n').slice(-4).join('\n'));

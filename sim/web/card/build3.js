// step 3: compile the CAVE adventure and save it as CAVEGAME on drive F
const fs = require('fs');
const S = require('../nodesim.js');
const m = S.make(__dirname + '/step2.img');
S.idle(m);
S.type(m, '8'); S.type(m, 'C'); S.type(m, 'CAVE\r'); S.type(m, 'S'); S.type(m, 'CAVEGAME\r'); S.type(m, 'Q');
S.idle(m); S.type(m, 'D'); S.type(m, 'DI F\r');
console.log(m.term.text().split('\n').slice(-9).join('\n'));
fs.writeFileSync(__dirname + '/card.img', S.saveImg(m));

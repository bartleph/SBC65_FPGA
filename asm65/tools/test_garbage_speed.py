import random, re
from asmt import *
from emu import DB
for seed in (1,2,3):
    random.seed(seed)
    c=DB(binf='../ASM.BIN',lbl='../ASM.lbl')
    for a in list(range(0x30,0xB0))+list(range(0x200,0x1300))+list(range(0x85E0,0xC000)): c.mem[a]=random.randrange(256)
    c.run(); print(seed, msg(c))
# speed: cycles to assemble the 4-part Invaders
src=[re.sub(r'^\s*\d+ ','',l.rstrip('\n')) for l in open('../../games/invaders/INVADERS.ASM')]
c=mk(); n=len(src); q=(n+3)//4; tr=20
for i in range(4):
    part=src[i*q:(i+1)*q]; img,nt=as_image(part); putfile(c,'INV%d'%(i+1),part,start=tr); tr+=nt
putfile(c,'INVMAIN',['        .INCLUDE INV%d'%(i+1) for i in range(4)],start=tr)
load(c,'INVMAIN')
c0=c.cpu.processorCycles; asm(c,'L'); 
while 'PRESS A KEY' not in c.text(): c.keys(b' ')
print('listing cycles', c.cpu.processorCycles-c0)
c.keys(b' ')
c0=c.cpu.processorCycles; asm(c,'D'); c.keys(b'X\r'); print(msg(c)); print('disk cycles', c.cpu.processorCycles-c0, 'disk ops', len(c.dos))

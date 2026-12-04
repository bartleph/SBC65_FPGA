import re, collections
from asmt import *
lab=sorted((int(l.split()[1],16),l.split()[2].lstrip('.')) for l in open('../ASM.lbl') if not l.split()[2].startswith('.@') and not l.split()[2].startswith('.:') and not l.split()[2].startswith('.__'))
import bisect
addrs=[a for a,_ in lab]
def where(pc):
    i=bisect.bisect_right(addrs,pc)-1
    return lab[i][1] if i>=0 else '?'
src=[re.sub(r'^\s*\d+ ','',l.rstrip('\n')) for l in open('../../games/invaders/INVADERS.ASM')]
c=mk(); n=len(src); q=(n+3)//4; tr=20
for i in range(4):
    part=src[i*q:(i+1)*q]; img,nt=as_image(part); putfile(c,'INV%d'%(i+1),part,start=tr); tr+=nt
putfile(c,'INVMAIN',['        .INCLUDE INV%d'%(i+1) for i in range(4)],start=tr)
load(c,'INVMAIN')
cnt=collections.Counter()
c.inq+=list(b'\x0bAD')
c.inq+=list(b'X\r')
cpu=c.cpu
for i in range(30_000_000):
    if c.hook():
        if c.exited: break
        continue
    if not c.inq and c.raw<=cpu.pc<c.raw+16: break
    c0=cpu.processorCycles; pc=cpu.pc; cpu.step(); cnt[where(pc)]+=cpu.processorCycles-c0
tot=sum(cnt.values()); print(tot)
for k,v in cnt.most_common(25): print('%-10s %5.1f%%'%(k,100*v/tot))

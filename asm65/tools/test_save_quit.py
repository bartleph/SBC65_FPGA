import re
from asmt import *
src=[re.sub(r'^\s*\d+ ','',l.rstrip('\n')) for l in open('../../games/invaders/INVADERS.ASM')][:300]
c=mk(); putfile(c,'ORIG',src); load(c,'ORIG'); print(msg(c))
c.keys(b'\x0bS'); c.keys(b'\x15COPY1\r'); print(msg(c)); print(c.dos[-4:])
d=c.disks[1]; e=[x for x in d.dir() if x[1]=='COPY1'][0]; print(e)
img,ntr=as_image(src)
got=b''.join(d.t[(e[2]+k,1)][:2048] for k in range(e[3]-e[2]+1))[:len(img)]
print('saved file', 'same as AS format' if got==img else 'DIFF')
if got!=img:
    for i in range(len(img)):
        if got[i]!=img[i]: print(i,got[i-4:i+8],img[i-4:i+8]); break
# assemble small prog into memory and quit
src2=['        *= $1300','START   LDA #1','LOOP_A  STA $80','LONGNAME99 RTS','@LOC    NOP','ZZ      = $1234']
putfile(c,'SMALL',src2,start=30); load(c,'SMALL'); asm(c,'M'); print(msg(c))
c.keys(b'\x0bX'); print('exited', c.exited)
p=c.mem[0x2F83]|c.mem[0x2F84]<<8; print('symptr %04X'%p)
def dec(w):
    out=''
    for d in (1600,40,1):
        k=w//d; w%=d
        out+=' ' if k==0 else (chr(64+k) if k<27 else chr(48+k-27))
    return out
a=0xBFFA
while a>=p:
    e=c.mem[a:a+6]; print(dec(e[0]|e[1]<<8)+dec(e[2]|e[3]<<8), '%04X'%(e[4]|e[5]<<8)); a-=6
# run again: is the source kept?
c.exited=False; c.cpu.pc=0x2100; c.cpu.sp=0xF0; c.run(); print(msg(c)); c.show()

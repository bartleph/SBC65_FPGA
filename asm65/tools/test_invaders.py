import re
from asmt import *
src=[re.sub(r'^\s*\d+ ','',l.rstrip('\n')) for l in open('../../games/invaders/INVADERS.ASM')]
img,ntr=as_image(src); print('packed source',len(img),'bytes,',ntr,'tracks')
c=mk()
n=len(src); q=(n+3)//4; tr=20
for i in range(4):
    part=src[i*q:(i+1)*q]; img,nt=as_image(part)
    putfile(c,'INV%d'%(i+1),part,start=tr); tr+=nt
putfile(c,'INVMAIN',['; SPACE INVADERS, IN FOUR PARTS']+['        .INCLUDE INV%d'%(i+1) for i in range(4)],start=tr)
load(c,'INVMAIN'); print(msg(c)); print(c.screen.display[22])
asm(c,'D'); c.keys(b'INVCODE\r'); print(msg(c))
print(c.dos[-12:])
# reference: ca65 on the same AS source (t4b.py makes /tmp/inv.bin)
import subprocess; subprocess.run(['python3','inv_ref.py'])
ref={0x4000+i:b for i,b in enumerate(open('/tmp/inv.bin','rb').read())}
lo,hi=min(ref),max(ref); print('ref $%04X-$%04X'%(lo,hi))
d=c.disks[1]; ent=[e for e in d.dir() if e[1]=='INVCODE'][0]; print(ent)
t0=ent[2]; hdr=d.t[(t0,1)]; print(hdr[:9].hex())
data=d.t[(t0,2)][:7*256]
k=1
while (t0+k,1) in d.t and t0+k<=ent[3]: data+=d.t[(t0+k,1)]; k+=1
start=hdr[2]|hdr[3]<<8
bad=[a for a in range(lo,hi+1) if data[a-start]!=ref.get(a,0)]
print('compare', 'same' if not bad else 'DIFF at %s'%[hex(x) for x in bad[:5]])

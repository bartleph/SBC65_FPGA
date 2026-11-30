import sys; sys.path.insert(0,'tools')
from emu import *
def putdoc(c,name,text,start,drive=1):
    body=text.replace('\n','\r').encode()
    L=5+len(body); end=0x3A79+L; nt=(L+2047)//2048
    img=bytes([0x7D,0x3A,end&255,end>>8,nt])+body
    img+=b'\0'*(nt*2048-len(img))
    d=c.disks[drive]
    for k in range(nt): d.t[(start+k,1)]=img[k*2048:(k+1)*2048]
    ents=d.dir(); i=min(set(range(32))-{e[0] for e in ents})
    d.setdir(i,name,start,start+nt-1)
def mk(lines=24):
    c=DB(lines=lines,binf='ADV.BIN',lbl='ADV.lbl')
    return c
if __name__=='__main__':
    c=mk(); c.run(); putdoc(c,'CAVE',open('CAVE.TXT').read(),20)
    c.keys(b'CCAVE\r'); c.show()

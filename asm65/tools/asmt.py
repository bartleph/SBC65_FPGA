"""Test helpers for ASM65 in the py65 emulator: put AS-format source on the
simulated disk, load it, assemble, inspect."""
import sys, os
sys.path.insert(0, os.path.dirname(__file__))
from emu import *
def bcd(n): return (n//10)*16+n%10
def as_image(lines):
    body=bytearray()
    n=10
    for l in lines:
        body+=bytes([n&255,n>>8]); n+=10
        t=l.encode(); i=0
        while i<len(t):
            ch=t[i]; j=i
            while j<len(t) and t[j]==ch: j+=1
            run=j-i
            body.append(ch)
            if run>=3:
                k=run-1
                while k>0:
                    m=min(k,128); body.append(256-m); k-=m
                i=j
            else:
                i+=1
        body.append(13)
    size=len(body)+5; end=0x3279+size; ntr=(size-1)//2048+1
    img=bytes([0x7E,0x32,end&255,end>>8,ntr])+body
    return img, ntr
def putfile(c, name, lines, drive=1, start=20):
    img,ntr=as_image(lines)
    d=c.disks[drive]
    ents=d.dir(); taken={i for i,*_ in ents}; i=min(set(range(32))-taken)
    d.setdir(i,name,start,start+ntr-1)
    for k in range(ntr): d.t[(start+k,1)]=img[k*2048:(k+1)*2048].ljust(2048,b'\0')
def mk():
    c=DB(binf=os.path.join(os.path.dirname(__file__),'..','ASM.BIN'),lbl=os.path.join(os.path.dirname(__file__),'..','ASM.lbl'))
    c.run(); return c
def load(c, name):
    c.keys(b'\x0bL'); c.keys(name.encode()+b'\r')
def asm(c, mode='M'):
    c.keys(b'\x0bA'); c.keys(mode.encode())
def msg(c): return c.screen.display[c.mem[c.lab['NLINES']]-1].rstrip()
def mem(c,a,n): return bytes(c.mem[a:a+n])

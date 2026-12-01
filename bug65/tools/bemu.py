# BUG65 test harness: py65 with the real ROM, an ACIA and a VT100 screen
import sys, pyte, re
from py65.devices.mpu65c02 import MPU
from py65.memory import ObservableMemory
ROM='/tmp/R3.bin'
def labels(f):
    d={}
    for l in open(f):
        p=l.split()
        if len(p)==3 and p[0]=='al': d[p[2].lstrip('.')]=int(p[1],16)
    return d
class M:
    def __init__(s,cols=80):
        s.mem=ObservableMemory()
        rom=open(ROM,'rb').read()
        for a in range(0xC100,0x10000): s.mem[a]=rom[a-0x8000]
        bug=open('BUG.BIN','rb').read()
        for i,b in enumerate(bug): s.mem[0xA000+i]=b
        s.lab=labels('BUG.lbl')
        s.kq=[]; s.out=[]
        s.scr=pyte.Screen(cols,24); s.st=pyte.Stream(s.scr)
        s.mem.subscribe_to_read([0xC080],lambda a: (1 if s.kq else 0)|2)
        s.mem.subscribe_to_read([0xC081],lambda a: s.kq.pop(0) if s.kq else 0)
        def w(a,v): s.out.append(chr(v)); s.st.feed(chr(v))
        s.mem.subscribe_to_write([0xC081],w)
        s.c=MPU(memory=s.mem)
        s.polls=0
    def start(s,sp=0x28):
        # like MR: JSR $A000 from $0400, where a $DB (STP) marks the return
        s.mem[0x400]=0x20; s.mem[0x401]=0x00; s.mem[0x402]=0xA0; s.mem[0x403]=0xDB
        s.c.sp=sp; s.c.pc=0x400
        return s.run()
    def run(s,n=3000000):
        c=s.c; idle=0
        for i in range(n):
            if s.mem[c.pc]==0xDB and c.pc==0x403: return 'quit'
            if c.pc==s.lab.get('KEY',-1) and not s.kq:
                return 'key'
            c.step()
        return 'timeout'
    def keys(s,t):
        s.kq+=list(t.encode() if isinstance(t,str) else t); return s.run()
    def screen(s):
        return '\n'.join(l.rstrip() for l in s.scr.display)
def pack(name):
    def code(ch):
        if ch==' ': return 0
        if ch.isalpha(): return ord(ch)-64
        return ord(ch)-48+27
    n=(name+'      ')[:6]
    w=[]
    for k in (0,3):
        v=0
        for ch in n[k:k+3]: v=v*40+code(ch)
        w.append(v)
    return w
def symtab(m,syms):
    a=0xBFFA
    for name,val in syms:
        w=pack(name)
        for i,b in enumerate([w[0]&255,w[0]>>8,w[1]&255,w[1]>>8,val&255,val>>8]): m.mem[a+i]=b
        low=a; a-=6
    m.mem[0x2F83]=low&255; m.mem[0x2F84]=low>>8

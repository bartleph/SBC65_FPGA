# py65 harness: CHESS.BIN at $3B00 called with JSR from $0200, ACIA at $C080
import sys, pyte
from py65.devices.mpu65c02 import MPU
from py65.memory import ObservableMemory
class Chess:
    def __init__(s, binf='CHESS.BIN', lbl='CHESS.lbl'):
        s.lab={}
        for l in open(lbl):
            p=l.split(); s.lab[p[2].lstrip('.')]=int(p[1],16)
        s.mem=ObservableMemory(); s.keys=[]; s.out=bytearray()
        s.mem.subscribe_to_read([0xC080], lambda a: (1 if s.keys else 0)|2)
        s.mem.subscribe_to_read([0xC081], lambda a: s.keys.pop(0) if s.keys else 0)
        s.mem.subscribe_to_write([0xC081], lambda a,v: s.out.append(v))
        b=open(binf,'rb').read()
        for i,v in enumerate(b): s.mem[0x3B00+i]=v
        for a in range(0x50,0x100): s.mem[a]=a^0x5A        # "DOS" zero page pattern
        s.mem[0x200:0x204]=[0x20,0x00,0x3B,0xDB]          # JSR $3B00 ; STP
        s.c=MPU(memory=s.mem); s.c.pc=0x200; s.c.sp=0xE0
        s.scr=pyte.Screen(80,40); s.st=pyte.ByteStream(s.scr)
        s.maxsp=0; s.minsp=0xFF; s.minsp2=0xFF
    def run(s, maxc=200_000_000):
        n=0
        while n<maxc:
            if s.c.pc==0x203: return 'exit'
            if not s.keys and s.c.pc==s.lab['INC1']: return 'key'
            s.c.step(); n+=1
            if s.c.sp<s.minsp and s.c.sp>0x80: s.minsp=s.c.sp
            sp2=s.mem[0xB2]
            if 0x40<sp2<s.minsp2: s.minsp2=sp2
        return 'timeout'
    def send(s, t):
        s.keys+=list(t.encode()); r=s.run(); s.flush(); return r
    def flush(s):
        s.st.feed(bytes(s.out)); s.out.clear()
    def screen(s): return '\n'.join(l.rstrip() for l in s.scr.display).rstrip()

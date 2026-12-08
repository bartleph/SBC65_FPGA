# BTOOLS test harness: py65 running the real ROM and OS-65D's 9-digit
# BASIC, with the console ACIA and the RAM disk.  BASIC itself is not in
# this repository: it is read from an SD card image holding an OS-65D
# disk in slot 0 (tracks 1-13 are copied to the RAM disk, then BA).
#   BTOOLS_CARD=/path/card.img   (default ../../sim/work/card.img)
import os, pickle, pyte
from py65.devices.mpu65c02 import MPU
from py65.memory import ObservableMemory
HERE=os.path.dirname(os.path.abspath(__file__))
ROM=os.path.join(HERE,'../../rom/ROM_FPGA48.bin')
CARD=os.environ.get('BTOOLS_CARD',os.path.join(HERE,'../../sim/work/card.img'))
SNAP='/tmp/btools_basic.snap'
ACIN=0xE27E
class M:
    def __init__(s):
        s.mem=ObservableMemory()
        rom=open(ROM,'rb').read()
        for a in range(0xC100,0x10000): s.mem[a]=rom[a-0x8000]
        s.kq=[]; s.out=[]
        s.scr=pyte.Screen(80,32); s.st=pyte.Stream(s.scr)
        # a key only shows while the ROM is waiting for one
        s.mem.subscribe_to_read([0xC080],lambda a: (1 if s.kq and ACIN<=s.c.pc<=ACIN+8 else 0)|2)
        s.mem.subscribe_to_read([0xC081],lambda a: s.kq.pop(0) if s.kq else 0)
        def w(a,v): s.out.append(chr(v)); s.st.feed(chr(v))
        s.mem.subscribe_to_write([0xC081],w)
        s.rd=bytearray(65536); s.ra=0
        def wlo(a,v): s.ra=(s.ra&0xFF00)|v
        def whi(a,v): s.ra=(s.ra&0x00FF)|(v<<8)
        def rdat(a):
            v=s.rd[s.ra]; s.ra=(s.ra+1)&0xFFFF; return v
        def wdat(a,v):
            s.rd[s.ra]=v; s.ra=(s.ra+1)&0xFFFF
        s.mem.subscribe_to_write([0xC0C0],wlo); s.mem.subscribe_to_write([0xC0C1],whi)
        s.mem.subscribe_to_read([0xC0C2],rdat); s.mem.subscribe_to_write([0xC0C2],wdat)
        s.c=MPU(memory=s.mem)
        s.c.pc=s.mem[0xFFFC]|s.mem[0xFFFD]<<8
    def run(s,n=20_000_000):
        c=s.c
        for i in range(n):
            if c.pc==ACIN and not s.kq: return 'idle'
            c.step()
        return 'timeout'
    def keys(s,t): s.kq+=list(t.encode()); return s.run()
    def cmd(s,t): return s.keys(t+'\r')
    def text(s): return ''.join(s.out).replace('\r','')
def sector(d,t,s):
    b=2048+t*80+(s-1)*5; info=d[b*512:b*512+4]
    if info[0]!=0xA5: return None
    return d[(b+1)*512:(b+5)*512][:info[3]*256]
def boot_basic():
    d=open(CARD,'rb').read()
    m=M(); m.run()
    for i,v in enumerate(sector(d,6,3)): m.mem[i]=v   # what the boot reads
    m.cmd('MO A R'); m.cmd('SE A')
    for t in range(1,14):
        m.cmd('IN %02d'%t)
        for s in range(1,17):
            x=sector(d,t,s)
            if x is None: continue
            for i,v in enumerate(x): m.mem[0x6000+i]=v
            m.cmd('SA %02d,%X=6000/%X'%(t,s,len(x)//256))
    m.cmd('BA')
    return m
def basic():
    """BASIC at its Ok prompt (saved after the first time, ROM fresh)."""
    if not os.path.exists(SNAP):
        m=boot_basic(); c=m.c
        pickle.dump(([m.mem[i] for i in range(0xC100)],bytes(m.rd),(c.pc,c.a,c.x,c.y,c.sp,c.p)),open(SNAP,'wb'))
    mem,rd,regs=pickle.load(open(SNAP,'rb'))
    m=M()
    for i,v in enumerate(mem): m.mem[i]=v
    m.rd[:]=rd
    c=m.c; c.pc,c.a,c.x,c.y,c.sp,c.p=regs
    return m
def with_btools():
    m=basic()
    b=open(os.path.join(HERE,'../BT.BIN'),'rb').read()
    for i,v in enumerate(b): m.mem[0xB000+i]=v
    m.cmd('!GO B000')
    return m

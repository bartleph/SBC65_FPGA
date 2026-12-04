"""Hold the down arrow: ESC [ B every 33 ms at 19200 baud (a byte every
520 us), into a 1-byte ACIA that loses a byte if the last isn't read in
time.  The text must not change and the cursor must go down each time."""
import sys
from asmt import *
def trial(binf, lbl, seq=b'\x1b[B', n=40, gap=33000, check=None):
    c=DB(binf=binf,lbl=lbl); c.run()
    putfile(c,'LONG',['        LDA #%d'%i for i in range(200)]); load(c,'LONG')
    before=bytes(c.mem[0x8600:0x8600+3000])
    cpu=c.cpu; t0=cpu.processorCycles
    arrivals=[]
    for k in range(n):
        for j,b in enumerate(seq): arrivals.append((t0+k*gap+j*520,b))
    st={'rx':None,'lost':0}
    def tick():
        while arrivals and arrivals[0][0]<=cpu.processorCycles:
            _,b=arrivals.pop(0)
            if st['rx'] is not None: st['lost']+=1
            st['rx']=b
    def rstat(a):
        tick(); return 0x02|(1 if st['rx'] is not None else 0)
    def rdata(a):
        tick(); b=st['rx']; st['rx']=None; return b if b is not None else 0
    c.mem._read_subscribers[0xC080]=[rstat]; c.mem._read_subscribers[0xC081]=[rdata]
    end=t0+n*gap+3000000
    while cpu.processorCycles<end:
        if c.hook(): continue
        cpu.step()
    after=bytes(c.mem[0x8600:0x8600+3000])
    if check: return check(c,before,after,st)
    print('  cursor line', c.mem[c.lab['CURLN']]|c.mem[c.lab['CURLN']+1]<<8, 'of 40 presses;',
          'text', 'unchanged' if before==after else 'CHANGED', '; bytes lost', st['lost'])
if __name__=='__main__':
    print('held down arrow, new ASM65:'); trial('../ASM.BIN','../ASM.lbl')
    if len(sys.argv)>1:
        print('without the key buffer:'); trial('/tmp/old/ASM.BIN','/tmp/old/ASM.lbl')
    def pg(c,b,a,st): print('  held ^C: line', c.mem[c.lab['CURLN']]|c.mem[c.lab['CURLN']+1]<<8, '(199 = the end); lost', st['lost'], '; text', 'unchanged' if a==b else 'CHANGED')
    trial('../ASM.BIN','../ASM.lbl', b'\x03', 12, 33000, pg)
    def ty(c,b,a,st):
        c.cpu.pc=c.cpu.pc
        print('  held A: LLEN', c.mem[c.lab['LLEN']], '(40 typed); lost', st['lost'])
    trial('../ASM.BIN','../ASM.lbl', b'A', 40, 33000, ty)
    def en(c,b,a,st): print('  held ENTER: lines', c.mem[c.lab['NLTOT']]|c.mem[c.lab['NLTOT']+1]<<8, '(200 + 20); lost', st['lost'])
    trial('../ASM.BIN','../ASM.lbl', b'\r', 20, 33000, en)

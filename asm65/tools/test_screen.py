"""Random editing; after each key the screen must show the text exactly."""
import random
from asmt import *
def textlines(c):
    L=[]; a=0x8600; end=c.mem[c.lab['TXTEND']]|c.mem[c.lab['TXTEND']+1]<<8
    cur=''; last=' '
    while a<end:
        b=c.mem[a]; a+=1
        if b==13: L.append(cur); cur=''; last=' '; continue
        if b>=0x80: cur+=last*(256-b); continue
        cur+=chr(b); last=chr(b)
    return L
def w(c,a): return c.mem[c.lab[a]]|c.mem[c.lab[a]+1]<<8
random.seed(7)
c=mk(); putfile(c,'T',['%-8s%s'%(random.choice(['','L%d'%i]),random.choice(['LDA #1','STA $80','NOP','JSR SUB','; COMMENT'])) for i in range(60)]); load(c,'T')
keys=[UP,DN,LF,RT,b'\r',b'\x08',b'\x07',b'\x19',b'X',b'Y',b'\t',b'\x03',b'\x12',b'\x01',b'\x06']
bad=0
for step in range(400):
    k=random.choice(keys); c.keys(k)
    # what should be on screen: lines from TOPLN, with the cursor's line from LBUF
    T=textlines(c); top=w(c,'TOPLN'); cur=w(c,'CURLN'); rows=c.mem[c.lab['ROWS']]
    lb=bytes(c.mem[c.lab['LBUF']:c.lab['LBUF']+c.mem[c.lab['LLEN']]]).decode()
    for r in range(rows):
        n=top+r
        want = lb if n==cur else (T[n] if n<len(T) else '')
        if n==cur:
            h=c.mem[c.lab['HOFF']]; want=want[h:]
        want=want[:79]
        got=c.screen.display[r].rstrip()
        if got!=want.rstrip():
            bad+=1
            if bad<4: print('step',step,repr(k),'row',r,'got',repr(got),'want',repr(want))
            break
print('steps 400, mismatches', bad, ', lines now', len(T))

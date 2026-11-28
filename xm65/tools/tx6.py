from xemu import *; from kw import *
c=XM()
for i,b in enumerate(kwtab()): c.mem[0x284+i]=b
c.run()
def getf(d,name):
    e=[x for x in c.disks[d].dir() if x[1]==name][0]
    return b''.join(c.disks[d].t[(k,1)] for k in range(e[2],e[3]+1))
al=['; INVADERS','START    LDA #$00     ; CLEAR','         STA $C000','LOOP     JMP LOOP'+' '*150+'X','']
txt=('\r\n'.join(al[:-1])+'\r\n').encode()
s=Sender(txt); c.peer=s
c.keys('U'); c.keys(b'D:INV.ASM\r'); c.keys(b'A')
c.show('asm')
w=asmimg(al[:-1]); g=getf(4,'INV.ASM'); print('asm match', g[:len(w)]==w)
if g[:len(w)]!=w: print(g[:len(w)].hex()); print(w.hex())
bl=[(10,'REM A TEST'),(20,'PRINT "HI":X=1'),(30,'FOR I=1 TO 3:?I;:NEXT I'),(40,'DATA 1,PRINT,3:GOTO 10')]
txt=b''.join(b'%d %s\n'%(n,t.encode()) for n,t in bl)+b'\n'
s=Sender(txt,k1=True); c.peer=s
c.keys('U'); c.keys(b'PROG\r'); c.keys(b'B')
w=basimg(bl); g=getf(1,'PROG'); print('bas match', g[:len(w)]==w)
if g[:len(w)]!=w: print(g[:len(w)].hex()); print(w.hex())
# error: out of order
s=Sender(b'20 PRINT\r\n10 END\r\n'); c.peer=s
c.keys('U'); c.keys(b'BAD\r'); c.keys(b'B'); c.show('err')

from xemu import *; from kw import *
c=XM()
for i,b in enumerate(kwtab()): c.mem[0x284+i]=b
putfile(c,'PROG',basimg([(10,'PRINT "HI"'),(20,'GOTO 10')]),22)
putfile(c,'SRC',asmimg(['START    LDA #1','         RTS']),24)
doc=b'Hello world.\rSecond line.\r'
img=bytearray(5)+doc; end=0x3A79+len(img); img[0:5]=bytes([0x7D,0x3A,end&255,end>>8,1]); putfile(c,'LETTER',bytes(img),26)
c.run()
for name in ('PROG','SRC','LETTER'):
    r=Receiver(crc=False); c.peer=r
    c.keys('T'); c.keys(name.encode()+b'\r'+r.start())
    print(name, r.done, bytes(r.data).rstrip(b'\x1a'))
# U: text in, with CRLF, LF only, tab, ^Z padding, 1K blocks, one bad block, one duplicate
txt=b'Line one\r\nLine\ttwo\nThird line ' + b'x'*1500 + b'\r\nEnd\r\n'
s=Sender(txt,k1=True); s.dup.add(1); c.peer=s
c.keys('U'); c.keys(b'B:NOTE\r'); c.keys(b'D')
print('sender done',s.done)
c.show('u')
e=[x for x in c.disks[2].dir() if x[1]=='NOTE'][0]; print(e)
d=b''.join(c.disks[2].t[(k,1)] for k in range(e[2],e[3]+1))
end=d[2]|d[3]<<8; print(d[:5].hex(), d[5:end-0x3A79][:40], len(d[5:end-0x3A79]), d[5:end-0x3A79][-6:])
want=b'Line one\rLine    two\rThird line '+b'x'*1500+b'\rEnd\r'
print('match', d[5:end-0x3A79]==want)

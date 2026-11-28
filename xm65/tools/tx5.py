from xemu import *
c=XM()
c.disk.setdir(2,'DATA',20,20); c.disk.t[(20,1)]=bytes(range(256))*8
c.run()
r=Receiver(); r.corrupt={2}; c.peer=r
c.keys('S'); c.keys(b'DATA\r'+r.start())
print('send with a NAKed block', r.done, r.naks, len(r.data))
class BadSender(Sender):
    def __init__(s,*a): super().__init__(*a); s.bad=True
    def block(s):
        b=bytearray(super().block())
        if s.n==2 and s.bad and len(b)>10: b[50]^=0xFF; s.bad=False
        return bytes(b)
s2=BadSender(bytes(r.data)); c.peer=s2
c.keys('R'); c.keys(b'C:BACK\r'); print('recv with a bad block', s2.done)
print(c.disks[3].t.get((20,1))==c.disk.t[(20,1)] if False else c.disks[3].dir())
e=[x for x in c.disks[3].dir() if x[1]=='BACK'][0]; print(c.disks[3].t[(e[2],1)]==bytes(range(256))*8)
# ESC while waiting to start
c.peer=None; c.keys('S'); c.keys(b'DATA\r\x1b'); c.show('esc')
c.keys('Q'); print('exit',c.exited)

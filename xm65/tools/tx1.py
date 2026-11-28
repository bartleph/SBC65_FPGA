from xemu import *; from kw import *
c=XM()
# a 2-track file with a MC-style 2-sector first track
c.disk.setdir(2,'PROG.APP',20,21)
c.disk.t[(20,1)]=b'MC'+bytes(254); c.disk.t[(20,2)]=bytes(range(256))*7; c.disk.t[(21,1)]=b'x'*2048
c.run(); c.show('menu')
r=Receiver(); c.peer=r
c.keys('S'); c.keys(b'PROG.APP\r'+r.start())
c.show('after'); print('done',r.done,len(r.data),r.naks, r.data[:20])
img=bytes(r.data)
# now receive it back as COPY on drive B
s=Sender(img); c.peer=s
c.keys('R'); c.keys('B:COPY\r'); c.run()
c.show('recv'); print('sender done',s.done)
print(c.disks[2].dir())
e=[x for x in c.disks[2].dir() if x[1]=='COPY'][0]
for k in range(e[3]-e[2]+1):
    for sec in range(1,4):
        a=c.disks[1].t.get((20+k,sec)); b=c.disks[2].t.get((e[2]+k,sec))
        print(k,sec, a==b, None if a is None else len(a), None if b is None else len(b))

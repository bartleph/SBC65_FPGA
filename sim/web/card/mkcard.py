# Card image helpers: OS-65D disks in SD-card slots (rom/SD.S layout)
import json, base64
BLK=512; FIRST=2048; SLOT=3200
def blk(slot,t,s,k): return FIRST+slot*SLOT+t*80+(s-1)*5+k
class Card:
    def __init__(s): s.b={}
    def put(s,n,data):
        data=bytes(data)+bytes(BLK-len(data)); s.b[n]=data[:BLK]
    def sector(s,slot,t,sec,data):
        """write sector sec (1-15) of binary track t: data = whole pages"""
        pages=len(data)//256; assert len(data)%256==0 and 1<=pages<=8
        bcd=(t//10)<<4|(t%10)
        s.put(blk(slot,t,sec,0),bytes([0xA5,bcd,sec,pages]))
        for k in range(4):
            part=data[k*512:(k+1)*512]
            if part: s.put(blk(slot,t,sec,1+k),part)
    def get(s,slot,t,sec):
        i=s.b.get(blk(slot,t,sec,0))
        if not i or i[0]!=0xA5: return None
        return b''.join(s.b.get(blk(slot,t,sec,1+k),bytes(BLK)) for k in range(4))[:i[3]*256]
    def blankdir(s,slot):
        e=(b'#'*14+b'\0\0')*16
        s.sector(slot,12,1,e); s.sector(slot,12,2,e)
    def from_json(s,slot,d):
        for t,secs in d['tracks'].items():
            for sec,v in secs.items():
                s.sector(slot,int(t),int(sec),base64.b64decode(v))
    def label(s,nslots):                     # as hfe2sd: "SBC65 SD CARD",0, slots (16 bit) at 16
        b=bytearray(BLK); b[0:14]=b'SBC65 SD CARD\0'; b[16]=nslots&255; b[17]=nslots>>8
        s.put(0,b)
    def image(s,nslots):
        n=FIRST+nslots*SLOT
        out=bytearray(n*BLK)
        for k,v in s.b.items():
            if k<n: out[k*BLK:(k+1)*BLK]=v
        return bytes(out)

# ---- directory (track 12 sectors 1-2: 32 entries of name[14], start, end BCD)
def bcd(n): return (n//10)<<4|(n%10)
def unbcd(b): return (b>>4)*10+(b&15)
class Disk:
    """one slot of a Card, OS-65D directory level"""
    def __init__(s,card,slot): s.c=card; s.slot=slot
    def dirents(s):
        d=s.c.get(s.slot,12,1)+s.c.get(s.slot,12,2)
        return [d[i*16:i*16+16] for i in range(32)]
    def setdir(s,ents):
        d=b''.join(ents); s.c.sector(s.slot,12,1,d[:256]); s.c.sector(s.slot,12,2,d[256:])
    def used(s):
        u={0,12}
        for e in s.dirents():
            if e[0]!=ord('#'):
                for t in range(unbcd(e[14]),unbcd(e[15])+1): u.add(t)
        return u
    def add(s,name,data):
        """a workspace-format file (PU / WP65): data = the whole image from $xx79,
        one track (8 pages) per sector 1"""
        n=(len(data)+2047)//2048
        used=s.used(); t0=None
        for t in range(1,40):
            if all((t+i) not in used and t+i<40 for i in range(n)): t0=t; break
        assert t0, 'disk full'
        data=data+bytes(n*2048-len(data))
        for i in range(n): s.c.sector(s.slot,t0+i,1,data[i*2048:(i+1)*2048])
        ents=s.dirents()
        k=[i for i,e in enumerate(ents) if e[0]==ord('#')][0]
        ents[k]=name.encode().ljust(14)[:14]+bytes([bcd(t0),bcd(t0+n-1)])
        s.setdir(ents); return t0
    def delete(s,name):
        ents=s.dirents()
        for i,e in enumerate(ents):
            if e[:14].rstrip()==name.encode(): ents[i]=b'#'*14+b'\0\0'
        s.setdir(ents)
def document(text):
    """a WP65 document: start $3A7D, end, tracks, then the text (CR line ends)"""
    t=text.replace('\r\n','\n').replace('\n','\r').encode('latin-1')
    end=0x3A7E+len(t); n=(5+len(t)+2047)//2048
    return bytes([0x7D,0x3A,end&255,end>>8,n])+t

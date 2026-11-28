from emu import *
def crc16(d):
    c=0
    for b in d:
        c^=b<<8
        for _ in range(8): c=((c<<1)^0x1021)&0xFFFF if c&0x8000 else (c<<1)&0xFFFF
    return c
class Receiver:   # the PC receiving (Tera Term XMODEM receive)
    def __init__(s,crc=True): s.crc=crc; s.buf=bytearray(); s.data=bytearray(); s.done=False; s.expect=1; s.naks=0; s.corrupt=set()
    def start(s): return b'C' if s.crc else b'\x15'
    def feed(s,b):
        if not s.buf and b==4: s.done=True; return b'\x06'
        if not s.buf and b==0x18: s.done=True; s.cancelled=True; return b''
        if not s.buf and b!=1: return b''     # text on the screen before it starts
        s.buf.append(b)
        n=3+128+(2 if s.crc else 1)
        if len(s.buf)<n: return b''
        blk=bytes(s.buf); s.buf=bytearray()
        d=blk[3:131]
        ok = blk[0]==1 and blk[1]^blk[2]==0xFF
        if s.crc: ok = ok and crc16(d)==(blk[131]<<8|blk[132])
        else: ok = ok and sum(d)&255==blk[131]
        if blk[1] in s.corrupt: s.corrupt.discard(blk[1]); ok=False
        if not ok: s.naks+=1; return b'\x15'
        if blk[1]==s.expect&255: s.data+=d; s.expect+=1
        return b'\x06'
class Sender:     # the PC sending
    def __init__(s,data,k1=False): 
        s.data=data+b'\x1a'*((-len(data))%128); s.k1=k1; s.pos=0; s.n=1; s.done=False; s.started=False; s.crc=True; s.sent_eot=False; s.dup=set()
    def block(s):
        if s.pos>=len(s.data): s.sent_eot=True; return b'\x04'
        size=1024 if s.k1 and len(s.data)-s.pos>=1024 else 128
        d=s.data[s.pos:s.pos+size]; d=d+b'\x1a'*(size-len(d))
        h=bytes([1 if size==128 else 2, s.n&255, 255-(s.n&255)])
        t=bytes([crc16(d)>>8, crc16(d)&255]) if s.crc else bytes([sum(d)&255])
        return h+d+t
    armed=False; tail=b''
    def feed(s,b):
        if not s.armed:      # Tera Term starts when you tell it to: after XM65's "Now start..."
            s.tail=(s.tail+bytes([b]))[-12:]
            if s.tail.endswith(b'stops)...'): s.armed=True
            return b''
        if not s.started:
            if b in (0x43,0x15): s.crc= b==0x43; s.started=True; return s.block()
            return b''
        if b==6:
            if s.sent_eot: s.done=True; return b''
            size=1024 if s.k1 and len(s.data)-s.pos>=1024 else 128
            if s.n in s.dup: s.dup.discard(s.n); return s.block()   # resend same (duplicate)
            s.pos+=size; s.n+=1; return s.block()
        if b==0x15: return s.block()
        return b''
class XM(DB):
    def __init__(s,**k):
        super().__init__(binf='XM.BIN',lbl='XM.lbl',**k)
        s.peer=None; s.mem.subscribe_to_write([0xC081],s.tx)
        s.curtrk=None
    def tx(s,a,v):
        if s.peer:
            r=s.peer.feed(v)
            if r: s.inq+=list(r)
    def hook(s):
        c=s.cpu; pc=c.pc
        if pc==s.lab['RXB'] and not s.inq:      # nothing will come: time out at once
            c.p|=1; s.rts(); s.timeouts=getattr(s,'timeouts',0)+1; return True
        if pc==0xE435: s.curtrk=unbcd(c.a); s.rts(); return True
        if pc==0xE4F6:
            for k in [k for k in s.disk.t if k[0]==s.curtrk]: del s.disk.t[k]
            s.rts(); return True
        if pc==0xE801:
            t=s.cmdline(); w=t.split()
            if w and w[0]=='EX':
                s.dos.append(t); a,tr=w[1].split('='); a=int(a,16); trn=unbcd(int(tr,16))
                img=b'CW'+bytes([int(tr,16)])+b'X'
                for sec in range(1,16):
                    if (trn,sec) in s.disk.t:
                        d=s.disk.t[(trn,sec)]; p=(len(d)+255)//256
                        img+=bytes([0x76,sec,p])+d.ljust(p*256,b'\0')+b'GS'
                for i,x in enumerate(img): s.mem[a+i]=x
                s.rts(); return True
            if w and w[0]=='SA':
                s.dos.append(t)
                ts,ap=w[1].split('='); tr,sec=ts.split(','); tr=unbcd(int(tr,16)); sec=int(sec,16)
                a,p=ap.split('/'); a=int(a,16); p=int(p)
                if sec>1 and (tr,sec-1) not in s.disk.t: return s.err(0xA) or True
                s.disk.t[(tr,sec)]=bytes(s.mem[a:a+p*256]); s.rts(); return True
        return super().hook()
    def run(s, maxsteps=200_000_000):
        return super().run(maxsteps)

from asmt import *
def lines(c):
    L=[]; a=0x8600; end=c.mem[c.lab['TXTEND']]|c.mem[c.lab['TXTEND']+1]<<8
    if end-a>2000: return 'BAD TXTEND %04X'%end
    cur=''; last=' '
    while a<end:
        b=c.mem[a]; a+=1
        if b==13: L.append(cur); cur=''; last=' '; continue
        if b>=0x80: cur+=last*(256-b); continue
        cur+=chr(b); last=chr(b)
    return L
def st(c,t): print('%-6s'%t, c.mem[c.lab['CURLN']], c.mem[c.lab['CX']], c.mem[c.lab['NLTOT']], lines(c))
c=mk()
src=['LINE1','        LDA #1','LINE3','LINE4','LINE5']
putfile(c,'ED',src); load(c,'ED')
c.keys(DN+RT*12+b'\r'); c.keys(UP+DN); st(c,'split')
c.keys(b'\x08'); st(c,'bs1')
c.keys(b'\x08'); c.keys(UP+DN); st(c,'bs2')
c.keys(b'\x08'); c.keys(UP+DN); st(c,'join')
c.keys(b'\x11R\x19'); st(c,'^Y')
c.keys(b'\x0bB'+DN+DN+b'\x0bK'); st(c,'block'); print(c.mem[c.lab['BLKB']],c.mem[c.lab['BLKE']],c.mem[c.lab['BLKON']])
c.keys(b'\x11C'); st(c,'bot')
c.keys(b'\x0bC'); st(c,'copy')
c.keys(b'\x0bY'); st(c,'del')
c.keys(b'\x11R'+b'\x0bB'+b'\x0bK'); st(c,'blk0'); print(c.mem[c.lab['BLKB']],c.mem[c.lab['BLKE']],c.mem[c.lab['BLKON']],c.mem[c.lab['BLKB']+1])
c.keys(b'\x11C'); c.keys(b'\x0bV'); st(c,'move')
c.keys(b'\x11R'); c.keys(b'\x11Fline4\r'); st(c,'find')
c.keys(b'\x11G2\r'); st(c,'goto')
c.keys(b'\x11G99\r'); st(c,'goto99')

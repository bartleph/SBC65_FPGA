"""Every 65C02 opcode and mode, assembled by ASM65 and by ca65: compare."""
import sys, os, subprocess
sys.path.insert(0,'../../tools'); import optab
from asmt import *
ORG=0x1300
lines=["        *= $%04X"%ORG, "ZP      = $42", "AB      = $1234"]
cl=[".setcpu \"65C02\"", ".org $%04X"%ORG, "ZP = $42", "AB = $1234"]
fmt={'IMP':'','ACC':'A','IMM':'#$12','ZP':'ZP','ZPX':'ZP,X','ZPY':'ZP,Y','ABS':'AB','ABX':'AB,X','ABY':'AB,Y',
     'IND':'(AB)','IZX':'(ZP,X)','IZY':'(ZP),Y','ZPI':'(ZP)','IAX':'(AB,X)','REL':'*+5','ZPR':'ZP,*+6'}
for o in range(256):
    mn,md=optab.op[o]
    if mn=='???': continue
    name=mn
    if mn in ('RMB','SMB','BBR','BBS'): name=mn+str((o>>4)&7)
    opnd=fmt[md]
    if md=='ACC' and mn in ('INC','DEC'): opnd='A'
    lab='Q%02X'%o
    opnd=opnd.replace('*+5',lab).replace('ZP,*+6','ZP,'+lab)
    lines.append('%-8s%s %s'%(lab,name,opnd))
    cl.append('%s: %s %s'%(lab,name.lower(),opnd))
open('/tmp/all.s','w').write('\n'.join(cl)+'\n')
r=subprocess.run('ca65 --cpu 65C02 /tmp/all.s -o /tmp/all.o && ld65 -t none /tmp/all.o -o /tmp/all.bin',shell=True,capture_output=True,text=True)
print(r.stderr[:500])
ref=open('/tmp/all.bin','rb').read()
c=mk(); putfile(c,'ALL',lines); load(c,'ALL'); asm(c,'M')
print(msg(c))
got=mem(c,ORG,len(ref))
print('bytes',len(ref),'same' if got==ref else 'DIFFERENT')
if got!=ref:
    for i in range(len(ref)):
        if got[i]!=ref[i]: print(hex(ORG+i),got[i:i+4].hex(),ref[i:i+4].hex()); break

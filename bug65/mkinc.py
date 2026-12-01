# ROMSYM.INC: THE ROM DISASSEMBLER'S TABLES, FROM THE ROM'S LISTING
import re,sys
want=['LENT','TPLOFF','TPL','NAMES','MNET','MODET']
out={}
for l in open(sys.argv[1]):
    m=re.match(r'^([0-9A-F]{6})\s+\d\s+(?:[0-9A-F]{2} )*\s*([A-Z_]+):',l)
    if m and m.group(2) in want and m.group(2) not in out: out[m.group(2)]=int(m.group(1),16)
assert len(out)==len(want), out
with open('ROMSYM.INC','w') as f:
    f.write('; MADE BY MKINC.PY FROM THE ROM LISTING - THE DISASSEMBLER TABLES\n')
    for k in want: f.write('%-7s = $%04X\n'%(k,out[k]))
print(open('ROMSYM.INC').read())

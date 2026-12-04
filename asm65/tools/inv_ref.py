import re, subprocess
src=[re.sub(r'^\s*\d+ ','',l.rstrip('\n')) for l in open('../../games/invaders/INVADERS.ASM')]
out=['.setcpu "65C02"','.feature labels_without_colons']
for l in src:
    if re.match(r'^\s*\*\s*=',l): out.append('.org '+l.split('=')[1].strip()); continue
    if re.match(r'^\S+\s*=',l): out.append(l); continue
    out.append(l)
open('/tmp/inv.s','w').write('\n'.join(out)+'\n')
r=subprocess.run('ca65 /tmp/inv.s -o /tmp/inv.o && ld65 -t none /tmp/inv.o -o /tmp/inv.bin',shell=True,capture_output=True,text=True); print(r.stderr[:300])

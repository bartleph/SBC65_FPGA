# BTOOLS tests: !NUM !AUTO !VARS !XREF in the real BASIC (see emu.py)
import os, re, sys
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from emu import with_btools, basic
fails=0
def check(name,ok,info=''):
    global fails
    print(('ok   ' if ok else 'FAIL ')+name, '' if ok else info)
    if not ok: fails+=1
def listing(m):
    m.out.clear(); m.cmd('LIST')
    return [l.strip() for l in m.text().split('\n') if re.match(r'^ \d+ ',l)]

# without BTOOLS an unknown command is still ERR #7
m=basic(); m.cmd('!NUM')
check('unknown command without BTOOLS', 'ERR #7' in m.text())

m=with_btools()
check('installed', 'BTOOLS:' in m.text())
for l in ['5 REM TEST','7 DIM C(3),N$(2,4)','10 A=5:B$="HI":AB=1.5',
          '12 FOR I=1 TO 3:C(I)=I*2:NEXT I','15 IF A=5 THEN 30','20 GOTO 40',
          '30 GOSUB 50:PRINT "GOTO 20"','40 ON A GOTO 10,20,30','45 END',
          '50 X=-12.25:RETURN']: m.cmd(l)
m.cmd('RUN'); m.out.clear(); m.cmd('!VARS')
t=m.text()
check('VARS values', all(x in t for x in ['A = 5','B$ = "HI"','AB = 1.5','I = 4','X = -12.25','C(3)','N$(2,4)']), t)
m.out.clear(); m.cmd('!XREF'); t=m.text()
check('XREF', re.search(r'A +10 15 40',t) and re.search(r'C\(\) +7 12',t) and re.search(r'X +50',t)
      and not re.search(r'^GO',t,re.M), t)
m.cmd('!NUM 100,10')
L=listing(m)
check('NUM', L==['100 REM TEST','110 DIM C(3),N$(2,4)','120 A=5:B$="HI":AB=1.5',
    '130 FOR I=1 TO 3:C(I)=I*2:NEXT I','140 IF A=5 THEN 160','150 GOTO 170',
    '160 GOSUB 190:PRINT "GOTO 20"','170 ON A GOTO 120,150,160','180 END',
    '190 X=-12.25:RETURN'], L)
m.out.clear(); m.cmd('RUN'); check('runs after NUM', 'GOTO 20' in m.text(), m.text())
vt=m.mem[0x7A]|m.mem[0x7B]<<8
hd=m.mem[0x3A7B]|m.mem[0x3A7C]<<8
check('header end and tracks (for PU)', vt==hd and m.mem[0x3A7D]==(vt-0x3A79+2047)//2048, (hex(vt),hex(hd),m.mem[0x3A7D]))

m=with_btools()
m.cmd('!AUTO 100,10'); m.cmd('PRINT "A"'); m.cmd('INPUT X'); m.cmd('PRINT X*2'); m.cmd('')
L=listing(m)
check('AUTO', L==['100 PRINT "A"','110 INPUT X','120 PRINT X*2'], L)
m.out.clear(); m.cmd('RUN'); m.cmd('21')
check('INPUT not numbered', ' 42' in m.text(), m.text())
m.cmd('!AUTO'); m.cmd('GOTO 99'); m.cmd('')
m.out.clear(); m.cmd('!NUM 1,1')
check('missing line warned', 'NO LINE 99 (IN LINE 10)' in m.text(), m.text())
m.cmd('!NUM 10000,10000')
L=listing(m)
check('longer numbers', L==['10000 GOTO 99','20000 PRINT "A"','30000 INPUT X','40000 PRINT X*2'], L)
m.out.clear(); m.cmd('!NUM 63000,1000')
check('past 63999 refused', '63999' in m.text())

# a real program: every reference must follow its line
hang=os.path.join(os.path.dirname(os.path.abspath(__file__)),'../../basic/HANGMAN_FPGA.BAS')
m=with_btools()
for l in open(hang):
    if l.strip(): m.cmd(l.rstrip('\n'))
before=listing(m)
m.cmd('!NUM 1000,5')
after=listing(m)
mp={int(b.split()[0]):1000+5*i for i,b in enumerate(before)}
def fix(text):
    res=[]
    for p in re.split(r'(".*?")',text):
        if p.startswith('"'): res.append(p); continue
        k=p.find('REM'); head,tail=(p[:k],p[k:]) if k>=0 else (p,'')
        head=re.sub(r'(GOTO|GOSUB|THEN|RUN)(\s*[\d ,]*\d)',lambda mo: mo.group(1)+re.sub(r'\d+',lambda n: str(mp.get(int(n.group()),int(n.group()))),mo.group(2)),head)
        res.append(head+tail)
    return ''.join(res)
bad=[(b,a) for b,a in zip(before,after) if a!=str(mp[int(b.split()[0])])+' '+fix(b.split(' ',1)[1])]
check('Hangman renumbered (%d lines)'%len(after), len(before)==len(after)==178 and not bad, bad[:3])
vt=m.mem[0x7A]|m.mem[0x7B]<<8
check('Hangman header', (m.mem[0x3A7B]|m.mem[0x3A7C]<<8)==vt and m.mem[0x3A7D]==(vt-0x3A79+2047)//2048, (hex(vt),m.mem[0x3A7D]))
# !TRACE: each line as it starts; STEP waits for a key, ESC stops tracing
import emu
lab={l.split()[2][1:]:int(l.split()[1],16) for l in open(os.path.join(os.path.dirname(os.path.abspath(__file__)),'../BT.lbl'))}
m=with_btools()
for l in ['10 FOR I=1 TO 3','20 PRINT I;','30 NEXT I','40 GOSUB 100:IF I<5 THEN 40','50 END','100 I=I+1:RETURN']: m.cmd(l)
m.cmd('!TRACE'); m.out.clear(); m.cmd('RUN')
check('TRACE', '[10][20] 1 [30][20] 2 [30][20] 3 [30][40][100][50]' in m.text(), m.text())
m.out.clear(); m.cmd('PRINT 7'); check('no trace in direct mode', '[' not in m.text(), m.text())
m.cmd('!TRACE OFF'); m.out.clear(); m.cmd('RUN')
check('TRACE OFF', '[' not in m.text() and ' 3' in m.text(), m.text())
lo,hi=lab['TRHOOK'],lab['TRDEC']     # (the step wait reads the ACIA itself)
m.mem._read_subscribers[0xC080]=[lambda a: (1 if m.kq and (emu.ACIN<=m.c.pc<=emu.ACIN+8 or lo<=m.c.pc<hi) else 0)|2]
m.cmd('!TRACE STEP'); m.out.clear(); m.kq+=list(b'RUN\r'); m.run()
ok1=m.text().endswith('[10]')
m.kq+=list(b'  '); m.run(); ok2=m.text().endswith('1 [30]')
m.kq+=list(b'\x1b'); m.run()
check('TRACE STEP', ok1 and ok2 and m.text().rstrip().endswith('Ok') and ' 3 ' in m.text(), m.text())
# !INK, !PAPER, !NORMAL: the ANSI codes, ERR #8 for a bad number
m=with_btools()
for c,want in [('!PEN 2','\x1b[22;32m'),('!PEN 12','\x1b[1;34m'),('!PAPER 4','\x1b[44m'),
               ('!NORMAL','\x1b[0m'),('!PEN 16','ERR #8'),('!PAPER 8','ERR #8'),('!PEN','ERR #8')]:
    m.out.clear(); m.cmd(c)
    check(c, want in m.text(), repr(m.text()))
m.out.clear(); m.cmd('PRINT 5'); check('BASIC goes on after !PEN', ' 5' in m.text(), repr(m.text()))
print('ALL PASSED' if fails==0 else '%d FAILED'%fails)

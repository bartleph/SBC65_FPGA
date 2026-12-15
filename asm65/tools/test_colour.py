"""The source in colour: each part of a line in its own colour, and ^K O
turns it off."""
from asmt import *
SRC=['; A COMMENT LINE',
     'START   LDA #$01        ; LOAD',
     '        .BYTE "HI;THERE",0',
     'MSG     .BYTE \'X\',2   ; C',
     '        JMP START']
def cols(c,row,n=80):
    line=c.screen.buffer[row]; out=[]
    for x in range(n):
        ch=line[x]; out.append((ch.data,ch.fg,ch.bold))
    return out
def word(row,text):
    s=''.join(d for d,f,b in row); i=s.find(text)
    return {(f,b) for d,f,b in row[i:i+len(text)] if d!=' '}
c=mk(); putfile(c,'C',SRC); load(c,'C'); c.keys(b'\x18')   # cursor off line 1
fails=0
def check(name,ok,info=''):
    global fails
    print('ok  ' if ok else 'FAIL',name,'' if ok else info)
    if not ok: fails+=1
r=[cols(c,i) for i in range(5)]
check('comment line', word(r[0],'; A COMMENT LINE')=={('green',False)}, word(r[0],'; A COMMENT LINE'))
check('label', word(r[1],'START')=={('brown',True)}, word(r[1],'START'))
check('opcode', word(r[1],'LDA')=={('cyan',True)}, word(r[1],'LDA'))
check('operand', word(r[1],'#$01')=={('default',False)}, word(r[1],'#$01'))
check('comment after code', word(r[1],'; LOAD')=={('green',False)}, word(r[1],'; LOAD'))
check('directive', word(r[2],'.BYTE')=={('magenta',True)}, word(r[2],'.BYTE'))
check('string, ; inside it', word(r[2],'"HI;THERE"')=={('green',True)}, word(r[2],'"HI;THERE"'))
check('after the string', word(r[2],',0')=={('default',False)}, word(r[2],',0'))
check("'X' constant", word(r[3],"'X'")=={('green',True)}, word(r[3],"'X'"))
check('label MSG', word(r[3],'MSG')=={('brown',True)})
check('cursor row coloured too', word(r[4],'JMP')=={('cyan',True)} or word(r[1],'LDA')=={('cyan',True)})
c.keys(b'\x0bO')
r=[cols(c,i) for i in range(5)]
check('^K O: all normal', all(f=='default' and not b for row in r for d,f,b in row if d!=' '), r[1][:12])
c.keys(b'\x0bO')
r=[cols(c,i) for i in range(5)]
check('^K O again: colour back', word(r[1],'LDA')=={('cyan',True)})

# the listing (^K A L): the source part in colour, an .INCLUDE's lines too
c=mk()
putfile(c,'INC',['SUB     RTS             ; IN THE INCLUDE'],start=24)
putfile(c,'MAIN',['        *=$1300','START   JSR SUB         ; CALL',
                  '        .INCLUDE INC','        .BYTE "AB"'],start=20)
load(c,'MAIN'); asm(c,'L')
rows=[cols(c,i) for i in range(12)]
txt=[''.join(d for d,f,b in r) for r in rows]
def rowwith(t):
    for r,s in zip(rows,txt):
        if t in s: return r
    return None
r=rowwith('START')
check('listing: label', r is not None and word(r,'START')=={('brown',True)}, txt)
check('listing: opcode', r is not None and word(r,'JSR')=={('cyan',True)})
r=rowwith('SUB     RTS')
check('listing: include line coloured', r is not None and word(r,'RTS')=={('cyan',True)} and word(r,'; IN THE')=={('green',False)}, txt)
r=rowwith('.BYTE')
check('listing: directive and string', r is not None and word(r,'.BYTE')=={('magenta',True)} and word(r,'"AB"')=={('green',True)})
r=rowwith('START')
check('listing: address part normal', r is not None and all(f=='default' for d,f,b in r[:10] if d!=' '))
print('ALL PASSED' if fails==0 else '%d FAILED'%fails)

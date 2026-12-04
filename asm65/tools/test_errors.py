from asmt import *
def run(src, files={}, mode='M', show=False):
    c=mk()
    for n,l in files.items(): putfile(c,n,l,start=20+5*list(files).index(n))
    putfile(c,'T',src,start=40-5); load(c,'T'); asm(c,mode)
    if mode=='D': c.keys(b'OUT\r')
    row=c.screen.display[c.mem[c.lab['NLINES']]-2]
    ln=row.split('LINE ')[1].split('/')[0]
    print('%-4s'%ln, msg(c))
    if show: c.show()
    return c
B='        *= $1300'
run([B,'        LDA NOWHERE'])
run([B,'X       NOP','X       NOP'])
run([B,'L       NOP']+['        NOP']*130+['        BNE L'])
run([B,'        LDA #$1234'])
run([B,'        LDA (5),X'])
run([B,'        FOO 1'])
run([B,'        .IF 1','        NOP'])
run([B,'        .ENDIF'])
run([B,'M       .MACRO','        NOP'])
run([B,'M       .MACRO','        LDA BAD\\1','        .ENDM','        NOP','        M 2'])
run([B,'        NOP','        .INCLUDE INC1'],{'INC1':['        NOP','        NOP','        JMP NOPE']})
run([B,'        .INCLUDE MISSING'])
run(['        *= $4000','        NOP'])
run(['        *= $C000','        NOP'])
run(['        *= $9000','        NOP'])
run([B,'        LDA #1/0'])
run([B,'        LDA FWD','        LDA FWD','FWD     = 5'])
run([B,'        .IF LATER','        NOP','        .ENDIF','LATER = 1'])
run(['        *= $4000','        NOP','        *= $3000','        NOP'],mode='D')
run([B,'        LDA #1=1','        LDA #2<>2','        LDA #1<2','        LDA #2>1','        LDA #2<=2','        LDA #1>=2'],show=False)
c=run([B,'        LDA #1=1','        LDA #2<>2','        LDA #1<2','        LDA #2>1','        LDA #2<=2','        LDA #1>=2','        LDA #2<1'])
print(mem(c,0x1300,14).hex())

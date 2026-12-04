import subprocess
from asmt import *
src = r"""; FEATURE TEST
DEBUG   = 1
CHROUT  = $FF00
        *= $1300
PRINT   .MACRO
        LDX #0
L\@     LDA \1,X
        BEQ E\@
        JSR CHROUT
        INX
        BNE L\@
E\@
        .ENDM
PUSHAX  .MACRO
        PHA
        .IF \0>1
        PHX
        .ENDIF
        .ENDM
START:  PRINT MSG1
        PRINT MSG2
        PUSHAX 1
        PUSHAX 1,2
        .IFDEF DEBUG
        LDA #'D
        .ELSE
        LDA #'R
        .ENDIF
        .IFNDEF NODEF
        NOP
        .ENDIF
        .IF DEBUG-1
        BRK
        .ELSE
        CLC
        .ENDIF
SUB1    LDY #3
@LP     DEY
        BNE @LP
        RTS
SUB2    LDY #4
@LP     DEY
        BNE @LP
        LDA #<TABLE
        LDX #>TABLE
        LDA #[TABLE+$105]/2&$FF
        LDA ZPV
        LDA ZPV+1,X
        STA FWD
        RMB3 ZPV
        BBS7 ZPV,SUB2
        JMP (VEC)
        JMP (VEC,X)
        RTS
TABLE   .WORD START,SUB1,$1234
        .DBYTE $1234
        .BYTE 1,-1,'A',"AB C",<SUB2,>SUB2
        .RES 3
VEC     .WORD 0
MSG1    .BYTE "HELLO",0
MSG2    .BYTE "BYE",0
ZPV     = $80
FWD     = $90
        .END START
""".strip('\n').split('\n')
ca = r"""
.setcpu "65C02"
.feature labels_without_colons
DEBUG   = 1
CHROUT  = $FF00
.org $1300
START:
 ldx #0
:L1 lda MSG1,x
 beq :E1
 jsr CHROUT
 inx
 bne :L1
:E1
 ldx #0
:L2 lda MSG2,x
 beq :E2
 jsr CHROUT
 inx
 bne :L2
:E2
 pha
 pha
 phx
 lda #'D'
 nop
 clc
SUB1 ldy #3
@LP dey
 bne @LP
 rts
SUB2 ldy #4
@LP dey
 bne @LP
 lda #<TABLE
 ldx #>TABLE
 lda #((TABLE+$105)/2)&$FF
 lda a:ZPV
 lda a:ZPV+1,x
 sta a:FWD
 rmb3 ZPV
 bbs7 ZPV,SUB2
 jmp (VEC)
 jmp (VEC,x)
 rts
TABLE .word START,SUB1,$1234
 .dbyt $1234
 .byte 1,<-1,'A',"AB C",<SUB2,>SUB2
 .res 3
VEC .word 0
MSG1 .byte "HELLO",0
MSG2 .byte "BYE",0
ZPV = $80
FWD = $90
""".replace(':L1','L1').replace(':E1','E1').replace(':L2','L2').replace(':E2','E2')
open('/tmp/f.s','w').write(ca)
r=subprocess.run('ca65 /tmp/f.s -o /tmp/f.o && ld65 -t none /tmp/f.o -o /tmp/f.bin',shell=True,capture_output=True,text=True); print(r.stderr[:400])
ref=open('/tmp/f.bin','rb').read()
c=mk(); putfile(c,'FEAT',src); load(c,'FEAT'); asm(c,'M'); print(msg(c))
got=mem(c,0x1300,len(ref))
# .RES leaves memory as it was: compare all but those 3 bytes
ri=ref.index(bytes([0x12,0x34,1,0xff,0x41,0x41,0x42,0x20,0x43]))+9+2
print('same' if got[:ri]==ref[:ri] and got[ri+3:]==ref[ri+3:] else 'DIFF')
for i in range(len(ref)):
    if got[i]!=ref[i] and not (ri<=i<ri+3): print(hex(0x1300+i),got[i:i+6].hex(),ref[i:i+6].hex()); break

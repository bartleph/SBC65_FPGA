"""Labels that don't start in the first column (as in AS sources)."""
from asmt import *
src=["PORTB  = $C090","DDRB   = $C092","DISP   = %00001100","        *=$1300",
     "MAC1   .MACRO","        NOP","        .ENDM",
     " RESET  LDA #%11111111 ; SET ALL PINS","        STA DDRB",
     " LP1    DEX","        BNE LP1","        JSR SUB"," SUB:  MAC1"," DONE","        BRA DONE","   X2 = 5","        LDA #X2"]
c=mk(); putfile(c,'IND',src); load(c,'IND'); asm(c,'M'); print(msg(c)); print(mem(c,0x1300,16).hex())

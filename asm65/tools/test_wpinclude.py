"""An .INCLUDE of a WP65 document (plain text lines)."""
from asmt import *
c=mk()
text=b"PART2   LDA #2\r        RTS\r"
img=bytes([0x7D,0x3A,(0x3A79+5+len(text))&255,(0x3A79+5+len(text))>>8,1])+text
d=c.disks[1]; d.setdir(5,'DOC',30,30); d.t[(30,1)]=img.ljust(2048,b'\0')
putfile(c,'MAIN',['        *= $1300','        LDA #1','        .INCLUDE DOC','        JMP PART2'])
load(c,'MAIN'); asm(c,'M'); print(msg(c)); print(mem(c,0x1300,8).hex())

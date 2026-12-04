from asmt import *
c=mk()
src = ["; TEST", "        *= $1300", "START   LDX #0", "@L      LDA MSG,X", "        BEQ @D", "        JSR $FF00", "        INX", "        BNE @L", "@D      RTS", "MSG     .BYTE \"HI\",0"]
putfile(c,'TEST',src)
load(c,'TEST'); c.show('loaded')
asm(c,'M'); c.show('assembled'); print(mem(c,0x1300,20).hex())

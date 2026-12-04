from asmt import *
src=["; LISTING TEST","CHROUT  = $FF00","        *= $1300","PR      .MACRO","        LDA #\\1","        JSR CHROUT","        .ENDM","START   LDX #3","@L      PR 'A","        DEX","        BNE @L","        RTS","MSG     .BYTE \"HELLO WORLD\",0","        .END"]
c=mk(); putfile(c,'LST',src); load(c,'LST')
asm(c,'L'); c.show('listing')
c.keys(b' '); c.show('after key')
# run it: CHROUT stub at $FF00 prints A
asm(c,'M'); print(msg(c))
outs=[]
c.mem.subscribe_to_write([0xC081],lambda a,v: outs.append(v))
c.mem[0xFF00]=0x8D; c.mem[0xFF01]=0x81; c.mem[0xFF02]=0xC0; c.mem[0xFF03]=0x60   # STA $C081 / RTS
c.keys(b'\x0bG'); print(msg(c)); c.keys(b'\r'); c.show('ran')
c.keys(b' '); print(msg(c))

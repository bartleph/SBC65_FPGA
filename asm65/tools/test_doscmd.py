"""^KD: a DOS command from the editor."""
from asmt import *
c=mk()
putfile(c,'PROG1',['        NOP'],drive=2,start=20)
c.keys(b'\x0bD'); c.keys(b'DI B\r'); c.show('after DI B')
c.keys(b' '); print(msg(c)); print(c.dos[-2:])
c.keys(b'\x0bD'); c.keys(b'SE B\r'); c.keys(b' '); print('drive', c.mem[0x265C], c.dos[-1:])
n=len(c.dos); c.keys(b'\x0bD'); c.keys(b'\r'); print('empty: no command sent', len(c.dos)==n, repr(msg(c)))

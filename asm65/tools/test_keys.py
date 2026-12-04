from asmt import *
c=mk()
c.keys(b'\x0a'); c.show('help'); c.keys(b' ')
c.keys(b'\x0bF'); c.keys(b'\r'); c.show('dir'); c.keys(b' ')
c.keys(b'ABC'); c.keys(b'\x09XY'); c.keys(LF*2+b'\x16Q'); c.show('typed/tab/ovr')
c.keys(b'\x16'+b'Z'*100); c.show('long line')
c.keys(b'\x0bZ'); print('lines',c.mem[c.lab['NLINES']]); c.keys(b'\x0bZ'); print('lines',c.mem[c.lab['NLINES']])
c.keys(b'\x0bN'); c.keys(b'Y'); c.show('new')
# long file paging
putfile(c,'LONG',['LINE %d'%i for i in range(100)]); load(c,'LONG')
c.keys(b'\x03\x03'); print('pgdn', c.mem[c.lab['CURLN']]); c.keys(b'\x12'); print('pgup', c.mem[c.lab['CURLN']])
c.keys(b'\x11C'); print('bottom', c.mem[c.lab['CURLN']]); c.show('bottom')
c.keys(b'\x0bR'); c.keys(b'LONG\r'); print('readin', c.mem[c.lab['NLTOT']], msg(c))

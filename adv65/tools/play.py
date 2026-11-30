import sys; sys.path.insert(0,'tools')
from t import *
def session(cmds, script='CAVE.TXT', compile_=True, c=None):
    if c is None:
        c=mk(); c.run(); putdoc(c,'CAVE',open(script).read(),20)
    out=[]
    c.mem.subscribe_to_write([0xC081],lambda a,v: out.append(chr(v)))
    if compile_: c.keys(b'CCAVE\r')
    for k in cmds: c.keys(k.encode()+(b'' if len(k)==1 and k in 'PYNCLSQ' else b'\r'))
    return c,''.join(out).replace('\r','')
if __name__=='__main__':
    c,o=session(['P']+sys.argv[1:])
    print(o[o.find('Little Cave'):])

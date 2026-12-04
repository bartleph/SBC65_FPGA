"""Make ASMOP.S, ASM65's opcode table, from tools/optab.py (W65C02S map).
Each mnemonic: 3 letters, a 16-bit mask of the modes it has, then its
opcode for each of those modes in order.  Bit 15: the mnemonic takes a
bit number 0-7 (RMB/SMB/BBR/BBS: opcode + 16*bit)."""
import sys, os
sys.path.insert(0, os.path.join(os.path.dirname(__file__), '..', '..', 'tools'))
import optab
MODES = "IMP IMM ZP ZPX ZPY ABS ABX ABY IND IZX IZY ZPI IAX REL ZPR".split()
bym = {}
for o,(mn,md) in optab.op.items():
    if mn == '???': continue
    if md == 'ACC': md = 'IMP'
    if mn in ('RMB','SMB','BBR','BBS'):
        if o & 0x70: continue          # only bit 0 (the base)
    bym.setdefault(mn, {})[MODES.index(md)] = o
out = [";" + "="*69,
       "; ASMOP.S - THE 65C02 OPCODES (MADE BY tools/gen_op.py FROM tools/optab.py)",
       "; EACH: 3 LETTERS, THE MODES IT HAS (BITS: " + " ".join(MODES) + ";",
       ";       BIT 15 = TAKES A BIT NUMBER), THEN AN OPCODE FOR EACH MODE",
       ";" + "="*69, "OPTAB:"]
n = 0
for mn in sorted(bym):
    m = bym[mn]; mask = sum(1 << b for b in m)
    if mn in ('RMB','SMB','BBR','BBS'): mask |= 0x8000
    ops = ",".join("$%02X" % m[b] for b in sorted(m))
    out.append('        .byte "%s",$%02X,$%02X,%s' % (mn, mask & 255, mask >> 8, ops))
    n += 1
out.append("        .byte 0")
open(os.path.join(os.path.dirname(__file__), '..', 'ASMOP.S'), 'w').write("\n".join(out) + "\n")
print(n, "mnemonics")

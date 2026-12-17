# Build the single-file simulator page: sbc65-fpga-simulator.html
import base64, gzip, re, struct, html
import os
HERE = os.path.dirname(os.path.abspath(__file__))
R = os.path.join(HERE, '../../') 
def gz64(b): return base64.b64encode(gzip.compress(b, 9)).decode()
def card_blocks(path):
    d = open(path, 'rb').read(); out = bytearray()
    for b in range(len(d) // 512):
        blk = d[b*512:(b+1)*512]
        if any(blk): out += struct.pack('<I', b) + blk
    return bytes(out)
def md2html(md):
    """just enough markdown for DOS_COMMANDS.md"""
    out = []; lines = md.split('\n'); i = 0
    def inline(s):
        s = html.escape(s, quote=False)
        s = re.sub(r'`([^`]+)`', r'<code>\1</code>', s)
        s = re.sub(r'\*\*([^*]+)\*\*', r'<b>\1</b>', s)
        s = re.sub(r'\[([^\]]+)\]\(([^)]+)\)', r'\1', s)
        return s
    while i < len(lines):
        l = lines[i]
        if l.startswith('# '): i += 1; continue
        if l.startswith('#'):
            n = len(l) - len(l.lstrip('#')); out.append('<h%d>%s</h%d>' % (n + 1, inline(l.lstrip('# ')), n + 1)); i += 1; continue
        if l.startswith('|'):
            rows = []
            while i < len(lines) and lines[i].startswith('|'):
                if not re.match(r'^\|[-| ]+\|$', lines[i]): rows.append([c.strip() for c in lines[i].strip('|').split('|')])
                i += 1
            t = '<table><tr>' + ''.join('<th>%s</th>' % inline(c) for c in rows[0]) + '</tr>'
            for r in rows[1:]: t += '<tr>' + ''.join('<td>%s</td>' % inline(c) for c in r) + '</tr>'
            out.append(t + '</table>'); continue
        if l.startswith('- '):
            items = []
            while i < len(lines) and lines[i].startswith('- '): items.append(lines[i][2:]); i += 1
            out.append('<ul>' + ''.join('<li>%s</li>' % inline(x) for x in items) + '</ul>'); continue
        if l.strip(): out.append('<p>%s</p>' % inline(l))
        i += 1
    return '\n'.join(out)
os.chdir(HERE)
page = open('page.html').read()
subs = {
    'CPU': open('cpu.js').read(), 'TERM': open('term.js').read(), 'MACHINE': open('machine.js').read(),
    'UI': open('ui.js').read(),
    'ROM': gz64(open(R + 'rom/ROM_FPGA48.bin', 'rb').read()),
    'FONT': gz64(bytes(int(h, 16) for h in re.findall(r'x"([0-9A-F]{2})"', open(R + 'rtl/font_pkg.vhd').read()))),
    'CARD': gz64(card_blocks('card/card.img')),
    'COMMANDS': md2html(open(R + 'DOS_COMMANDS.md').read()),
}
for k, v in subs.items(): page = page.replace('%%' + k + '%%', v)
open('sbc65-fpga-simulator.html', 'w').write(page)
print(len(page), 'bytes')

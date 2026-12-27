import re, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
cache, offsets = sys.argv[1:3]
def run(*a):
    r = subprocess.run(['docker', 'exec', 'symw', 'ipsw', '--no-color', 'dyld', *a], capture_output=True, text=True)
    return re.sub(r'\x1b\[[0-9;]*m', '', r.stdout + r.stderr)
base = {}
for image in ('SwiftUI', 'AttributeGraph'):
    text = run('macho', cache, image, '--loads')
    m = re.search(r'LC_SEGMENT_64.*?addr=0x([0-9a-fA-F]+).*?__TEXT', text) or re.search(r'0x([0-9a-fA-F]{9,})-0x[0-9a-fA-F]+.*__TEXT', text)
    print('base', image, m and m.group(1), flush=True); base[image] = int(m.group(1), 16) if m else None
    if not m: print(text[:2500], flush=True)
rows = [(i, int(o, 16)) for i, o in (l.split() for l in open(offsets))]
rows = [r for r in rows if base[r[0]]]
def one(r):
    return r, run('a2s', cache, hex(base[r[0]] + r[1] - 4)).strip().replace('\n', ' | ')
with ThreadPoolExecutor(4) as pool:
    for (image, off), text in pool.map(one, rows): print(image, hex(off), text[:900], flush=True)
if base['AttributeGraph']:
    text = run('disass', cache, '--vaddr', hex(base['AttributeGraph'] + 0x4600), '--count', '260')
    print('strings near the failing check:'); print('\n'.join(l[:200] for l in text.splitlines() if '"' in l or 'precondition' in l) or text[:600])

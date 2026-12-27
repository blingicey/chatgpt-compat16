import re, subprocess, sys
cache, offsets = sys.argv[1:3]
run = lambda *a: subprocess.run(['docker', 'exec', 'w', 'ipsw', 'dyld', *a], capture_output=True, text=True)
base = {}
for image in ('SwiftUI', 'AttributeGraph'):
    r = run('macho', cache, image, '--loads'); text = re.sub(r'\x1b\[[0-9;]*m', '', r.stdout + r.stderr)
    m = re.search(r'LC_SEGMENT_64.*?addr=0x([0-9a-fA-F]+).*?__TEXT', text) or re.search(r'0x([0-9a-fA-F]{9,})-0x[0-9a-fA-F]+.*__TEXT', text)
    print('base', image, m and m.group(1)); base[image] = int(m.group(1), 16) if m else None
    if not m: print(text[:1500])
for line in open(offsets):
    image, off = line.split(); off = int(off, 16)
    if base[image] is None: continue
    r = run('a2s', cache, hex(base[image] + off - 4))
    text = re.sub(r'\x1b\[[0-9;]*m', '', r.stdout + r.stderr).strip().replace('\n', ' | ')
    print(image, hex(off), text[:700], flush=True)

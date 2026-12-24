"""Print the essentials of an .ips crash report: exception, termination reason, asi, crashed thread frames."""
import json, sys
txt = open(sys.argv[1], encoding='utf8', errors='replace').read()
head, _, body = txt.partition('\n')
try:
    d = json.loads(body)
except Exception:
    print('No parseable crash record'); sys.exit()
print('== simulator crash')
print('exception:', d.get('exception'))
print('termination:', d.get('termination'))
if d.get('asi'): print('asi:', d['asi'])
imgs = d.get('usedImages', [])
for t in d.get('threads', []):
    if not t.get('triggered'): continue
    for fr in t.get('frames', [])[:25]:
        im = imgs[fr['imageIndex']] if fr.get('imageIndex') is not None and fr['imageIndex'] < len(imgs) else {}
        name = (im.get('name') or im.get('path') or '?').split('/')[-1]
        print(f"  {name:32s} +0x{fr.get('imageOffset', 0):x} {fr.get('symbol', '')}+{fr.get('symbolLocation', '')}")

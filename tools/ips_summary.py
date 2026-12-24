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
if d.get('asi'): print('diagnostic providers:', sorted(d['asi']))
imgs = d.get('usedImages', [])
for t in d.get('threads', []):
    if not t.get('triggered'): continue
    # For Swift retain faults, distinguish values in a loaded image from
    # heap values without dumping process memory or absolute addresses.
    for i, reg in enumerate(t.get("threadState", {}).get("x", ())[:29]):
        addr = reg.get("value", 0)
        if not isinstance(addr, int) or not addr:
            continue
        for image in imgs:
            offset = addr - image.get("base", 0)
            if image.get("base") and 0 <= offset < image.get("size", 0):
                print(f"  x{i} {image.get('name', '?')}+{offset:#x}")
                break
    for fr in t.get('frames', [])[:25]:
        im = imgs[fr['imageIndex']] if fr.get('imageIndex') is not None and fr['imageIndex'] < len(imgs) else {}
        name = (im.get('name') or im.get('path') or '?').split('/')[-1]
        print(f"  {name:32s} +0x{fr.get('imageOffset', 0):x} {fr.get('symbol', '')}+{fr.get('symbolLocation', '')}")

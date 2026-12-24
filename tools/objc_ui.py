"""Read-only UIKit availability evidence for the simulator inventory.

Run on the two original arm64 UI frameworks before replatforming. Only emit
counts for a fixed list of SDK API names. A branch that skips a reference is
evidence for review and does not prove full control-flow dominance. Inlined
checks, cached results, helper/caller checks and indirect loads may be missed.
"""
import bisect
import collections
import struct
import sys

from objc_gap import MachO


SELECTORS = set("""
imageDynamicRange automaticStyle willBegin zoomedViewController
setEntryIdentifier: setPrimaryRecipientIdentifiers: setWasSentBySelf:
participantNameByIdentifier setParticipantNameByIdentifier: setSelfIdentifiers:
setResponsePrimaryRecipientIdentifiers: setSentDate: setConversationContext:
conversationContext:didChange: showsSpinnerWhileEmpty setShowsSpinnerWhileEmpty:
topEdgeEffect bottomEdgeEffect leftEdgeEffect rightEdgeEffect softStyle
setTabBarMinimizeBehavior: setHidesSharedBackground: interactiveContentPopGestureRecognizer
configurationWithUniformRadius: fixedRadius: setCornerConfiguration: effectiveRadiusForCorner:
glassButtonConfiguration effectWithColor: capsuleConfiguration
setObscuredContentInsets: obscuredContentInsets
""".split())


def relative(bits, width):
    sign = 1 << (width - 1)
    return ((bits & (sign * 2 - 1)) ^ sign) - sign


def page(pc, word):
    return (pc & ~4095) + 4096 * relative(((word >> 5 & 0x7ffff) << 2) | (word >> 29 & 3), 21)


def pair(m, pc, offset):
    a, b = struct.unpack_from('<II', m.b, offset)
    if a & 0x9f000000 == 0x90000000 and b & 0xffc00000 == 0xf9400000 and b >> 5 & 31 == a & 31:
        return page(pc, a) + (b >> 10 & 4095) * 8


def starts(m):
    # LC_FUNCTION_STARTS is ULEB128 deltas from the __TEXT VM address.
    off = 32
    for _ in range(m.u32(16)):
        cmd, size = struct.unpack_from('<II', m.b, off)
        if cmd == 0x26:
            data, length = struct.unpack_from('<II', m.b, off + 8)
            address = m.base
            delta = shift = 0
            for c in memoryview(m.b)[data:data + length]:
                delta |= (c & 127) << shift
                if c & 128:
                    shift += 7
                    continue
                if not delta:
                    break
                address += delta
                yield address
                delta = shift = 0
            break
        off += size


def check(words, first, site, versions):
    # Examine BL availability followed by CBZ/TBZ, or CMP #0 and B.EQ.
    # Count only forward failure branches that jump over the reference.
    previous = None
    for i in range(site - 1, max(first, site - 192) - 1, -1):
        w = words[i]
        if w >> 26 != 0x25:
            continue
        helper = versions.get(i + relative(w, 26))
        if helper is None:
            continue
        major = '?'
        for k in range(i - 1, max(first, i - 9) - 1, -1):
            a = words[k]
            if a & 0x7fe0001f == 0x52800000 + helper:
                value = a >> 5 & 65535
                if 10 <= value <= 40:
                    major = str(value)
                break
            if a & 0x7c000000 == 0x14000000:
                break
        if previous is None:
            previous = 'near-' + major
        for j in range(i + 1, min(site, i + 5)):
            b = words[j]
            if b & 0x7f00001f == 0x34000000:
                dest = j + relative(b >> 5, 19)
            elif b & 0xfff8001f == 0x36000000:
                dest = j + relative(b >> 5, 14)
            elif b & 0xff00001f == 0x54000000 and words[j-1] & 0xffffffff in (0x7100001f, 0xf100001f):
                dest = j + relative(b >> 5, 19)
            else:
                if b & 0x7c000000 == 0x14000000:
                    break
                continue
            if dest > site:
                return 'skip-' + major
    return previous or 'unknown'


def report(label, path, classes):
    m = MachO(path)
    start, length, off, _ = m.sects['__text'][0]
    words = memoryview(m.b)[off:off+length].cast('I')
    slots = {va: name for name, va in m.selrefs().items() if name in SELECTORS}
    for va, (symbol, _, _) in m.binds.items():
        if symbol.startswith('_OBJC_CLASS_$_') and symbol[14:] in classes:
            slots[va] = symbol[14:]
    versions, stubs = {}, {}
    for va, size, offset, _ in m.sects.get('__stubs', []):
        for d in range(0, size-7, 12):
            target = pair(m, va+d, offset+d)
            name = m.binds.get(target, ('',))[0].lower()
            if 'isplatformversionatleast' in name or 'operatingsystemversionatleast' in name:
                versions[(va+d-start)//4] = int('isplatformversionatleast' in name)
    for va, size, offset, _ in m.sects.get('__objc_stubs', []):
        for d in range(0, size-7, 32):
            target = pair(m, va+d, offset+d)
            if target in slots:
                stubs[(va+d-start)//4] = slots[target]
    pages = {slot & ~4095 for slot in slots}
    heads = [(a - start)//4 for a in starts(m)]
    sites = collections.defaultdict(set)
    redirects = {}
    # Apply only simple same-register ADRP + LDR patterns. Ignore ambiguous
    # register reuse and control-flow joins. Counts are lower-bound evidence.
    for i, word in enumerate(words):
        if word & 0x9f000000 == 0x90000000:
            base = page(start + 4*i, word)
            if base not in pages:
                continue
            reg = word & 31
            for k in range(i+1, min(i+13, len(words))):
                b = words[k]
                if b & 0xffc00000 == 0xf9400000 and b >> 5 & 31 == reg:
                    name = slots.get(base + (b >> 10 & 4095) * 8)
                    if name:
                        sites[name].add(k)
                if b & 31 == reg or b & 0x7c000000 == 0x14000000 or b == 0xd65f03c0:
                    break
        elif word & 0x7c000000 == 0x14000000:
            t = i + relative(word, 26)
            if t in stubs:
                sites[stubs[t]].add(i)
            if word >> 26 == 5 and t in versions:
                redirects[i] = versions[t]
    print(label, 'availability stubs', len(versions), 'function boundaries', len(heads))
    versions.update(redirects)
    for name in sorted(set(slots.values())):
        totals = collections.Counter()
        for index in sites[name]:
            k = bisect.bisect_right(heads, index)
            totals[check(words, heads[k-1] if k else 0, index, versions)] += 1
        print(label, name, len(sites[name]), ' '.join('%s=%d' % pair for pair in sorted(totals.items())))
    words.release()


if __name__ == '__main__':
    # A version check for iOS 26 with the failure branch skipping index 3.
    sample = [0x52800341, 0x94000008, 0x34000060, 0xf9400000, 0xd65f03c0, 0xd65f03c0]
    assert check(sample, 0, 3, {9: 1}) == 'skip-26'
    assert check(sample, 0, 5, {9: 1}) == 'near-26'
    assert check(sample, 2, 3, {9: 1}) == 'unknown'
    assert relative(0x3ffffff, 26) == -1
    with open('data/objc_candidates.tsv', encoding='utf8') as f:
        classes = {r.split('\t')[1] for r in f if r.startswith('K\tUI')}
    for key, path in zip(('CGF', 'XPLAT'), sys.argv[1:]):
        report(key, path, classes)

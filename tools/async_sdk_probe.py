"""Compare the iOS 18 SDK call site and iOS 16 shim without linking a probe.

Run on the Xcode runner at the repository root. Output contains only code
generated from this inline generic call, AsyncIter.swift and the small thunk in
runtime2.s. The linked library's actual context size is tested separately.
"""
from pathlib import Path
import re
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[1]
THUNK = '$sScI4next9isolation7ElementQzSgScA_pSgYi_tYa7FailureQzYKFTj'
IMPL = 'cc_next_isolation_impl'
CALL = 'cc_sdk_next_caller'
SOURCE = '''
extension AsyncIteratorProtocol {
    @inline(never)
    @_silgen_name("cc_sdk_next_caller")
    public mutating func ccSDKCaller(isolation actor: isolated (any Actor)?) async throws(Failure) -> Element? {
        try await next(isolation: actor)
    }
}
'''


def compile_text(sdk, version, source, output):
    args = ['xcrun', 'swiftc', '-sdk', sdk, '-target',
            f'arm64-apple-ios{version}.0-simulator', '-swift-version', '5',
            '-module-name', f'AsyncCallProbe{version}', '-parse-as-library',
            '-O', '-wmo', '-enable-library-evolution', output, '-o', '-', '-']
    return subprocess.run(args, input=source, capture_output=True, text=True, check=True).stdout


def asm_block(text, symbol, limit):
    # Keep local labels. Stop before another global, section or function.
    match = re.search(r'(?m)^"?' + re.escape('_' + symbol) + r'"?:[ \t]*(?:;.*)?$', text)
    if not match:
        return []
    result = []
    for line in text[match.end():].splitlines():
        token = line.strip()
        if token.startswith(('.cfi_endproc', '.globl', '.private_extern', '.section', '.subsections')):
            break
        if token and not token.startswith((';', '.cfi_')):
            result.append(token)
        if len(result) == limit:
            break
    return result


def context(text, symbol):
    block = asm_block(text, symbol+'Tu', 8)
    words = [line for line in block if line.startswith(('.long', '.word'))]
    if len(words) < 2:
        return None
    value = words[1].split()[1]
    return int(value, 0) if re.fullmatch(r'0[xX][0-9a-fA-F]+|[0-9]+', value) else None


def report():
    sdk = subprocess.check_output(['xcrun', '--sdk', 'iphonesimulator', '--show-sdk-path'],
                                  text=True).strip()
    asm = {}
    for version, symbol, source in (
        (18, CALL, SOURCE), (16, IMPL, (ROOT / 'shim/AsyncIter.swift').read_text(encoding='utf8'))
    ):
        ir = compile_text(sdk, version, source, '-emit-ir')
        asm[version] = compile_text(sdk, version, source, '-emit-assembly')
        print(f'iOS {version} simulator, {symbol}')
        active = False
        for line in ir.splitlines():
            if line.startswith('define '):
                active = re.search(r'@"?' + symbol + r'"?\(', line) is not None
            if (active and (line.startswith('define ') or 'swifttailcc' in line or
                            'swiftasync' in line or THUNK in line)) or (
                    line.startswith('@') and symbol+'Tu' in line):
                print(' ', line.strip()[:700])
            if line == '}':
                active = False
        for line in asm_block(asm[version], symbol, 96 if version == 18 else 26):
            print(' ', line)

    shim = (ROOT / 'shim/runtime2.s').read_text(encoding='utf8')
    print('Hand-written dispatch thunk')
    for line in asm_block(shim, THUNK, 12):
        print(' ', line)
    required = context(asm[16], IMPL)
    supplied = context(shim, THUNK)
    native_ref = THUNK+'Tu' in asm[18]
    print(f'Native SDK TjTu reference={native_ref} standalone context={required} '
          f'thunk context={supplied}')
    if not native_ref or required is None or supplied is None:
        print('INCOMPLETE compiler output needs manual review')
        return 2
    if not 0 < required <= supplied:
        print('FAIL standalone context does not fit')
        return 1
    print('Size fits. Compare the call registers above. No runtime invocation was made.')
    return 0


if __name__ == '__main__':
    try:
        sys.exit(report())
    except subprocess.CalledProcessError as e:
        print('SDK call probe compilation failed')
        if e.stderr:
            print('\n'.join(e.stderr.splitlines()[:10]))
        sys.exit(2)

"""Compare simulator exports with the same sources excluding COVER fixtures.
Invoked only by the standalone simulator host. The extra build stays outside
work/result. Record counts, not libraries, object files or symbol dumps.
"""
from pathlib import Path
import os
import shutil
import subprocess
import tempfile

root = Path.cwd()
reference = Path(tempfile.mkdtemp(prefix='cover-reference-', dir=root/'work'))
sources = subprocess.check_output(
    ['git', 'ls-files', '-z', '--', 'apps', 'vendor', 'tools', 'shim']).decode().split('\0')
for name in filter(None, sources):
    src = Path(name)
    if src.match('shim/T_Cover*.swift'):
        continue
    target = reference/src
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(src, target)

env = {**os.environ, 'PLATFORM': 'iphonesimulator', 'EXTRA_ENV': ''}
with (reference/'build.log').open('wb') as log:
    subprocess.run(['bash', 'tools/build.sh'], cwd=reference, env=env, check=True,
                   stdout=log, stderr=subprocess.STDOUT)


def exported(path):
    return set(subprocess.check_output(['nm', '-gUj', path], text=True).splitlines())


failed = False
for lib in ('libGPTCompat16', 'libswiftObservation', 'libswiftSynchronization'):
    path = Path('build/iphonesimulator')/(lib+'.dylib')
    old, new = exported(reference/path), exported(root/path)
    removed = len(old-new)
    print(f'{lib} baseline={len(old)} current={len(new)} removed={removed} added={len(new-old)}')
    failed |= bool(removed)
raise SystemExit(int(failed))

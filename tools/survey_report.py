"""Summarize simulator type resolution, preserving unknown or mixed evidence."""
from collections import Counter, defaultdict
import csv
from pathlib import Path
import re
import sys


def report(result, originals=None):
    root = Path(result)
    def lines(name):
        path = root / name
        return path.read_text(encoding='utf-8', errors='replace').splitlines() if path.exists() else []

    inv = {}
    with (Path(__file__).resolve().parents[1] / 'gpt/missing_classified.tsv').open(encoding='utf-8') as f:
        for r in csv.DictReader(f, delimiter='\t'):
            inv[r['symbol']] = (r['strength'], r['framework'], r['plan'])
    if originals:
        for f in Path(originals).glob('*.imports.txt'):
            for line in f.read_text(encoding='utf8', errors='replace').splitlines():
                fields = line.split('\t')
                if len(fields) != 3:
                    continue
                strength, lib, name = fields
                prior = inv.get(name)
                if prior and (strength == 'W' or prior[0] == 'STRONG'):
                    continue
                inv[name] = ('STRONG' if strength == 'S' else 'WEAK', Path(lib).name, 'original')

    print('# Simulator type survey\n')
    print(' '.join(lines('survey_status.txt')) or 'No checkpoint. Startup unverified.')
    print('\n| Phase | Items | OK | Failed | Generic | Other skips | Dependency skips | Not run |')
    print('|---|---:|---:|---:|---:|---:|---:|---:|')
    summary = lines('survey_summary.txt')
    for line in summary:
        if line.startswith('total\t'):
            p = line.split('\t')
            print('| ' + ' | '.join([p[1]]+p[3:10]) + ' |')
    if not summary:
        print('\nNo final totals. Unfinished units have unknown coverage.')
    print('\n' + '\n'.join(s for s in summary if s.startswith(('S3 ', 'S5 ', 'failed S2 '))))
    counts, symbols, kinds = Counter(), Counter(), Counter()
    examples = defaultdict(list)
    for line in lines('survey.tsv'):
        row = line.split('\t', 5)
        if len(row) != 6:
            kinds['malformed'] += 1
            continue
        phase, img, index, outcome, name, details = row
        kinds[phase, outcome] += 1
        seen = set()
        for group in re.findall(r'(?:^|;)(?:miss|nullgot|nullref)=([^;]+)', details):
            for symbol in group.split(','):
                if not symbol or symbol.startswith('+'):
                    continue
                key = symbol if symbol in inv else '_'+symbol if '_'+symbol in inv else symbol
                if key in seen:
                    continue
                seen.add(key)
                strength, framework, plan = inv.get(key, ('UNKNOWN', 'unresolved', 'inspect'))
                if plan in ('null-requirement', 'null-bridge'):
                    strength = 'RESERVED'
                symbols[strength, framework, key] += 1
                counts[strength, framework] += 1
        if not seen:
            counts['UNATTRIBUTED', outcome] += 1
        if len(examples[outcome]) < 4:
            examples[outcome].append(f'{phase}/{img}/{index}')
    print('\n## Failure rows\n')
    for k, n in kinds.most_common():
        print(f'- {k}  {n}')
    for outcome, refs in sorted(examples.items()):
        print(f'- {outcome} examples  ' + ', '.join(refs))
    print('\n## Import evidence\n')
    for (strength, family), n in counts.most_common():
        print(f'- {strength} {family}  {n}')
    print('\n## Ranked symbols\n')
    for (strength, family, sym), n in sorted(symbols.items(), key=lambda kv: (kv[0][0] != 'STRONG', -kv[1], kv[0])):
        print(f'- {strength} {family}  {n}  `{sym}`')
    print('\nOne row can name several imports. A nearby NULL slot is a candidate, not proof of causation. '
          'Weak linkage alone does not demonstrate a runtime guard. The survey does not exercise UI, '
          'key paths or arbitrary generic arguments.')


if __name__ == '__main__':
    report(*sys.argv[1:])

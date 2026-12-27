"""Report standalone simulator outcomes without copying fixture log contents."""
from pathlib import Path
import csv
import json
import re

ci = Path('.ci')
ref = ci/'results/cover01/sim-result/cover_index.tsv'


def index(path):
    return {s: target for s, _, target in csv.reader(path.open(encoding='utf8'), delimiter='\t')}


def read(path):
    return path.read_text(encoding='utf8', errors='replace') if path.exists() else ''


baseline = index(ref)
rows = []
groups = []
evidence = []
for path in sorted((ci/'results').glob('cover[0-9]*/status.json')):
    status = json.loads(read(path))
    if status['state'] != 'completed':
        continue
    task = path.parent.name
    root = path.parent/'sim-result'
    request = json.loads(read(ci/f'requests/taken/{task}.json'))['inputs']
    assert request['app'] == 'chatgpt342' and 'CC_TEST_HOST=1' in request['extra'].split()
    runtime = request['runtime']
    run = str(status['run_id'])
    version = status['commit']
    build = read(root/'compile.txt')
    export = re.findall(r'^missing exports:\s*(\d+)', build, re.M)
    pending = re.findall(r'^data targets still NULL:\s*(\d+)', build, re.M)
    same = '—'
    if (root/'cover_index.tsv').exists():
        now = index(root/'cover_index.tsv')
        lost = {s for s in baseline if baseline[s] != 'NULL' and now.get(s, 'NULL') == 'NULL'}
        same = '相同' if all(now.get(s) == v for s,v in baseline.items()) else f'变化，缺失 {len(lost)}'
    outputs = []
    yes = no = 0
    red = []
    expected = re.search(r'\bCC_OS_GROUPS=([a-z,]+)', request['extra'])
    paths = [root/name for name in expected[1].split(',')] if expected else [root]
    for folder in paths:
        body = read(folder/'fixture_checks.txt')
        passed = re.findall(r'^PASS DONE (\w+) pass=(\d+) fail=0\b', body, re.M)
        failed = re.findall(r'^FAIL (\w+)', body, re.M)
        names = []
        for name, count in passed:
            yes += int(count)
            names.append(name+' '+count)
        for name in failed:
            red.append(name)
            names.append('**'+name+' 失败**')
            s = read(folder/f'selftest_{name}.txt')
            end = re.search(r'\bDONE '+name+r' pass=(\d+) fail=(\d+)', s)
            if end:
                yes += int(end[1])
                no += int(end[2])
        if expected:
            good = re.search(r'^0 failed checks\.', body, re.M) and passed and not failed
            groups.append((task,version,run,runtime,folder.name,'通过' if good else '待核对', '、'.join(names) or '—'))
        elif names:
            outputs.append('、'.join(names))
        if body:
            v = re.search(r'iOS (16\.\d+) ', read(folder/'runtime.txt'))
            if not v or v[1] != runtime:
                raise ValueError(f'{task} cannot confirm runtime for {folder.name}')
    if (root/'cover_exports.txt').exists():
        for name,old,new,removed,added in re.findall(
                r'^(\w+) baseline=(\d+) current=(\d+) removed=(\d+) added=(\d+)$',
                read(root/'cover_exports.txt'), re.M):
            evidence.append((run,name,old,new,removed,added))
    counts = f'{yes} / {no}' if yes+no else '—'
    details = '分组见下表' if expected else '、'.join(outputs) or '没有完成记录'
    result = '通过' if status['conclusion']=='success' else '失败'
    rows.append((task,version,run,runtime,result,counts,export[-1] if export else '—',
                 pending[-1] if pending else '—',same,details))

lines = ['# 独立宿主执行账本', '',
         '按 .ci/results 中已完成的运行生成。系统列来自请求，存在检查报告时再核对实际运行时。'
         '通过数和失败数只合计有 DONE 的断言。缺少报告、超时或其他步骤出错时，整轮状态以 CI 为准。'
         '缺失列来自构建检查。NULL 是共享库两个配置合计的未导出数据项。'
         '索引列按 342 的 F/A/D Swift 名称及实现逐项对照 cover01，未请求索引的轮次以横线标记。']


def table(title, head, rows):
    lines.extend(['', '## '+title, '', '|'+head+'|', '|'+('---|'*(1+head.count('|')))])
    lines.extend('|'+'|'.join(r)+'|' for r in rows)


table('运行', '请求|提交|运行号|系统|CI|通过 / 失败|缺失|NULL|索引|宿主及通过数', rows)
if groups:
    table('既有独立分组', '请求|提交|运行号|系统|组|检查|宿主及通过数', groups)
if evidence:
    table('同源构建的全部模拟器导出对照', '运行号|库|去掉本次测试源|当前|移除|增加', evidence)
Path('gpt/COVER_runs.md').write_text('\n'.join(lines)+'\n', encoding='utf8')
print(len(rows), 'runs,',len(groups),'groups,',len(evidence),'export comparisons')

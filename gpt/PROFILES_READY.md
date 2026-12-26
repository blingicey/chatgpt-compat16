# 多应用配置

基础提交 `7e34eab`，中继 `196_profiles` 已推送。默认应用为 `chatgpt328`。配置已经可以用于 JOB B，CI 结果另见 STATUS。

## 新增应用

1. 复制 `apps/chatgpt328/app.env` 为 `apps/<app>/app.env` 并逐项核对。APP_ID 等于目录名，BUNDLE 为包含 .app 的目录名，EXE 为主程序文件名，BUNDLE_ID 读取 CFBundleIdentifier。可选 VERSION 与 CFBundleShortVersionString 一致。ASSET_TAG 指向私有仓库的 release，文件名固定为 orig.ipa。Claude 的目录为 claude，标签为 claude-1.261223.19。
2. BINARIES 用双引号包住以空格分开的 K=相对路径，路径从 .app 内算起，用斜线，须包含主程序。键可自行命名。配置文件每行一个常量赋值，不用变量展开，文件名和路径不含空格。用 `python3 tools/app_profile.py --app claude --json` 验证并查看解析结果。
3. 在树外的分析副本使用 macho_scan.py 和 missing3.py，或直接读取已有 imports.txt。将每个 K 的人工复核结果放入 apps/<app>/data/genuine_K.tsv 和 relocated_K.tsv。空表也要保留。运行 patch_bin.py 生成 report_K.txt。仅提交清单和文本报告。可在仓库根目录使用以下 Bash 命令，APP_DIR 指向树外的 .app。

```bash
set -euo pipefail
export APP=claude
source tools/app_profile.sh
mkdir -p ".ci/local/$APP"
for kv in $BINARIES; do
  k=${kv%%=*}
  python3 tools/patch_bin.py "$APP_DIR/${kv#*=}" ".ci/local/$APP/$k.patched" \
    "$APP_DATA/genuine_$k.tsv" "$APP_DATA/relocated_$k.tsv" --report "$APP_DATA/report_$k.txt"
done
```

4. 运行 `python3 -m unittest gpt.test_profiles`。该测试检查每个 profile 的键与 TSV、报告一一对应。对新增的同名类型、强函数、弱导入和数据描述符单独审计。所有应用共用一套库，避免给同一符号提供冲突实现。

## 选择应用

- 在仓库根目录设 APP，或给工作流传字符串输入 app。build.sh 和 build.yml 的 aliases.py、gen_stubs.py、缺失导出及 NULL 清单始终取 apps/*/data/report_*.txt 并集。直接运行两个生成器时也默认取并集，末尾可传显式报告路径做独立分析。build.yml 的 api_run 选择对应应用的 ObjC 扫描结果。gpt/check_exports.py 保留 328 固定基线及 37 个 NULL 描述符检查。
- sim.yml / sim_run.sh 和 ref.yml / ref_run.sh 按配置取原包、校验版本并选择应用。模拟器测试指定 taps=none。CC_TEST_HOST=1 通过 test_host.sh 启动独立宿主，不取原包。survey_run.sh 和 sim_report.py 继承 APP。参考运行仅面向已有项目诊断流程。
- `python3 tools/objc_gap.py app "$APP_DIR" --data "$APP_DATA/objc_app_objc.tsv"` 另扫描未打补丁的内嵌框架。apiscan.yml 运行 objc_new_api.py 和运行时差异检查。对返回的 api 目录执行 `python3 tools/objc_gap.py cand api/rt/api_app.tsv.gz api/rt "$APP_DATA/objc_app_objc.tsv" --tsv "$APP_DATA/objc_candidates.tsv"`。可选 --inc 输出到本地文件复查。objc_ui.py 读取所选应用的候选表。ifaces.yml 只导出所选应用的目标。gpt/classify.py 接受 app_dir dl_dir ifaces_dir，写入所选应用数据目录，不改写 328 的固定测试基线。
- PowerShell 7 的 make_ipa.ps1 用 -App，其次 APP，默认 328。旧调用 `./tools/make_ipa.ps1 -Tag s13 -Dl <dir> -Patched <dir>` 仍选择 328。其他应用加 `-App claude -Src <Payload目录>`，明确传 -Patched，-Dl 指向三库所在目录。compat_plist.py 用 --app 或 APP，--check 只读校验。输出位置应在仓库及原包外，已有同名 IPA 不会覆盖。

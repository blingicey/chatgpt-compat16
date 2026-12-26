STATE: WORKING

Phase 2 已开放，合并 398fd64，开始重打补丁和联合构建。Phase 1 已交接，wip/gpt-claude，基线 9a9b704。详见 HANDOFF_claude.md。当前产物不可打包。

- apps/claude 选 MAIN、GMAPS、BRIDGE、LINK，四套 genuine、relocated 和 report 已生成。补丁副本复查 14,562 个导入。Sentry 空壳和扩展不随包。
- gpt/claude_survey.md、claude_runtime.md、claude_kit.md 和 claude_classification.tsv 已完成。verify_claude.py 离线通过 1,742 行、1,726 个名称。P0/P1 新增 36/168 项按族实现，实际别名、布局和调用待验。
- cb001_build 51914906746 首次失败已修。cb003_build 51915131363、cb005_build 51915910972 编译成功。旧 ChatGPT 目标 758 F/A、0 桩、0 缺失导出。合并前对 Claude 单查仍缺 344 个必要导出。
- cb002_host 51915112798 初版 44/44。cb004_host 51915636237 扩充版 iOS 16.4 独立宿主 53/53，四份 DONE 和 fixture_checks 已核对。未启动 Claude，未验证首屏或真机。
- 合并后先处理 MAIN 残留的 libswiftXPC、libswift_math、libswift_signal 强加载并核实 GMAPS 的 GLKit。重打四个映像、检查联合构建与所有别名、桩、弱数据和 WP。再做 app=claude 未登录首屏与界面，回归 c、d、g、h，更新交接和设备包步骤。

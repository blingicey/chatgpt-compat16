STATE: WORKING

Phase 2 · 398fd64 已合并 profiles。基线 9a9b704，Phase 1 交接 7283e2b。尚未验证 Claude 首屏或设备。

- 四个映像已从原件重打和复查 14,562 个导入，新增 XPC、_math、_signal 弱加载。GMAPS 的 GLKit 等实际运行时复核。Sentry 空壳及扩展不随包，打包步骤见 gpt/claude_package.md。
- cb007_build 51917579094 成功。联合 9 份报告，旧目标与 Claude 的缺失导出均为 0。一次核对 934 个同址别名、83 个直接导出、3 个 WP 来源、90 个 P2 桩和 257 个未导出数据。P0/P1 无桩。
- cb008_launch 51917795420 通过中继请求 app=claude、无点击正常启动。cb009_host 51917922564 触发 Swift 6.1.2 自测泛型约束编译器错误，改为分开核对关联类型，cb012_host 待回传。cb010_build 51917991298 取件失败，cb011_fetch 按原 run 重新取件。
- 下一步按实际诊断修正，核对未登录界面和 c、d、g、h 独立宿主。未制作 IPA。

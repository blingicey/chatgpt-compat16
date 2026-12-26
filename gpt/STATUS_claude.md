STATE: WORKING

Phase 2 · wip/gpt-claude · profiles 合并 398fd64。当前不可打包，未验证首屏或真机。

- 四个映像已重打，原始 14,562 个导入已复读。MAIN 新增三条弱加载、一项 swift_getGenericMetadata 绑定、一个带结构检查的六项参数包适配。当前 1,743 行，1,727 个不同符号。详见 HANDOFF_claude.md 和 gpt/claude_survey.md。
- cb007_build 51917579094 首次联合成功，cb010_build 取件失败后经 cb011_fetch 取回 51917991298，cb017_build 51921029849 和 cb021_build 51922535176 成功。最新 934 个同址别名、84 个直出、3 个 WP 来源、90 个 P2 桩、257 个未导出数据。P0/P1 无桩，四个映像缺失导出均为 0。
- cb008_launch 51917795420 进入 WiredAppScope，Optional 元数据构造空指针。cb016_pack 51920119231 进入 ChatFeatures 实例化，旧运行时把长度 6 当元数据指针。cb020_shape 51921853923 已按标记调整重新测试，等待回执。
- cb009_host 51917922564 触发 Swift 编译器错误，拆分关联类型断言后 cb012_host 51918345114 通过 56/56，含 GLKit 和 WP。cb014_c 51919550300 通过 60/60，cb015_d 51919817891 通过 85/85。cb013_g 51918457845 有 6 项失败，cb018_g 51921142487 原样复验通过 98/98。cb019_h 51921262507 通过 138/138。cb022_c 和 cb023_d 在加载元数据适配后复查。
- 继续按中继实际日志处理，限未登录界面。打包步骤见 gpt/claude_package.md，未制作 IPA。

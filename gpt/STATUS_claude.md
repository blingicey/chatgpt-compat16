STATE: WORKING

## JOB E · Claude 1.261223.19 · iOS 16.2 下限

合并起点 395c72d。设备构建 ce005_device 51937729761 / be09b9b 通过。三库保留两个父构建的全部导出，1,160 个 F/A 均非桩。原 90 项 P2 审核见 claude_p2_media.tsv 与 claude_p2_services.tsv。功能降级和系统调用路径仍待运行时复核。

四份报告复跑一致。16.2 比 16.4 少解析的强绑定从 137 处降至 0，强加载缺口与 unexpected_null 均为 0。两侧各 13 处 libSystem 仍待宿主探针。已加强六项参数包检查并适配 TapeJSONDecoder。尚未验证本轮未登录界面，暂不用于打包。

## JOB B · 历史状态

JOB B · wip/gpt-claude · Claude 1.261223.19 · profiles 合并 398fd64 · 最终兼容库源码 8e78c5e。

- 交给 lead 的设备库为 cb040_device，run 51934464569。路径 `.ci/results/cb040_device/gptcompat16/iphoneos/`。按 [打包步骤](claude_package.md) 处理 MAIN、GMAPS、BRIDGE、LINK，嵌入同一构建的三库，核对原应用组。四份补丁和报告已复验。合并其他 profile 后需复查联合导出。
- iOS 16.4 未登录首屏通过。cb039_welcome 51934448195 与设备库同源，启动标志切换至正常欢迎页，22 次参数包解析均成功。早一版 cb034_welcome 51931213359 同样通过。cb035_welcome_cycle 51931951190 前后台切换后为同一进程，场景自测 3/3，最终截图为欢迎页。三次均未见崩溃或 trap。精简签名的错误页另测 Try again 激活成功，未进入登录或外部页面。
- cb038_host 51934430634 四组 Claude 自测 56/56。共享回归 c 51923194748 通过 60/60，d 51923212897 通过 85/85，g 51921142487 通过 98/98，h 51921262507 通过 138/138。g 首次 51918457845 有 6 项失败，原参数复验通过。各次提交及负结果见 [交接](../HANDOFF_claude.md)。
- 14,562 项导入已复读，1,743 条分类。四映像必要导出缺失 0，P0/P1 无桩。仍有 90 个 P2 陷阱和 257 个未导出数据目标。未验证登录、可选功能、设备签名或 iPhone XS Max 上的 iOS 16.6.1。未制作 IPA。

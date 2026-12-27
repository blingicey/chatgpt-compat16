STATE: WORKING

基线 `wip/int` 00624bd。s16 的 composer 按换行符固定高度。s17 的独立 `composerlong` 用例包含初始单行、渐增、软折行、无分隔符长串、NSItemProvider 多段粘贴和删回一行。应用进程用已知映像的真实 MessageInputUITextView，宿主用系统对照。仅模拟器编译，外层是独立的 SwiftUI 与 UIKit 控件，不接触登录态。初始三轮 01 / 02 / 03 等待中继结果。

静态核对 342 / 328。代表层函数 +0xe81b64 / +0xdc9fb4 返回 CGSize?，双行布局 +0xcff960 / +0xc54814，+0x7d14968 / +0x76d58dc 是文本视图上与听写状态相关的可选高度，未处于流式听写时为 nil。未采用第三方代码。两版十件原始 Payload 已重打，报告与摘要对照 s16 一致。设备行为未改，未制包。

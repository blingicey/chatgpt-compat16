STATE: DONE

## JOB A · profiles / 342

- 196_profiles 已由中继推送 7e34eab，说明见 [PROFILES_READY.md](PROFILES_READY.md)。328 的 17 个原始数据文件按 LF 与 9a9b704 一致。197_profiles_build → 51914869544（971e2bb）设备构建 4,532 个导出与 51898727447 完全一致，758 个 F/A，桩和缺失导出均为 0，238 个 NULL 集合不变。328 独立宿主 198_profiles_c 51914886321 60/60、199_profiles_d 51914902981 85/85、200_profiles_g 51915067594 98/98、201_profiles_h 51915977232 138/138。
- 342 五件均已从原始导入复核。23 条强制改绑，2 条 POSIXErrorCode 转向 Darwin。报告及逐符号处理见 docs/imports342.md、symbols342.tsv、media342.md、split342.md、objc_gap.md。设备库 206_device_shape 51917444537（33c42dc）通过，双应用 818 个 F/A、0 桩、0 缺失，旧导出全部保留。203_api 51916443566 返回 ObjC 对照表。202 宿主启动失败，无断言。204/205 编译错误已改。
- 207_objc_control → 51917461120 负对照 1 通过、9 失败。208_host_shape → 51917476886 启用实现后 objc342 19/19、ui342 14/14、vision342 9/9，std342 8/9，cancel 拒绝失败。209_objc_inventory → 51917672577，54/54。20 个已审查缺口仍列出，未审查项和 ABI 错误均为 0。
- 210_final_build → 51918392946 通过。补充同步取消后 213_cancel_build → 51919067458（928cda5）通过，4,830 个导出保留全部旧导出，0 桩、0 缺失。214_cancel_host → 51919446917，四组新增自测 52/52，取消断言通过。
- 最终宿主 215_final_c 51920297489 60/60，218_final_h 51921538350 138/138。216_final_d 51920330827 中 async 超时，219_final_d 51921822803 同参数复验 85/85。217_final_g 51920470171 的 sectionmenu 超时，其余 94 项通过。
- 220_final_g 51922396928 的 sectionmenu 4/4，tabdescriptor 超时。222_final_g 51923853988 整组 98/98。三次超时未定因。
- 221_welcome 51923075716，iOS 16.4 模拟器首屏为欢迎页，无崩溃或 trap。223_final_a 51924645112 183/183，224_final_b 51924663159 256/256。225_final_e 51926711128 裸启动 60 秒仍在欢迎页，226_final_f 51927104989 139/139。应用进程四次均未见崩溃、trap 或缺符号日志。
- **可以交给 lead 制作真机验证包。** [HANDOFF.md 的 342 节](../HANDOFF.md#342) 列出精确命令和输入。暂拟 s14，五件补丁取 .ci/local/chatgpt342，三套设备库取 213_cancel_build。若与 JOB B 合并后换库，应复核合并产物。
- 未制作 IPA，未在 iOS 16.6.1 arm64e 真机验证。范围限未登录兼容性。Vision 分割返回空结果，部分图表仅占位，Metal 3.2 特效、文字绘制、工具调色板和无障碍行为存在降级。弱空路径不保证所有间接入口均受保护。

## s13 Codex 输入焦点，2026-12-26

代码 `3e94771`，设备库构建 51898727447 通过。[HANDOFF.md 的 s13 节](../HANDOFF.md) 记录了复现、各次 CI 结果和真机日志判读。没有改动 data，沿用 s12 的应用补丁。没有制作 IPA。

**回归未完成，不能标为全绿。**

1. 未确认 CI 在启动真实应用前已隔离厂商网络，现有脚本可能让应用自动联网。未获临时限制 CI 出站的授权，未启动 a、b、bare、f。独立宿主补充测试各复验一次仍有失败，a 的 51903495151 涉及 obs、obssheet、scroll，b 的 51903174743 涉及 obsnav、targets，f 的 51903806342 为 tabreplacement 超时。
2. g 组 51900063357 为 97/98。obspressure.burst 最终值为 180，延后 3 次共 173 ms，超过 2 次上限。未列入已知可复验项，未重跑。c 组 51899020180 为 60/60，d 组 51899354121 为 85/85。c、g 的 wait/dump_at 分别用了 125/119、131/125 秒，s12 为 133/127、130/120 秒。未获得额外复验许可。

已修复 onChange 取到旧闭包的问题，51896169358 为 16/27，51896342041 为 27/27。h 组 51898904640 为 138/138，诊断 51900312085 为 55/55。含两次开关对照的 15 个独立宿主场景均收到了键盘 didShow，未复现真机症状。没有加主动抢焦或强制刷新的补救逻辑。如果 s13 仍失败，需保留新进 Codex、单击、切到桌面再返回这一段的 GPTCompat16.log。

---

## s11 推送兼容性复核，2026-12-26

**仅剩两组应用进程回归。** 需要确认 CI 已在应用启动前隔离对厂商的访问，或明确授权仅在这两个一次性托管作业中使用临时出站限制。现有 `tools/sim_run.sh` 直接启动应用，历史记录表明它能自动联网。独立宿主 163_offline 显示 `sandbox_init` 在 iOS 16.4 模拟器缺少 `libsandbox.1.dylib`，应用进程隔离未生效。已撤回该模拟器实验，未修改 CI 网络，也未提交会启动应用的两个请求。隔离确认后按 `149_life` 和 `150_general` 的原始 extra、wait、dump_at、taps 运行 sim.yml，标签分开。原输入分别为 236/230 秒和 260/251 秒，均为 taps=none。核对全部断言和推送日志后更新状态。

基线 `3ab0270`。[Codex 首页崩溃独立意见](codex_crash_opinion.md) 先行交付于 `69560ab`。首查 trait 后的环境键路径写入与析构读取偏移，尚无足够证据断定 ABI 错位。本轮未修改该路径。

[推送接口审计与日志判读](push_audit.md) 涵盖应用真实选择器、弱符号、扩展缺失及应用代理转发。原始 iOS 16.4 宿主已提供 12 个 UN 类、注册与注销、授权、角标等接口。没有证据支持替换系统实现、伪造 token 或更改权限。保留受判空保护的 ActivityState.pending。未修改打包、签名、plist 或负责人文件。

`shim/Push16.m` 记录授权、实际 aps-environment、注册及注销、token 长度、失败域和代码、接收与响应。只读快照区分系统当前保留的远程通知与本次启动进入应用的回调。未主动请求权限、注册、触发推送或改变完成回调。`shim/T_Push.m` 只在独立模拟器宿主运行，用合成输入验证各路径。

| iOS 16.4 自测 | 修前 | 修后 |
|---|---|---|
| 系统 API、注册与投递诊断、重复赋值、快速转发、隐私 | 157_push_before 38/51 | 158_push_after 51/51 |
| 追加授权展示设置、有效权限及通知中心只读计数 | 159_push_snapshot_before 59/63 | 160_push_snapshot 63/63 |
| 追加完整消息转发和直接代理优先 | 161_push_adaptor_before 65/66 | 162_push_adaptor 66/66，163_offline 复验 66/66 |

三个修前请求均按预期失败。各次包含前面已通过的断言，不累加。推送实现和自测最终版本为 `aff401e`。164_device 在 `5ddd5e0` 上通过 build.yml，757 个 F/A 目标均有实际实现，缺失导出、陷阱桩、设备测试入口均为 0。未导出数据恰为 201 个弱符号及 37 个保留描述符。

独立宿主以外的 APNs 服务、应用后端登记、真机下发及通知富内容均未验证。未登录、未尝试访问登录后页面、未创建 IPA。

---

## R5 日常聊天兼容性审计，2026-12-25

基线 `7d6687c`。对照 `gpt/missing_classified.tsv`、`data/report_*.txt` 与现行 shim，按用户影响排序。相同机制的重载合并为一项。核对五份报告的 F/A/D 条目，CGF 1346 条、XPLAT 93 条、MAIN 89 条、EXP 10 条、FIN 3 条。CGF 指主应用框架，MAIN 指主程序。FIN 的三个运行时符号无独立用户界面。页面名除符号明确指出外均为可能受影响的场景，导入不能证明具体页面一定调用，合成界面不代表真机实测。范围不含登录、Metal 效果、Map 和已有等价实现的 API。

本轮保留 13 项修复，26 项或部分行为列为 left。按行列出修前失败和修后通过的测试组。较早的请求同时含尚未修复的基线用例，不能把某组通过视为整次请求成功。未更动冻结文件、原有断言和时间限制。

### 最终回归与交接

- 设备代码提交 `dd60539`，14:49 本地时间发出全部三项指定请求。两组应用进程输入逐项比对了 extra、wait、dump_at、taps，只变更运行标签。
- 149_life 对应 127_life，22 组 183 项全过。150_general 对应 128_general，21 组 256 项全过。两次合计执行 439 项，其中有重复覆盖。两组 stderr 未见崩溃或失败标记。
- 151_device 的 build.yml 成功。754 个目标均有实现，桩和缺失导出均为 0。未提供的数据项恰为 201 个弱导入及 37 个保留 NULL，保留项导出 0，设备库中无测试入口。与 129_device 比对，去掉行列号后编译告警种类未增加。
- 152_verified 在同一提交上通过 15 组 134 项。tabreplacement 在界面赋值到首帧等待之间延迟约 58 秒，未执行断言即触及原 8 秒时限。153_verified 相同输入复跑时 tabreplacement 5/5，本轮 13 组修复用例 124/124。原有静态 tabs 的 select1、select2 仍显示第一页，该组在 150_general 和 152_verified 均为 6/6。这两次合跑均有失败，未放宽检查或时限。
- 154_tabs 单独复查通过，tabs 6/6、tabrows 4/4、tabreplacement 5/5。两次合跑的间歇失败原因未定。提交 `b4c3886` 相对 `dd60539` 仅更新本文件。
- 保留未解决场景的严格专项检查 tabidentity、tabnative、spokenlabels、searchpresentation，分别见 05b、07c、14。这些用于复现限制，不包含在通过的测试计数里。未尝试访问登录后页面，未打包 IPA。

### 交付判断

指定回归、设备库构建和本轮修复对应检查均有通过记录。建议将 `dd60539` 交给负责人用于下一次设备构建。设备端优先复核聊天卡片尺寸、选区高亮及标签切换。分节结构与动态标签键路径基于模拟器可验证的类型和字段读取，无法识别时保留整体视图或位置标识。实际登录后界面、VoiceOver 朗读和设备上的转场时序尚未验证。

### 内容与状态

- 01 left · CGF 图表 / 对话数据分析、股价、站点流量 · ChartGuard/ChartPlaceholder 的四类图表显示不可用提示，iOS 16 无法安全解码参数包。G_Charts 的扇形、角度查询、部分坐标轴与溢出策略仍缺失。
- 02 fixed · CGF 列表分组 · Containers17 的 ForEach(subviews:/sections:) 现在分拆直接静态 TupleView，过滤空项，按槽位区分标识，分节核验三种字段类型后保留页眉、内容和页脚。131_before 失败 3 项 → 134_more 4/4 → 136_binding containerrows 6/6 含两项回退保护。
- 02b fixed · CGF 列表分组 · 静态子项和分节在视图类型擦除前读取自身的 containerValue，保持页眉、内容、页脚相互独立。140_rowvalues 失败 6 项 → 141_replacement、142_interactions、143_visibility containervalues 6/6。
- 03 left · CGF 其他容器 · 动态或不透明子树仍整体传入，无法可靠导出内部标识与深层包装的容器属性。G_Layout 的新版 _makeLayoutView 显式默认入口给空输出，普通 iOS 16 Layout 仍由系统布局，CGF、EXP 的 UIViewRepresentable 布局选项为零。
- 04 fixed · CGF 图片和卡片 · SwiftUIView.containerRelativeFrame 的三种重载按所在 UIScrollView 可用尺寸和指定轴计算，随容器调整尺寸。132_beforeui 失败 8 项 → 136_binding relativeframe 8/8。
- 04b left · CGF 容器尺寸 · 滚动视图外仍沿用自然尺寸，未推测窗口、分栏或导航栈的可用边界。
- 05 fixed · CGF 动态标签页 · Tabs18 通过原 ForEach 的类型匹配键路径区分页，防止同一位置的新页继承旧页编辑。132_beforeui 重排串页，141_replacement 换页失败 3 项 → 142_interactions tabreplacement 5/5、tabrows 4/4、tabs 6/6。
- 05b left · CGF 动态标签页 · 138_native 的 tabidentity 与纯 iOS 16 tabnative 对照均在重排后丢本页局部状态（move、return）。已保留两个严格检查，无法在局部安全迁移 SwiftUI 内部状态。取不到类型匹配的键路径时仍沿用位置。
- 06 fixed · CGF 消息链接 · Misc 的 URL 与 URLComponents 宽松模式只修复裸 %，保留已有转义和分隔符，严格模式拒绝空格与坏转义。131_before 失败 7 项 → 134_more 14/14 → 135_pages 新增严格空格用例失败 → 138_native links 24/24。
- 07 fixed · CGF、XPLAT 无障碍 · SwiftUIView 条件标签、提示、值与标识符在关闭时不再覆盖原值，Animation17 的标签构建闭包支持 Text。136_binding 9 个兼容断言失败 → 137_labels labelinputs 26/26 含 9 个原生对照。
- 07b fixed · CGF 无障碍 · accessibilityHidden 在 isEnabled 为 false 时不再强制显示元素。143_visibility 失败 2 项 → 145_forms 与 146_transitions labelhidden 5/5，核对隐藏、显示、无覆盖三种原生输入。
- 07c left · CGF 无障碍 · 复合视图标签无法转成 Text。133_fixtures 的 spokenlabels 读不到系统无障碍树，原生按钮亦缺失。保留完整检查，已验证修饰符，未验证实际朗读。
- 08 fixed · CGF 富文本 · G_TextItem 构造的菜单配置保留调用方的 UIMenu 和自定义 UIView 预览，默认预览不强加视图，和配置一起释放。134_more 失败 5 项 → 135_pages textmenu 7/7。
- 08b left · CGF 富文本、图片 · iOS 16 缺 UITextItem 提供者，content 返回空 tag，系统不自动显示新版文本菜单。自适应图文符号只保留描述，Tabs18 的 textRenderer 按普通 Text 排版，定制绘制缺失。
- 09 left · CGF 图片与按钮 · SwiftUIScene 缺资源时可能为空图或透明色，资源的环境适配不完整。Glyph16 只替换部分新系统图标，造型有差异。
- 10 left · CGF 设置与购买 · StoreKitCompat、G_StoreKit、G_Storefront 和 G_ApplePay 的部分优惠、续订、价格与币种字段为空，部分地区取 Locale，全量状态为空，召回优惠和延期支付不可用。
- 11 fixed · CGF 相对时间 · G_Date 将句首、句中、独立和列表的大小写上下文传入系统日期格式器。134_more 句首失败 → 135_pages datecontext 6/6。
- 11b left · CGF 低频数据 · G_HealthKit 的心电图电压序列为空，FinanceKit 不可用，AppDistributor 固定为 App Store，G_Date 窄格式按短格式显示，G_Calendar 闰月沿用月份标记。

### 交互

- 12 fixed · CGF、XPLAT 输入区 · ObjC17 按自定义 UITextInput 给出的有效矩形绘制默认高亮，退选、停用、移除即收回，不接管原生控件。131_before 失败 2 项 → 133_fixtures selection 8/8。
- 13 left · CGF 编辑区 · Misc17 的 TextField(selection:) 只同步文本，onKeyPress 不回调。自定义选区拖柄、写作工具、预测、数学输入与新键盘布局选项没有完整系统支持，不能安全指定通用第一响应者。
- 14 left · CGF 搜索 · 原生搜索框保留文本输入，但不跟随 isPresented 自动展开或回写。132_beforeui 失败 4 项，142_interactions、144_chat、146_transitions 均复现取消后再激活会多回写一次关闭。147_search 五步断言通过，但日志显示重新激活期间控制器又关闭再打开，148_chatcheck 加载超时。已撤回候选改动，保留 searchpresentation 严格检查。
- 15 fixed · CGF 图片查看与拖动 · GestureRepresentable 的协调器和创建期转换器经同一弱锚点取得已安装手势，局部和全局位置、平移速度与位移可用。131_before 失败 4 项 → 133_fixtures gesturelocation 7/7。
- 16 left · CGF 缩放和旋转 · GestureRepresentable 自定义命名坐标空间按局部处理，应用自设 delegate 时区域筛选有限。Misc17 手势起点、锚点与速度使用默认值。
- 17 left · CGF 消息列表 · Scroll 对混合条件行的强类型 ID、尚未实例化的吸附目标及默认锚点只能尽力匹配。CoordinateSpaces 的滚动轴空间不独立，GeometryProxy.bounds(of:) 返回 nil。本轮冻结滚动代码。
- 17b left · CGF 对话 UICollectionView · Private16 仅在系统缺少自动偏移修正和动画改目标两个入口时补空实现，127_life 两者均为系统实现。ObjC17 的分轴回弹、滚动转交父级无效，滚动或缩放动画状态按 UIKit 状态估算。
- 18 left · CGF、XPLAT 侧栏与导航 · Tabs18 和 ObjC17 将新标签结构映射到旧标签栏，没有独立搜索角色、分组侧栏体验。移除默认工具项无效，受可用性条件限制的非 ToolbarItem/Group 内容可能为空，按对象导航转为布尔呈现。
- 19 left · CGF 分享与导出 · fileExporter 只取第一个类型，取消无独立通知。G_Transfer 的动态建议文件名被忽略。
- 20 left · CGF 语音 · CompatObjC/ObjC17 的进程静音、静音时说话检测和高级音频压低不可用，AVAudioFile.close 无动作，isOpen 固定为真。
- 21 left · CGF、XPLAT 拍照与选图 · 旋转协调器固定竖屏 90°，连接仅支持直角，硬件快门事件与高速、零延迟拍摄不可用。Batch5 连续选择退为普通或有序选择，模式、部分编辑限制、边缘间距无效，Live Photo 裁剪仅存值。AVPlayer.videoOutput 无输出，采集 controls 为空。
- 22 left · CGF 内嵌网页 · ObjC17 按名称隔离的 WebKit 存储退为内存存储，删除接口不可用，跨启动不保留。
- 23 left · MAIN/CGF 系统搜索与快捷指令 · AppIntentsCompat、G_AppIntents 和 Misc 的 Spotlight 索引写入删除、控制中心刷新无效，部分图标、元数据、依赖与文件类型退为默认，影响系统入口。
- 24 left · CGF 刷新和状态 · SwiftUIObs 的活跃状态、动画偏好使用默认值或系统减弱动态效果，ObsDyn/SwiftUIScene 部分更新需重建视图，局部状态可能重置。自定义 Transaction 键取默认值，动画完成回调按估计时间触发。
- 25 left · 其他低频路径 · UIUpdateLink 各阶段共用显示刷新，CarPlay 部分选择无动作，G_Pencil 降级为旧笔型，部分诊断无数据，计步速度不可用，健身会话类型默认，活动暂停及虚拟手柄隐藏只存值。G_Codable 的 128 位整数兼容范围有限，G_vImage 限同尺寸零偏移，旧异步迭代路径缺新隔离语义。

### 外观与反馈

- 26 fixed · CGF、XPLAT 主题设置 · UIKitTraits 修改集合时继承系统和自定义值，仅在深浅色配置增删或变更时更新覆盖，避免无关更改清空 UIView 和 UIViewController 样式。132_beforeui 失败 6 项 → 133_fixtures traitvalues 10/10。
- 27 left · CGF 主题、图片与文字 · 自定义 trait 不随视图树传播，通知限部分系统属性。HDR、活动外观、排版语言及部分环境键只存值或返回默认值，色彩混合及样式降级。
- 28 fixed · CGF 表单 · SwiftUIView.labelsVisibility(.hidden) 调用 labelsHidden，保留 Toggle 可操作性及其他标签的普通显示。137_labels labelvisibility 隐藏断言失败 → 138_native 6/6。
- 28a left · CGF 弹层与列表 · labelsVisibility(.visible) 不强制覆盖上层隐藏，presentationSizing、部分容器背景、列表节间距、层级与导航指示不生效，safeAreaPadding 采用固定默认值，弹出箭头方向近似。搜索无结果的说明为英文。
- 28b left · CGF 列表及菜单 · ObjC17 的行透明度、图片描边、菜单选中图、文本边框、分页进度及空态对齐/背景退为默认或空，图像区域语言、场景位置和辅助动作分类不生效。
- 29 left · CGF 视觉反馈 · 自定义转场与缩放、关键帧、弹簧、模糊及数字过渡近似，符号动画退化。滚动裁剪、指示器闪动、部分焦点及悬停效果缺失，按钮形状和超大尺寸降级，触觉及无障碍播报优先级有限。

---

## R4 滚动兼容性复核，2026-12-25

基于 `wip/lead` 的 `e743a15`。仅处理滚动兼容性，未执行登录流程。修前 `aa5bddc` 只加测试和模拟器测量计数。修后 `a564e53` 通过专项、两组应用进程回归和设备库构建。之后仅更新本文件，未制作 IPA 或部署真机。

| 编号 | 改动或暂缓原因 | 修前请求 | 修后请求 |
|---|---|---|---|
| R4-1 | 底边静止触摸期间保留原偏移，抬起且未移动时再跟随增长 | 124_before | 125_after、126_focus |
| R4-2 | 同一视图只在离窗前已贴边且回来时偏移未变的轴上补偿尺寸变化 | 124_before | 125_after、126_focus |
| R4-3 | 仅在同次手势的 viewAligned 动画实际抵达目标后，按真实行框补采 ID | 124_before | 125_after、126_focus |
| R4-4 | 跳过不改变几何的重复通知，纯位置读取不订阅逐行测量，保留换行和布局更新 | 124_before | 125_after、126_focus |
| R4-5 | 暂缓。混合栈展平后缺少可信的应用 ID，保留原诊断 | — | — |

**专项对照**　iOS 16.4 模拟器的 124_before 为 16/24，125_after 和移除临时跟踪后的 126_focus 均为 24/24。

- `scrollanchor` 从 9/12 到 12/12。静止触摸期间保持 700 pt，松开后到 820 pt，再增长到 880 pt。离窗增长后从 880 校正至 1,000 pt。已拖动、离窗后改动、仅初始锚定分别保持 255、222、700 pt。
- `scrollsettle` 从 4/7 到 7/7。两种修饰器顺序下，实际对齐到 160、240 pt 后，绑定从 3、5 更新到 4、6。外部移动到 290 pt 不改写 ID。126_focus 还确认中途发出新命令后 ID 为 12、偏移 480 pt，旧动画未回写。
- `scrollmeasure` 从 3/5 到 5/5。移动前后各一次重复几何通知，实际行框转换均从 12 次降到 0。移动及等尺寸换行仍各测量 12 次，换行后可见 ID 为 4、5、99、7。布局、阈值和监听器变更仍会重新取样。

**R4-5**　iOS 16 的通用路径可只留下 SwiftUI 内部标识。104_typed 实测 12 行中可识别的 ID 为 0，117_after 的混合栈记录了两类内部标识。
混合栈无法直接复用单个 ForEach 的键路径。按行序猜 ID 可能跳错行，保留原栈又会移除监听器需要的探针，未手工重建 TupleView 或 Group。

**最终回归**　以下请求与 126_focus 均为 `a564e53`。两组应用进程的测试列表、附加参数、等待及采集时间与指定输入一致，所有模拟器请求均为 `taps=none`。

| 请求 | 结果 |
|---|---|
| 127_life（118_life 输入） | 22 组 183/183。含 scrollintent 16/16、targetmotion 5/5、rowalign 5/5、rowidentity 9/9。前后台状态值均为 37，重置 0 次。 |
| 128_general（119_general 输入） | 21 组 256/256。含 scroll 14/14、composer 22/22、safety 24/24。 |
| 129_device（build.yml） | 754 个目标均有实现。缺失导出、桩、测试入口均为 0。37/37 个保留描述符及 201 个弱引用仍为空。 |

**验证边界**　测试用 UIScrollView 子类控制触摸标志，用已挂接的回调模拟手势阶段，偏移、尺寸、动画与行框均来自 UIKit。未验证真机触摸。静止触摸期间每 100 ms 复查，离窗取消。仅在 750 ms 内观察到本次对齐目标时补采 ID，未到达或中断时不猜测位置。

122_before 和 123_after 中换行后的可见 ID 正确，但几何相等断言失败。124_before 起固定行和视口宽度为 180 pt，保留原断言。123_after 的两次对齐检查还停在 150、234 pt，未能确认原因。125_after 跟踪到动画逐帧到达 160、240 pt，126_focus 同样通过。原有回归检查均未放宽。

---

## 第三轮兼容性复核，2026-12-25

基于 `wip/lead` 的 `e1ee29e`。修前 `3c1ed10` 仅增加测试和记录。修后专项、两组应用进程回归及设备库构建均在 `0e6fc1c` 通过。之后只更新本文件。未运行登录流程，未制作 IPA 或部署真机。

| 编号 | 改动 | 修前请求 | 修后请求 |
|---|---|---|---|
| R3-1 | 只在已贴边后离开时解除保持，允许动画落在扩容前的旧边缘后再校正 | 116_before | 117_after、118_life |
| R3-2 | 两种位置绑定均按视图实例区分替换与重挂。新实例接收当前位置，原实例不重放 | 116_before | 117_after、118_life |
| R3-3 | 仅在旧视图退役时重置定时重试。每次更新保留一次查找 | 116_before | 117_after、118_life |
| R3-4 | 无监听器时保留原栈。只将 R2-SCR-9 首次从 Never 切换为具体 ID 的预期改为重挂一次 | 116_before | 117_after、118_life |
| R3-5 | 无应用 ID 时按类型只记录一次诊断，不记录值 | 116_before | 117_after、118_life |

**修前与修后**　相同输入的 iOS 16.4 专项从 29/38 变为 38/38。修前失败的 9 个断言中包含 R3-4 按要求调整的首次重挂预期。

- `edgehold` 从 10/13 到 13/13。动画中扩容，落点从 1,120 校正至 1,248 pt。另一列表落底后增长两次，修前停在 1,140 pt，修后依次到达 1,236、1,348 pt。
- `scrollintent` 从 13/16 到 16/16。替换后两个偏移从 0 变为 920、1,128 pt，ID 保持 25 且无回写。同一视图返回仍为 291、282 pt，外部移动后仍为 248 pt。重复更新时重试计数从 1→0 改为 1→1，后到视图挂接成功。
- `rowidentity` 从 6/9 到 9/9。无监听器的栈从 12 个探针降到 0。首次添加监听器时挂载从 1 次变为 2 次，已有监听器时追加另一类型仍为 1 次。首次跳转仍到 288 pt。诊断从 0 条变为两个类型各 1 条。

**最终回归**　与原请求相比只更换了 tag 和说明，所有模拟器请求均为 `taps=none`。

| 请求 | 结果 |
|---|---|
| 118_life（108_life 输入） | 22 组 183/183。三个专项均全过。前后台状态值均为 37，重置 0 次。 |
| 119_general（113_general 输入） | 21 组 256/256。含 scroll 14/14、safety 24/24。 |
| 120_device（build.yml） | 754 个目标均有实现。导出缺失、桩、测试入口均为 0。37/37 个保留描述符及 201 个弱引用仍为空。 |

**已知限制**　首次从无类型位置切换为带 ID 的请求时，行状态可能随栈重建丢失。已有监听器时增减另一类型的监听器仍须保留状态。iOS 16 在混合布局中丢失的行 ID 仍无法用于跳转，本轮只增加诊断，未改动条件分支和混合栈的构建路径。若非手势操作打断尚未落底的动画，旧边缘记录可留至下次手势或新命令。模拟器 `T_Scroll.swift` 主队列回调捕获 `CCEdgeModel` 有一条 `Sendable` 编译警告，设备库不包含该测试。

---

以下为第二轮历史记录。第三轮的 R3-4 取代此前 R2-SCR-9 中关于无监听器栈的结论。

## 第二轮兼容性复核，2026-12-25

本轮从已快进到 wip/lead 的工作树开始，仅处理兼容性，未运行登录流程。未修改 ChartGuard.c、ChartPlaceholder.swift、Private16.m、Metal16.m。R2-LEAD-1 属于负责人的图表代码。

**结论**　建议用 `0215064` 的设备库替换 s8 对应代码。四组规定回归均显示 0 failed checks，build.yml 缺失导出为 0。工作树中之后只更新交接记录。本轮未制作 IPA，未部署设备。

### 滚动

| 编号 | 改动 | 修前与修后请求 |
|---|---|---|
| R2-SCR-3 | 只在首次出现执行初始 ID。再次出现不重放已报告的 ID。 | 098_before 返回后偏移变为 164、228。099_intent 第二次出现保持 291、282。 |
| R2-SCR-4 | 外部滚动离开前后两次布局的边缘时解除保持，后续尺寸变化不再拉回。保留边缘请求的原绑定。 | 098_before 外部滚到 248 后内容增长，回弹至 1,128。099_intent 保持 248，edgehold 8/8。 |
| R2-SCR-2 | 初始和程序滚动不回写位置。仅在用户交互期间位移后采样。新命令和离开窗口取消旧采样。 | 098_before 首次写入 0，将初值 12 改为 0 再改为 10，命令 25 被覆盖成 22。099_intent 首次不写，12 和 25 都保持。107_layout 加入手势取样排队期间的命令，保持 25，位置为 920 pt。stackids 7/7。 |
| R2-SCR-1 | 两种绑定从所属滚动视图的实际行框取锚点，扣除 adjustedContentInset。 | 098_before 两个锚点都报告首行 7。099_intent 改为 11、8，但手工写入的 inset 被系统重置为 0，未验证遮挡。104_typed 确认 36 pt 的 SwiftUI 边距也把视口高度增加了 36 pt。107_layout 固定视口高度为 156 与 144 pt，实际边距均为 36 pt。底部两种绑定均报告 10，居中报告 9。 |
| R2-SCR-5 | 单个未知容器不做对齐，已知栈反射失败时只告警一次。 | 098_before 带 padding 的栈从 130 被拉回 0。100_rows 和 107_layout 保持 130。 |
| R2-SCR-6 | 补入两端的合法偏移。视口完全位于超大行内时保留位置。 | 098_before 末端从 536 回弹至 486，宽行中间从 280 回弹至 160。100_rows 和 107_layout 保持 536 和 280。 |
| R2-SCR-7 | 按探针实际所属 UIScrollView 过滤并按可见行框排序，不让另一层替换整份顺序。 | 098_before 外部先收到 100–103 再收到 103–106，均来自内层。100_rows 只清空行环境，仍串入内层 ID。102_scope 已隔离内层，但没有外层回调。104_typed 观察到条件行无类型化 ID。107_layout 复用 ForEach 本身的 ID 键路径。外层保持 0–2，内层从 100–103 变成 103–106。 |
| R2-SCR-9 | 栈结构和行探针不随 ID 类型或监听器有无而变化。 | 098_before 首次请求具体 ID 时挂载从 1 次增至 2 次，出现两份状态。100_rows 至 104_typed 均为一次挂载、一份状态。条件行的首次跳转在 104_typed 仍停在 304，12 个探针均无 ID。107_layout 的 12 行全部取得 ID，首次跳到 288，挂载和状态都只有一份。 |
| R2-SCR-10 | 行使用自身的 ID 标签。为保留固定节头，识别出 Section 或固定布局时交还原栈。 | 098_before 两个顺序到达 224、256。String 锚点停在 0，节头滚动后消失。100_rows 去除标签后两种顺序都停在 0。101_anchor 恢复按子行 ID 标记并保留原生 Section，两个顺序分别到 224、256，String 到 420，滚动 192 后节头仍在 0。原生节内不提供逐行探针。 |
| R2-SCR-8 | 同一 UIScrollView 重新挂接时使用当前几何，不重放默认初始锚点。 | 098_before 和 099_intent 从 215 回弹到 1,000。100_rows 保持 215。 |
| R2-SCR-12 | 更新时断开无窗口的旧对象并重新查找，合并等待中的定时重试。 | 100_rows 替换后未挂接，101_anchor 与 104_typed 两次挂接都成功。 |
| R2-SCR-14 | 离开时补发活动阶段到 idle 的转换。 | 100_rows 只收到 interacting，101_anchor 和 104_typed 收到 interacting、idle。 |

### 其他项目

- R2-OBS-1、R2-OBS-2、R2-OBS-3 沿用负责人已合入的投递回退、非活跃前台宿主和场景修复。108_life 的启动和后台记录均为 window=1、drain_direct=0、root=0。111_observation 的 obsqueue 通过 4/4。未强制触发六次超时后的回退。
- R2-OBS-4 在限流槽标记待刷新。订阅释放或后来的全窗重建覆盖写入后取消多余的刷新。098_before 的 rootcancel 2/4，释放后仍刷新 2 次，被另一键覆盖后仍多刷新 1 次。100_rows 的 rootcancel 4/4，释放后只刷新 1 次，另一键覆盖后总增量为 2。trailing 3/3，两次重建为 323 ms、3,034 ms。
- R2-OBJC-1 返回原有地图内容。098_before 静态参数通过，实际 MKMapView 缺失。101_anchor 等待首帧超时。103_map 为 7/7，找到非空 MKMapView，连续两次写入计数均为 1。未验证瓦片或标注。
- R2-OBJC-2 未命中缓存的后台请求只在首次拒绝时记日志，不记录 UUID。098_before 的 webstore 9/10 缺该行。101_anchor 和 103_map 均为 10/10，两次拒绝只写一行。
- R2-SCR-11 部分处理。修复嵌套问题时移除了按每个监听器扫描所有子行的步骤，108_life 验证了回调结果。其余优化暂缓。保留按实际 ID 类型打标签所需的类型擦除，未在长列表上验证开销，不主张有性能提升。
- R2-SCR-13 暂缓，无原生对照请求。现有两个模拟器入口均使用 iOS 16.4，无法据此证明 iOS 18 会发出首次几何通知。未增加可能引起额外绑定写入的回调。

### 最终回归

验证提交为 `0215064`。所有 sim.yml 请求使用 taps=none。表内秒数依次为 wait 和 dump_at。以下检查按请求分别统计，有重复覆盖。

| 请求 | 检查 | 结果 |
|---|---|---|
| 108_life | 第一组应用进程，236 s / 230 s，加入 scrollintent、rowalign、rowidentity | 22 组 172/172。新增 24 项全通过。targetmotion 5/5，实际为 48、144 pt。测试根的 37 在后台和返回时都保留。 |
| 110_general → 113_general | 第二组应用进程，260 s / 251 s | 110_general 其他 20 组 236/236，lazy 第一次回调在 8,076 ms 后才执行，14 项通过后超时。113_general 按原参数同版复验，21 组 256/256，含 lazy 20/20。 |
| 111_observation | 第三组独立宿主，83 s / 77 s | 5 组 50/50。首次刷新 69 ms、尾刷新 3,023 ms。本次与 108_life 的绘制取样都在主线程。 |
| 112_kit | 第四组独立宿主，109 s / 103 s | 7 组 82/82。地图实际挂载，两次取样时写入计数都为 1。 |
| 109_exports | build.yml | 设备库构建通过。missing exports 0，37/37 个保留描述符与 201 个弱引用仍为空，其他缺失强符号、陷阱桩及测试入口均为 0。 |

### 混合请求与验证边界

上述数字按独立分组记录。107_layout 通过 scrollintent 13/13、rowalign 5/5、rowidentity 6/6，另外有一组 targetmotion 的动画结束位置仍为 62，两个断言失败。同版 108_life 通过，独立宿主 114_confirm 的 targetmotion 5/5、rootcancel 4/4、trailing 3/3。该补充请求中的 scrollintent 等待首帧超时，回调迟至 18,247 ms，没有进入位置断言。107_layout 和 108_life 中该组均为 13/13。104_typed 的 append 在内容高度变化后 2 ms 采样，滚动修正发生在此后 9 ms。测试现在等首轮追加完成显示后取样一次，保留原超时和期望值。105_conditional 与 106_device 因移除试验性直接定位时漏掉一个调用，止于编译。后续已恢复滚动视图归属判断。103_map 为 82/82。

仅有 iOS 16.4 模拟器，手势用已安装的回调驱动，实际偏移与行框来自 UIKit。外部位移使用 setContentOffset 实测，没有用对指示条手势的推测作为触发条件。真实指示条拖动、状态栏点按、VoiceOver、iOS 17/18 原生语义及 iOS 16.6.1 真机行为均未验证。反射依赖 iOS 16 的容器结构。未识别的容器不保证有逐行信息。拒绝在后台创建 WebKit 存储时仍返回 nil，日志用于定位该情况。

[上一轮的逐项记录](STATUS_097.md)

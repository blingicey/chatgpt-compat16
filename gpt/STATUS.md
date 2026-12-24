STATE: WORKING

## 12/24 集成排查

**暂不建议上机。** 018_legacy 恢复双字段 LazyState 后，应用显示欢迎页，存活至 80 秒。023_route 验证了新版按位置存储方案也能启动并返回欢迎页。此前 011_welcome、012_obs、016_explore 的工作流均误报成功，应用均在启动时崩溃。已增加进程存活、崩溃摘要与自测完成检查。没有制作设备 IPA，也没有操作真实设备或账号。

| 项目 | 已完成与证据 | 未完成 |
|---|---|---|
| P0 | 000_build 是接手时设备库。005_simcompile、009_inventory 和 019_device 均成功。019_device 含 238 项 NULL、0 个函数桩，固定基线、导出和合成 plist 测试通过。 | 011_welcome、012_obs 的 d04668f 在初次 SwiftUI 更新中发生 SIGSEGV，Swift 引用计数 → CGF+0x3cfd398 → SwiftUI+0x5691a4。016_explore 改为按类型替换根视图，仍在同一位置崩溃。三次均在自测前，012 和 016 未开启路由。018 的 shot_10.png 和 screen.png 均显示欢迎页，仍有旧版图标裁切。023_route 完成欢迎页和邮箱页往返，未见启动崩溃。028_build 设备库、032_compile 模拟器库和回归脚本通过。 |
| P1 | 10 个新增 ObjC 类导出齐全。001_api 在 18.6 与 16.4 各查 14,982 对，009_inventory 生成 277 个必须响应候选、11 个待核对新 API、681 个信息项。SafetyNet 在上述三例均记录了与系统报告一致的 pc 和 lr。 | 016_explore 未运行到测试。018_legacy 的 969/969、31/31 检查无 ABI 错误，277 必查中 19 对保留例外。强类无缺失。17,281 引用中 776 条由 026_glyph 补充协议声明证据。020_fixture 有 2 项 trait 失败。UIView 转发失败已改。024_components 安全网 21/21、ObjC 29/29、输入框 22/22 均通过。见 gpt/SAFETY.md。 |
| P2 | 间接属性、清扫、刷新队列、读点与流式模拟已编译。 | 018_legacy 流式 600 次、2,400/2,400 字节、483 次渲染、1,254 次动画插值、0 次重建、0 pt 底部误差。mode 1 中段读到旧值，Timeline、Canvas、UIKit 与 sheet 共 8 项失败。022_obsfixture 的新 LazyState 通过 14/14，流式通过，普通读点仅 14/39，mode 1 仍失败。025_readers 的 LazyState 20/20，mode 1、stream 通过，obs 17/37、obssheet 2/3。031_obscases 拆分导航复测。 |
| P3 | 002_ref 的 18.6 对照在 6.423 s 首次观测 ready，等待 Skip 35.15 s 超时，53.54 s 仍无控件，窗口纯白。白名单遍历和报告已接入。 | 023_route 和 026_glyph 均遍历欢迎页、邮箱页再关闭，Skip 后仍在原页。023 在 157 ms 内先后报 DeviceCheckError、UserSessionBootstrapError。详见 gpt/ROUTE.md。029_reference 也白屏，未进入 healthCheck。缺实际聊天界面。033_launch 测不运行 ObjC 盘点时的启动，034_daily 增加联合模拟场景。未使用真实登录或伪造凭据。 |
| P4 | 019_device 已编译生产代码。模拟器有 scroll、tabs、async、backfill、witness、ABI、修饰器、输入框和图标样张。 | 020_fixture 的 async 8、tabs 6、targets 2、backfill 7、abi 7 全通过。scroll 12/14、witness 2/3、modifiers 超时、composer 20/21。024 的 witness 3/3、modifiers 5/5、toolbar 2/2，scroll 未完成，8 s 超时。026_glyph 动态 tabrows 4/4。图标轮廓 48/48 完整，实际 UIKit 图片仍裁切，已改分层路径并增加像素判定，待验证。030_all 共 135 项通过、1 项失败。scroll 的 13/14 项通过，边距高度未按预期增加。其余组件与安全网通过。 |
| 调查与 P5 | 013_survey 已处理主程序与核心框架的 5,737 个类、47,468 个非泛型类型，两个阶段均无失败。43 次失败在工具的合成泛型上下文，另有图表和 AppIntents 解析问题。 | 027_universe 完成 51/51 个单元，7,552 个类全部通过，808 条失败中 659 条 S4 空引用未执行。历史工具栏和云浏览器故障定位到弱导入。035_types 正复查按钮与 Objective-C 协议类型解析。仍需最终回归。 |

保留 37 项协议描述符 NULL。未知大结构体必须逐项处理。真实登录态、真实键盘和 16.6.1 设备路径没有覆盖。003、004、006、007、010、014、015、017 均止于编译，008 被替代取消，不能作为 UI 证据。

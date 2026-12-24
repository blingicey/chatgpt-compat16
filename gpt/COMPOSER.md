# 输入框组件集成自测

`CC_SELFTEST=composer` 只在模拟器编译，通过 `CCRoundLog` 创建位于应用下方的独立窗口。控件由 `UIHostingController` 承载，通过 `UIViewRepresentable` 使用多行 `UITextView`、两个真实的 `UIButton` 和一张本地系统图标。操作作用于本测试创建的控件。测试不读取会话、应用数据、相册或文件，不请求网络。

该测试模拟日常输入、切换会话和停止发送。用 126 pt 底部留白模拟键盘推动布局，输入框设置空的自定义 `inputView`。用持续 850 ms 的本地异步任务模拟发送。预览仅检验本地图片能否随按钮操作出现和关闭。结果不能说明真实键盘、输入法联想、附件上传、远端会话或登录后的实际聊天控制器已经可用。

## 验收

单独启动时建议 `wait=35`，`taps=none`，`extra=CC_TEST_HOST=1 CC_SELFTEST=composer`。组合运行时为每个排在前面的测试增加 10 秒。检查模拟器结果中的 `selftest_composer.txt` 和进程状态。首轮检查在测试入口后约 0.65 秒，最后一轮在约 5.46 秒。7.7 秒超时由共享记录器计为失败。

| 检查项 | 条件 |
| --- | --- |
| empty、focus、insert、newline、growth | 空草稿禁用发送。获取焦点和编辑回调，插入两行短文本。输入框实际增高，光标停在末尾并保留焦点。 |
| keyboard、preview、dismissInset | 在原窗口测得 126 pt 上移，偏差小于 2 pt。恢复后通过 iOS 17.4 的 `performPrimaryAction` 在 iOS 16 触发预览，检查图像及真实布局。 |
| secondEmpty、secondDisabled、previewIsolation、secondDraft、firstRestored | 切入另一会话后无残留内容及预览，发送按钮恢复禁用。输入第二条草稿，切回恢复第一条。 |
| ready、optimisticClear、pending、cancelRestore、cancel | 操作真实按钮后，输入框暂时清空并显示停止按钮。停止触发任务取消，原草稿恢复且可编辑。 |
| secondPreserved、noLateClear、noLateCommit、blur | 第二条草稿仍保留。原任务完成时限后无多余提交，第一条草稿仍在，释放焦点后收到结束编辑回调。 |

全部通过应得到 `DONE composer pass=22 fail=0`。发生控件缺失、超时或提前退出时，不将部分通过计为成功。

首次独立宿主运行 `020_fixture` 通过 20 项，初始空草稿时按钮仍可操作。已将禁用条件同时接入 SwiftUI 环境和 UIButton，并增加切到空会话时的禁用断言。

`024_components` 在 iOS 16.4 独立宿主中通过本组件全部 22 项，初始按钮和空会话按钮均禁用，键盘上移实测 126 pt，取消后完成次数为 0。该轮另有滚动测试失败，不能据此判定完整测试集通过。

## 独立模拟器宿主

`sim.yml` 的 `extra` 含 `CC_TEST_HOST=1` 时，`tools/sim_run.sh` 直接执行 `tools/test_host.sh`。该脚本只使用当轮构建的三个模拟器动态库。它不下载或安装原应用，在 `work` 下创建临时测试包，使用 `tools/test_host.m` 的窗口场景加载兼容层。构造器按既有间隔运行 `CC_SELFTEST` 及 `CC_OBSTEST`，Observation 用例自身承载刷新视图。为避免资源探测干扰，应用专属的界面转储推迟到测试时限之后。

产物 `test_host.txt` 记录场景是否就绪，`fixture_links.txt` 记录链接路径。每个自测的原始结果和日志位于 `work/result`，按需生成 `objc_verify.txt`。独立宿主的已加载框架与真实应用不同，仅能验证其已加载类型及兼容实现，无法验证原应用发送的选择器和实际界面。清单检查须另看 `docs/objc_gap.md` 中的说明。

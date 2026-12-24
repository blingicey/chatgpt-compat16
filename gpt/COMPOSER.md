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

`030_all` 在原应用的模拟器进程中运行同一套独立控件，22 项再次全部通过。此处仍使用自行创建的窗口，未访问原应用会话。

## 输入、列表与逐段回复联合回归

`CC_SELFTEST=daily` 复用输入框、草稿、发送按钮和本地任务，在同一窗口增加 56 条固定行高的 `LazyVStack` 历史记录，使用兼容层的 `defaultScrollAnchor(.bottom)`。发送后，每隔 135 ms 向本地回复追加一行，共 12 行。独立的 `UILabel` 记录实际显示的文字。测试不会主动修改滚动偏移，也不会用代理滚到底部。

建议单测使用 `wait=35`、`taps=none`、`extra=CC_TEST_HOST=1 CC_SELFTEST=daily`。从入口到释放焦点约 6.8 秒，沿用 7.7 秒超时。查看 `selftest_daily.txt`，预期 `DONE daily pass=16 fail=0`。

| 阶段 | 检查内容 |
| --- | --- |
| 初次布局与输入 | 列表内容高度超过 2,000 pt，定位到底部。获取焦点并输入一行，按钮可操作。模拟键盘使列表视口缩小 96 pt。 |
| 发送与回复 | 按真实按钮后清空草稿并切为停止。观察到中间文本为最终回复的非空真前缀。完成一次，至少四次实际渲染。检查标签位于可视区域、内容逐字相符、回复高度至少 250 pt、列表增高超过 260 pt。 |
| 草稿与房间切换 | 输入新草稿后还原视口，切到第二个空房间并验证没有第一间的回复和草稿。输入另一条草稿后返回，核对两份草稿、第一间的完整回复和焦点释放。 |
| 滚动位置 | 在初始、键盘出现、回复完成、键盘收起和切回房间后，使用 `contentSize.height + adjustedContentInset.bottom - bounds.height - contentOffset.y` 计算距底部的偏差，绝对值须小于 3 pt。 |

这一场景使用本地定时任务和固定文本，覆盖控件间的状态传递与布局协作。无法证明真实网络流、登录后的数据源和会话界面可用。

`034_daily` 独立宿主实测 `daily` 16 项、`composer` 22 项、`objc` 35 项均通过。逐段追加 12 次，标签渲染 13 次，检查中间态时读到 119 个字符，完成后及切回房间时均显示完整的 280 个字符。内容总高度从 2,352 pt 增至 2,666 pt，视口受模拟键盘影响缩小 96 pt，5 次距底部的绝对偏差均小于 0.001 pt。切回后两份草稿都保留。该轮独立的 `lazyread` 和 `scroll` 测试仍有失败，整个工作流未通过。

## 独立模拟器宿主

`sim.yml` 的 `extra` 含 `CC_TEST_HOST=1` 时，`tools/sim_run.sh` 直接执行 `tools/test_host.sh`。该脚本只使用当轮构建的三个模拟器动态库。它不下载或安装原应用，在 `work` 下创建临时测试包，使用 `tools/test_host.m` 的窗口场景加载兼容层。构造器按既有间隔运行 `CC_SELFTEST` 及 `CC_OBSTEST`，Observation 用例自身承载刷新视图。为避免资源探测干扰，应用专属的界面转储推迟到测试时限之后。

产物 `test_host.txt` 记录场景是否就绪，`fixture_links.txt` 记录链接路径。每个自测的原始结果和日志位于 `work/result`，按需生成 `objc_verify.txt`。独立宿主的已加载框架与真实应用不同，仅能验证其已加载类型及兼容实现，无法验证原应用发送的选择器和实际界面。清单检查须另看 `docs/objc_gap.md` 中的说明。

宿主提前停止或启动失败时，脚本额外等待最多 15 秒以收集本次启动产生的崩溃摘要。只有成功解析的 `crash_summary.txt` 进入结果目录，不复制系统原始 `.ips` 文件。正常存活的进程没有这段额外等待。未采集到崩溃摘要时，提前退出仍判定为失败。

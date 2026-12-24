STATE: WORKING

## 第二轮兼容性复核，2026-12-25

本轮从已快进到 wip/lead 的工作树开始，仅处理兼容性，未运行登录流程。未修改 ChartGuard.c、ChartPlaceholder.swift、Private16.m、Metal16.m。R2-OBS-1 至 R2-OBS-3 沿用负责人修复。R2-LEAD-1 由负责人处理。

### 滚动

| 编号 | 改动 | 修前与修后请求 |
|---|---|---|
| R2-SCR-3 | 只在首次出现执行初始 ID。再次出现不重放已报告的 ID。 | 098_before → 099_intent、100_rows 的 scrollintent |
| R2-SCR-4 | 外部滚动离开前后两次布局的边缘时解除保持，后续尺寸变化不再拉回。保留边缘请求的原绑定。 | 098_before → 099_intent、100_rows 的 scrollintent 与 edgehold |
| R2-SCR-2 | 初始和程序滚动不回写位置。仅在用户交互期间位移后采样。新命令和离开窗口取消旧采样。 | 098_before → 099_intent、100_rows 的 scrollintent 与 stackids |
| R2-SCR-1 | 两种绑定从所属滚动视图的实际行框取锚点，扣除 adjustedContentInset。 | 098_before → 099_intent、100_rows 的 scrollintent |
| R2-SCR-5 | 单个未知容器不做对齐，已知栈反射失败时只告警一次。 | 098_before → 100_rows 的 rowalign |
| R2-SCR-6 | 补入两端的合法偏移。视口完全位于超大行内时保留位置。 | 098_before → 100_rows 的 rowalign |
| R2-SCR-7 | 在行边界清空外层监听器，内层独立登记。 | 098_before → 100_rows 的 rowalign |
| R2-SCR-9 | 栈结构和行探针不随 ID 类型或监听器有无而变化。 | 098_before → 100_rows 的 rowidentity |
| R2-SCR-10 | 验证两种修饰顺序、另一类型的显式锚点和固定节头。 | 098_before → 100_rows 的 rowidentity |
| R2-SCR-8 | 同一 UIScrollView 重新挂接时使用当前几何，不重放默认初始锚点。 | 098_before → 100_rows 的 scrollintent |
| R2-SCR-12 | 更新时断开无窗口的旧对象并重新查找，合并等待中的定时重试。 | 100_rows 的 scrollintent 为修前对照，待复验 |
| R2-SCR-14 | 离开时补发活动阶段到 idle 的转换。 | 100_rows 的 scrollintent 为修前对照，待复验 |

### 其他项目

- R2-OBS-4 在限流槽标记待刷新。订阅释放或后来的全窗重建覆盖写入后取消多余的刷新。098_before → 100_rows 的 rootcancel、trailing。
- R2-OBJC-1、R2-OBJC-2 用实际 MKMapView 和 WebKit 后台拒绝路径复核，等待 098_before。
- R2-SCR-11 与 R2-SCR-13 取决于可测性。缺少新系统对照时不增加初次几何通知。

### 验证进度

以上为运行中的请求，尚未判定通过。仅有 iOS 16.4 模拟器，手势用已安装的回调驱动，实际偏移与行框来自 UIKit。真实指示条拖动、状态栏点按和 iOS 17/18 语义未验证。以最终同版四轮回归及设备库导出检查判断能否替换 s8。

[上一轮的逐项记录](STATUS_097.md)

# 首帧用例与证据

本轮按 SDK 入口及其关联见证分组。每个目标对应一个具名用例。共享同一棵树的入口共用一次生命周期，例如地图的两个修饰器由同一个 Map 驱动。测试源码位于 `shim/T_Cover*.swift`。按目标查 [覆盖表](COVER.md)，按具体重载查 [导入明细](cover_imports.tsv)。

## 从调用点到宿主

[泛型样本](cover_shapes.tsv) 提供每个目标至多四个位置。body、field 和 assoc 的 origin 是类型串，reference 指向其中的符号引用。左右标识符保留原始顺序，方括号标出导入目标。仅展示名称和部分 Swift 常用类型替代项，未展开重复引用，问号表示未解码。call 的 origin 是函数起点，reference 是调用指令。witness 的 origin 是见证实现地址。ldr、add 是取址指令。keypath 是键路径模式的代码引用。descriptor 是 __const 内的键路径属性描述符。仅有描述符或 import 的行未找到直接代码引用。

112 个分组有可关联的 Body 或字段记录，其他入口依靠调用、见证、取址和 SDK 声明约束。相同类型的不同特化可能出现在不同模块。宿主选择其中一条可还原的结构，保留关键的泛型参数、约束和可选层级。应用自己的模型、视图和闭包用本地同类类型或静态控件代替。无法还原的特化不得据此推断通过。

|用例|镜像位置及证据|宿主边界|
|---|---|---|
|window|MAIN +141c4，ChatGPTApp 的 WindowGroup 调用|独立 SwiftUI App 启动，检查懒内容构造计数与子树更新。窗口只启动一次|
|sdkEnvironment、environment|CGF +4cb9900 等。必需和可选的 Observable 读取，View.environment 注入|单独编译 SDK 客户端，核对绑定来源，并对三次挂载时的模型做对象身份检查。另用同模块模型读写 Bindable|
|inputs、nativeInputs|CGF 的 Layout 和滚动行为图入口，参见调用清单|从真实 _GraphValue 投影到布局、特效、分页行为和子视图。两组使用带具体根类型的 UIHostingController。原生行仅经 EmptyModifier 转发|
|visual、nativeVisual、nativeSwitch|CGF +ab64016，FlashcardMarkdownContent|固定尺寸内容做 scale、offset、frame、clip。两组原生行分别直接变换和在一次布局后切换 AnyView 内容类型|
|scrollEffect|CGF +abf5b72，ComposerItemsScrollingWheelRowScaleModifier|以 ViewModifier.Content 为输入，返回双轴缩放|
|transaction|CGF +abae626，SideMenuBackgroundModifier|占位内容背景在 Capsule 与 RoundedRectangle 之间切换|
|transition|CGF +b3995f4，ModelTitlePush|PushTransition 作用于 ViewModifier.Content，随后模糊|
|geometry|CGF +b215e0a，MessageWidgetContent|普通按钮的测量值为 CGFloat?，使用新旧值回调|
|insets|CGF +aa4f146，CodexRemoteHostFilterRow|横向 ScrollView 和 HStack，含可选按钮与 EdgeInsets|
|hierarchy、selectionTrait|CGF +b3649f6、+ade13ba|可选圆形加层级填充，另测 Picker 含 ForEach 和 Optional 标签|
|phase、phaseModifier|CGF +b36a552、+b26a130|Bool 和整数触发值，另测枚举数组驱动的图像旋转|
|keyRepeat、keyTrigger|CGF +af73630、+b14ffa8|CGFloat 路径、Double 动画值，两段 Move 和 Linear|
|keyModifier、keyLoop|CGF +b0ca0a8、+acd5c36|Color、可选触发值与 Move/Cubic，另由 ViewModifier.Content 驱动 Linear/Move|
|renderer|CGF +b032d90、+aa03076|文本、动画渲染修饰器和布局偏好键。未断言字形绘制|
|field、editor|CGF 调用 +2f1fc80，Body +acfceba|字符串标题、可选文本选择绑定、轴和纯文本编辑样式|
|keys、key、phases|CGF +abc7fda、+aefe5de、+b2f73aa|修饰器内容上的按键集合、连续键处理器、网格焦点效果。未注入键盘事件|
|sizing、zoom|CGF +ade166a、+af5a986、+af228d6|自定义尺寸协议见证和标准尺寸类型，另测带圆角配置的过渡源|
|export|CGF +b22feca，DocumentScreen|NavigationStack、NavigationPath、工具栏、警告及 FileDocument。首帧不显示文件面板|
|map|CGF +b2d233c，PlacesMap|AnyHashable 选择、路线和标记的异构 ForEach、用户标记。检查原生 MKMapView 在窗口内有尺寸|
|platform、controller、values|UIKit 特征键、环境键及 representable 入口|逐次检查实际 UIKit 提供者的特征值和布局返回值，独立检查环境值|
|pages、tabTuple、groups、eachSection|标签页、容器与分组的见证和类型记录|分别使用带 ID 的 ForEach、三项标签元组、切片和不同头部的 Section。沿用旧测试的类型适配器|

## 结果判据

普通行经 UIHostingController 放入独立窗口。输入顺序为 0、1、空、2、空。背景 UIViewRepresentable 须有非空尺寸，属于对应窗口，更新时保持实例，移除后收到 dismantle，重挂生成新实例，最终再次移除。图入口、容器键、模型、UIKit 和地图另核对子树或实际读值。特效内部另记录子视图创建和销毁，允许同一帧内切换类型，但稳定后的更新必须保持实例且移除时数量配平。每项都要有五条 PASS 记录且所在测试有零失败 DONE，才记该系统通过。

这检查了返回树及部分见证的执行。空实现返回 self 仍可通过。coverpopup 额外检查两种弹出内容的展示、改变数据、关闭和重开。它与调用修饰器的首帧分开记账。没有替应用加载素材、定位、访问账号、拨打语音、提交文档或操作相册。系统对照只能说明对应控制条件，不等同于线上页面可用。

## 复查

扫描和报告命令见覆盖表。CI 仅使用 sim.yml 的 chatgpt342 配置及 CC_TEST_HOST=1。复查各轮及分组结果请运行 python gpt/cover_runs.py，输出为 [执行账本](COVER_runs.md)。完整首帧批次的 CC_SELFTEST 依次为

```text
coverwindow,coverclient,coverenv,coverink,covermotion,coverinput,covernav,covertext,coverkeys,covergraph,coverbridge,covermap,coverstate,covernative,coverfind,coverpopup
```

同时启用 CC_SIM_OFFLINE=1 和 CC_COVER_INDEX=1。coverwindow 必须排第一，才能使用独立的 SwiftUI 场景和编译自 SDK 的客户端。配置 CC_OS_GROUPS 时切回原来的独立分组启动。CC_COVER_EXPORTS=1 在独立目录中用同一组构建输入排除新增测试源，重新构建三个模拟器库并比较导出的符号集合，产物仅保留统计值。

## 对照边界

* 早期 cover08、09、10 的图用例把背景标记挂在列表路径。cover12、14 增加了原生 EmptyModifier，两条路径都没有创建标记。cover16 改用单视图的具体根类型，检查由真实图投影传入的 UILabel 是否在窗口中、更新时身份是否稳定、最终是否销毁。没有改动图入口的产品实现。
* 早期 visual 的背景标记每次挂载创建 2 次、销毁 1 次，移除后配平。后续把稳定的外层标记和被测子树内部的标记分开。nativeVisual 从首次布局起直接变换，nativeSwitch 在出现后给 AnyView 更换具体类型。不同树结构下的重建次数不可直接当作同一处状态丢失。没有据此修改产品代码。
* covernative 通过系统 UISearchController 直接激活，coverfind 使用兼容层绑定。替换同轮和等替换挂载后激活是不同测试条件。两者都不会模拟输入。早期同轮失败的记录保留在执行账本。
* coverfield 是输入组的独立补充对照，先调用系统 TextField，再调用增加可选选择绑定的兼容重载。两者使用同一标题类型、提示和轴，不填写文本。

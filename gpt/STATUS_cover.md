STATE: WORKING
s18 是否需要后继版本待定。尚未确认新的首帧崩溃。
03:53 KST 开始。04:08 写出 gpt/COVER.md 首版，04:10 拆分 ButtonBorderShape 见证。04:30 展开单跳板并计入键下标，04:43 复查闭包取址和环境键路径。现有 187 个分组、447 个导入符号，既有宿主已核实 73 组。直接调用 12,630 处，其中 356 处未归属，间接归属分级标注。Map 的 ForEach 内容只能独立构造，单列。
只用独立宿主，不含应用、账号、应用资源或认证请求。未更改设备实现和受保护文件。

* cover01 / 52155853981 / 16.4，spacegraph 3/3、library16 13/13、repr16 27/27、layout16 3/3、style16 11/11、spacefield 5/5。space16 24/26，search.in、search.out 失败。
* cover02 / 52155935973 / 16.2，search16 24/27，replace、cancel、owner 失败。其余 11 组通过。
* cover03 / 52156342412 和 cover05 / 52156996276 仅编译，分别修正测试隔离与重载、按键集合可用性。没有执行证据。
* cover04 / 52156608258 / 16.4，coverenv、coverink、covermotion 共 80/80。
* cover06 / 52157250055 / 16.1，7 组共 250/250。
* cover07 / 52157268263 / 16.4，space16 冷启动首项仍是两项搜索失败，另 6 组通过。
* cover08 / 52157977210 / 16.2，coverbridge 45/45、covermap 5/5、search16 27/27、style16 11/11、repr16 27/27。covergraph 40/50，inputs 没挂载探针，visual 的探针次数超出预期。已增加图投影、视觉效果与搜索的系统对照。没有据此改动生产代码。
* cover09 / 52158288132 / 16.4，窗口懒内容 5/5、地图与桥接 50/50。covergraph 仍为 40/50。
* cover10 / 52158816629 / 16.1，SDK 独立客户端 5/5，两个 Environment 初始化器及 View.environment 的函数和 opaque 描述符均绑定到 libGPTCompat16。covergraph 仍为 40/50。
* cover12 / 52159664941 / 16.2，covergraph 45/60。原生与兼容图入口在本轮宿主都没挂上探针。visual 先创建 2 个销毁 1 个，更新稳定，移除时配平，原生直接变换为 1 个。下一轮加入原生 AnyView 类型切换，并以独立类型化根检验实际投影子节点。搜索替换同轮直接激活系统控制器 4/6，兼容层绑定 6/6，激活方式不同，未归因。
* cover11 / 52158943230 / 16.4，search、layout、os、profile、h、g 通过，views 的 style16 在 57.190 秒记录 deadline（阈值 25 秒），repr16 和 search16 通过。按原始分组复跑。
* cover14 / 52161038391 / 16.4，coverstate 60/60，coverclient 5/5，covermap 5/5 且确认真实 MKMapView 窗口归属。与 cover12 相同的图和原生搜索对照失败。未发现进程中止。
* 本支基于 165489e。wip/s18 新增的 9229d73 不在本轮代码内。lead_0445 另有搜索说明，本支只记录自己实际看到的断言和对照结果。
* cover13 / 52160104707 / 16.1，7 组既有宿主合计 455/455，缺失 0。
* cover16 / 52162828443 / 16.2，独立根的 covergraph 65/65，具名子视图和外层生命周期均通过，coverpopup 10/10，covernative 和 coverfind 各 7/7。coverinput 25 项后超时，场景首个文本框与编辑器的开始时间差 72.889 秒，未归因。此前 cover12 的 coverinput 为 55/55。
* 完整记录见 gpt/COVER_runs.md。现有复测和分组回归仍在进行，尚未判为全部通过。


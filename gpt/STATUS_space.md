STATE: WORKING

gpt/SPACE.md 已列首轮风险和调用清单。G_Layout.swift:33 和 Scroll.swift:1531 已改为 key path 投影。
space01 / 52115880349 / 16.4 / 3cf0016，space16 26/26、tabstyle 14/14、tabstylesys 14/14、library16 13/13，missing exports 0。
space02 / 52116255165 / 16.1，新增图测试编译失败（View.body、_ViewInputs 类型），未执行测试。已在 space04（52120621299）修正并重提。space05 将合并离线 342 进程和独立宿主。尚未证实真机通过。

space04 / 52120621299 / 16.1 / 5c01106，新增 43/43，missing exports 0。tabstyle 在 folder 后超时（69.724 秒），残留回调与 search16 重叠，后者 20/27。因果未明，调整顺序复测。

space05 / 52121290640 / 16.4 / 0283955，独立宿主 154/154。离线 342 进程 library16 13/13、space16 26/26、spaceapp 11/12，真实四次切页与五实例挂载通过，切回首页同时重建 TabView 的 real.tab4 失败。首轮仅有项名，未判定原因。space06 在跑 16.2 宿主。space07 增加数值检查、同步重挂对照及原生系统行。

space06 / 52126470223 / 16.2 / 150b25f，12 组宿主 154/154，missing exports 0。space07 / 52128038799 / 16.1 正在运行。space08 在 16.4 对照首次失败的五视图与扩展九视图结构。

space07 / 52128038799 / 16.1 / e16457b，真实离线进程 18+13+26 项全过，九实例、嵌套 Storage 验证、主枚举重挂 y=90。独立宿主 14 组 177/177。纯系统 spacenative 与另两组均在 early.back 留下 stack=2 path=0 folder=true。space08 / 52130876509 / 16.4 保留原五实例复现路径。

space08 / 52130876509 / 16.4 / 251cf89，missing exports 0。五实例、九实例与独立宿主均在同轮切回首页并换 id 后仍选第 4 页（索引 3，y=180），首页存值 90。未见位置丢失。正常导航和原生提前返回对照相同。space09 / 52132564649 在跑 16.0。space10 增加纯系统 ForEach + tag 同轮重建和随后两次普通切页的严格检查。

space09 / 52132564649 / 16.0 / dc1c8cd，spaceremount 重建后索引 0、y=90，正常导航及纯原生对照通过。repr16（30.682 秒）和 spacefield（46.157 秒）均报 deadline。space10 / 52134504193 在跑 16.4，space11 运行 16.2 新对照。

space10 / 52134504193 / 16.4，纯系统空路径栈和三个兼容测试的模型依次为 0、1、0，控制器一直为 3，没有新 onAppear。space12 将原始结构逐步与系统对照，另以实际绑定 NavigationPath、目的地、标题和工具栏层级独立严格检验 0→1→0。

space11 / 52136954331 / 16.2 / 37889ad，重挂和系统对照均恢复首页，search16 在 49.071 秒报 deadline，重叠的 tabs 选页 2 项失败。space12 / 52138240107 在跑 16.4。space13 从轻量图和切片开始运行 16.2 全套 16 组。

space12 / 52138240107 / 16.4 / eca5ea6，宿主 16 组 195/195，离线 342 进程 6 组 95/95，missing exports 0。spacepath 在宿主和离线进程均通过，真实主键后 3 步实际页 0、1、0，y=90、120、90。独立空路径最小测试与原生同留第 4 页，仅算原生一致。space13 / 52140575793 在跑 16.2，space14 补齐 16.1 宿主。

space13 / 52140575793 / 16.2，15 组全部通过，tabs 又出现 select1、select2 失败，前一组 library16 此时已结束。T_Tabs.swift:31–58 改为每次选页后独立等待渲染帧和至少 0.8 秒，保留原始六项检查和总时限。space14 / 52142986301 运行 16.1，space15 以 space13 原顺序复测 16.2。

space15 / 52143144868 / 16.2 / 39d747b 复测宿主 16 组 195/195，missing exports 0。space16_full 补跑 16.0 全套并把 repr16 放在最后。

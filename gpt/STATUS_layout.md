STATE: WORKING
已通过三版 35 组的修复按顺序为 aa5b81d 8e31291 602fb53 b68fbd3 b744b38 39a37fc 7304c17。独立裁剪 aa5b81d 与纵向拟合弹层 602fb53 可先摘取。分页补查进行中，暂缓最后的 69c1ff8。
测试提交 e7e8e0f、181c333，布局宿主和离线扫描；不属于产品修复。layout01 在 16.2/16.4 记录 layoutframes 通过 4 失败 23，layoutclip 通过 16 失败 2，末项 layoutprobe 记录 AttributeGraph cycle 后未 DONE。16.1 未到 scene，不能计入几何。181c333 已换掉产生循环的实验，更新真实货架链及对照，加入标签、分区、弹层和导出核验。
五镜像静态核对 14,301 个分支。187 个目标的 12,630 个直接调用，另有 1,671 个 NULL 调用。22 处相对尺寸已逐点处理。CCContentMarginsModifier、CCSafeAreaPaddingModifier、T_Margins.swift 保留给负责人。
layout02162 实测页宽 10 对 240，卡片溢出可见宽 106 对 130，sheet 高 787 对 242/302，layouttabs 8/8。layoutgroups 在 24.4 s 后仅输出超时。翻页对照在系统重算懒行宽度时实际挂载键为 117、118，改以系统实际键核验复用。

layout02 三版 layoutframes 4/23、layoutaxes 3/5、layoutclip 15/4、layouttabs 8/0，数字为通过/失败。16.4 layoutgroups 9/0、layoutsheet 7/4。16.1 分区 28.36s 触发 7.7s 超时，弹层第一次未挂载，不计入几何。普通延后读宽对照 layoutprobe 三版均未捕捉到键 0。layout03 三版候选运行中，均为 f05872d。
8072d91 添加商品图分页、plain 行距、form.fitted 和旧空实现负对照。layout03162 的裁剪 19/0、分组 9/0、标签 8/0、relativeframe 8/0、spaceshelf 5/0。初次四项和调整宽度均对齐。layoutframes 24/3，重用时页不对应。layoutaxes 7/1，双轴外框 42×64 对 210×64，候选 b68fbd3 待测。layoutsheet 初次原生面板未挂载，layoutprobe 诊断对照未通过。三库导出分别 5505/76/39，移除 0 缺失 0，原有 304 个空数据项集合不变。
b744b38 仅在直接横向分页容器预供首次宽度，依赖 8e31291、b68fbd3，等待验证。layout04 用 343bbb8 数组计数分支传入 nil，对照采用本分支对 nil 的 16 pt 回退。
layout03164 裁剪 19/0、分组 9/0、标签 8/0、relativeframe 8/0。复用和两轴差异同 16.2。原生 panel 未挂载，spaceshelf 32.821 s 触发 20 s 超时，无几何结论。9712769 用独立首帧实验对照父布局和子项读数。

layout03161 裁剪 19/0、弹层 11/0、分区 9/0、标签 8/0，复用和双轴同另外两版。layout04162 的 13 组中仅 layoutframes 重用后左缘差约 71.67 pt，页宽、偏移和首次布局均通过。layoutpager 全链往返 10/0，layoutaxes 8/0，layoutsheet 11/0、layoutform 16/0，library16 13/0。7b62006 加入协议测量和双裁剪，39a37fc 单独用于尺寸变化时的整页宽度同步，待测。尺寸候选依次为 8e31291、b68fbd3、b744b38、39a37fc，弹层 602fb53。

layout05164 已有 24 组共 212 项全过，layoutmetrics 20/0、layoutclip 25/0、两类弹层 11/0 和 16/0。layouttabs 49.493 s 超时，调整新增组时限。layout06161 仅 spaceshelf 46.342 s 超时与 layoutframes 重用左缘不符。实测变宽前同为 4800，变宽后为 4920 对 4860。7304c17 同步交给视口与页的水平提案，待核。
独立扫描 5bbe6fb 核对 14,301 个直接分支及去重的 218 个公共跳转，另列 424 项辅助调用。layout06162 共 356/1，仅重用左缘失败。layout06161、layout06162 和 layout05164 的布局协议测试各 20/0、两种弹层各 11/0 和 16/0、双请求裁剪各 25/0。46ea68c 三版各 35 组回归运行中。
layout07161 (46ea68c) 35 组 357 项全过，含原有 24 组 212 项，三库未移除导出。重用后的页左缘 -33、宽 300、偏移 1800 均与原生一致。日志中同一刻 contentSize.width 为 4860 对 4974，补测稳定、再次跳转、末端。
layout07164 也已通过 35 组、357 项和三库零移除核验，仍见首次重用时总宽差 114 pt。0604ea5 添加三阶段总宽与末页检查。69c1ff8 限定整页宽度的环境范围并去掉整页重复的偏好值更新，候选待验。

layout07162 通过。46ea68c 三版均为 35 组、357 项通过，原有 24 组各 212 项。三库相对 181c333 均无移除，缺失 0、原有 304 个空数据项无变化。三版都测到翻页后即时 contentSize.width 为 4860 对 4974，其余已测项匹配，继续补查。

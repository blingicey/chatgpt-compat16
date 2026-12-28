STATE: WORKING
待验证候选 aa5b81d（裁剪）、8e31291（相对尺寸，含原宿主改用公开入口）、602fb53（拟合弹层）。未取得本轮绿色结果，暂缓摘取。
测试提交 e7e8e0f、181c333，布局宿主和离线扫描；不属于产品修复。layout01 在 16.2/16.4 记录 layoutframes 通过 4 失败 23，layoutclip 通过 16 失败 2，末项 layoutprobe 记录 AttributeGraph cycle 后未 DONE。16.1 未到 scene，不能计入几何。181c333 已换掉产生循环的实验，更新真实货架链及对照，加入标签、分区、弹层和导出核验。
五镜像静态核对 14,301 个分支。187 个目标的 12,630 个直接调用，另有 1,671 个 NULL 调用。22 处相对尺寸已逐点处理。CCContentMarginsModifier、CCSafeAreaPaddingModifier、T_Margins.swift 保留给负责人。
layout02162 实测页宽 10 对 240，卡片溢出可见宽 106 对 130，sheet 高 787 对 242/302，layouttabs 8/8。layoutgroups 在 24.4 s 后仅输出超时。翻页对照在系统重算懒行宽度时实际挂载键为 117、118，改以系统实际键核验复用。

layout02 三版 layoutframes 4/23、layoutaxes 3/5、layoutclip 15/4、layouttabs 8/0，数字为通过/失败。16.4 layoutgroups 9/0、layoutsheet 7/4。16.1 分区 28.36s 触发 7.7s 超时，弹层第一次未挂载，不计入几何。普通延后读宽对照 layoutprobe 三版均未捕捉到键 0。layout03 三版候选运行中，均为 f05872d。
8072d91 添加商品图分页、plain 行距、form.fitted 和旧空实现负对照。layout03162 的裁剪 19/0、分组 9/0、标签 8/0、relativeframe 8/0、spaceshelf 5/0。初次四项和调整宽度均对齐。layoutframes 24/3，重用时页不对应。layoutaxes 7/1，双轴外框 42×64 对 210×64，候选 b68fbd3 待测。layoutsheet 初次原生面板未挂载，layoutprobe 诊断对照未通过。三库导出分别 5505/76/39，移除 0 缺失 0，原有 304 个空数据项集合不变。
b744b38 仅在直接横向分页容器预供首次宽度，依赖 8e31291、b68fbd3，等待验证。layout04 用 343bbb8 数组计数分支传入 nil，对照采用本分支对 nil 的 16 pt 回退。
layout03164 裁剪 19/0、分组 9/0、标签 8/0、relativeframe 8/0。复用和两轴差异同 16.2。原生 panel 未挂载，spaceshelf 32.821 s 触发 20 s 超时，无几何结论。9712769 用独立首帧实验对照父布局和子项读数。

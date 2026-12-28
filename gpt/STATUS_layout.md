STATE: WORKING
可摘取修复暂无。e7e8e0f 是测试基线。layout01{161,162,164} 三版小宿主已在运行，当前没有测量结论。
五镜像只读检验 14,301 个分支，12,630 个分组及 1,671 个未替换弱入口。22 处相对尺寸参数已逐点核对，58 处裁剪里 48 处直接 true，另有条件值和共享跳板。货架 2f8e34c 为水平居中 min(视口宽度,ScaledMetric)，2f8de84 为 bottom 0 scrollContent。
下一批按实际 fixedSize 和间距复测，加入弹层、标签、分区和导出对比基准。CCContentMarginsModifier、CCSafeAreaPaddingModifier、T_Margins.swift 由负责人处理。
layout01162 的 layoutframes 4/23、layoutclip 16/2（通过/失败）。末项 layoutprobe 记录 AttributeGraph cycle 后未 DONE，弃用 _ScrollViewBoundsModifier。layout02 请求增加对照及兼容库导出基准。

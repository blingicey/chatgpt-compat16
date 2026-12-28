STATE: WORKING
基线 wip/layout 8d5eeba。先核对 containerRelativeFrame、scrollClipDisabled 及其实际调用，再做窗口坐标对照。尚无本轮 CI 结果或可摘取提交。
CCContentMarginsModifier、CCSafeAreaPaddingModifier、T_Margins.swift 由负责人处理。
layout01{161,162,164} 申请基线窗口对照 layoutframes、layoutclip，最后单测系统 _ScrollViewBoundsModifier 的时序。

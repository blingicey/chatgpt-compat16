STATE: WORKING

JOB G 基线 5132864。两版 CGF 正文均有 UIHostingConfiguration → MarkdownTextBlockView → TextKit 2 的自绘路径。CADisplayLink 驱动，前景覆盖按段设置和移除，布局和列表标号均在同一文本系统内。无真机因果证据。
- txt001_frag164 51961607991、txt002_frag162 51961626336，f2e9af6 独立宿主各 8/8，add/remove 直接绘制恢复完整透明度，不支持全局强制重新布局。
- txt003_reply164、txt004_reply162 比较 s12 和 s13 回调。等待结果。
- 保证 UnitCurve 在 0/1 的返回值精确，新增被动 text: 诊断。待验，暂不放行。

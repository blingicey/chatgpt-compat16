STATE: WORKING

JOB G 基线 5132864。两版 CGF 正文均有 UIHostingConfiguration → MarkdownTextBlockView → TextKit 2 的自绘路径。CADisplayLink 驱动，前景覆盖按段设置和移除，布局和列表标号均在同一文本系统内。无真机因果证据。
- txt001_frag164 51961607991、txt002_frag162 51961626336，f2e9af6 独立宿主各 8/8，add/remove 直接绘制恢复完整透明度，不支持全局强制重新布局。
- txt003_reply164、txt004_reply162 比较 s12 和 s13 回调。f0b413c 在 16.4（51962057312）和 16.2（51963433213）均为每组 11/18，行 body 多次更新，末块仅 1–2 次追加，只有 21 或 41 pt，应为 61 pt。两种回调均漏完成。峰值差异随运行变化，不能归为 s13 回归。
- 保证 UnitCurve 在 0/1 的返回值精确，新增被动 text: 诊断。txt005_build 51964556176 编译通过，尚未核实完整效果。txt006_cell164、txt007_controls 分离宿主刷新、原生状态和 Group，txt008_before 测同一套增强断言，暂不放行。

STATE: WORKING

JOB G · 555041a 基于 5132864。已在 UIHostingConfiguration 独立宿主定位并修复末块漏刷新。真机原图只有编号的具体原因未证实，目前没有补充设备记录。未打包，正在做应用进程回归。
- txt001_frag164、txt002_frag162 的直接绘制均恢复完整像素。txt003_reply164、txt004_reply162 收到行更新但末项仍为 21 或 41 pt，应为 61 pt。两种 onChange 投递均失败。另已修正 UnitCurve 的 0/1 端点。
- txt006_cell164 与 txt007_controls 分离 Group 和原生状态，确认 UIHostingContentView 是单元格宿主。txt008_before 51965651565 → txt009_after164 51966191101 仅修改 obs_support.c 的宿主识别，16.4 末行 0 → 371625/371625，修后 62/62。
- 555041a 在 txt010_after162 51966459327 为 62/62。text: 记录绘制与几何，保留 240 行上限。txt011_build 51967826046 设备库 904 实现、0 桩、0 缺导出。没有修改 apps/ 数据。
- txt012_final164 51968908114 为 62/62。txt013_hosts162 51968217325、txt014_hosts164 51968534612 的 profile,os,c,d,g,h 均为 456/456。txt015–026 按 JOB D 的 a/b/f 参数分别验证 328 与 342，均 taps=none。

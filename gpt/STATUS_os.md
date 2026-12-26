STATE: WORKING
JOB C · wip/gpt-os162 · 起点 971e2bb
- sim.yml 新增 runtime，默认 16.4。先请求 os001_c162 / os002_d162 两组独立宿主，尚未验证安装或运行。
- 正在建立 arm64 系统导出、重导出、三库实际绑定及 ObjC / SPI 对照。当前没有 16.2 设备日志，尚不能判定启动失败原因。勿据此出包。
- os003_inventory 中继返回 404，新工作流尚未注册到默认分支。os004_scan 从现有 build.yml 的可选输入调用同一 os16.yml，版本 16.2、16.4、16.0、16.1、16.3。

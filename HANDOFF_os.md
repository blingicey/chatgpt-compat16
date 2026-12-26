# JOB C · iOS 16 小版本兼容交接

**设备包必须用合并后的 profile 重新运行 patch_bin.py。请勿沿用 s12/s13 的补丁二进制。** 每个应用使用相同构建产生的三库。这里不制作 IPA。

## 复跑方法

在 macOS CI 运行 `os16.yml`，默认依次请求 16.2、16.4、16.0、16.1、16.3，单次最多并行三台 runner。新 workflow 尚未注册到默认分支时，已注册的 `build.yml` 设置 `inventory_versions` 即调用同一个工作流，此时只采集清单。普通构建保留 `inventory_versions` 为空，产物 `gptcompat16/iphoneos/compat.jsonl.gz` 记录三个最终设备库的安装名、加载命令、导出和未定义绑定。中继请求示例为

```json
{"workflow":"build.yml","note":"iOS inventory","inputs":{"inventory_versions":"[\"16.2\",\"16.4\",\"16.0\",\"16.1\",\"16.3\"]"}}
```

用一个命令检查一个 profile。将 APP 和 BUNDLE 改为合并后的应用键和树外解包的 .app 根目录。设备库参数也可使用三库目录。省略尚未取得的版本，仅传确有 `exports.jsonl.gz` 的版本，按需添加多个 floor 参数值。

```bash
python3 tools/os16_floor.py --app "$APP" --bundle "$BUNDLE" --compat "$BUILD/iphoneos/compat.jsonl.gz" \
  --baseline "$SCAN/os16-16.4/exports.jsonl.gz" --floor "$SCAN/os16-16.2/exports.jsonl.gz"
```

工具用 profile 的真实表重跑补丁，核对每份报告与仓库相符，解析主程序、所有保留的 Frameworks 及三库。临时补丁只在忽略的 `.ci/local/` 下，输出 `.ci/local/<app>/floor-16.x.tsv`。按加载路径和符号分别计算，检查强加载的空依赖、原始强绑定和由强降弱后意外为空的绑定。37 个协议描述符和项目已有的可空默认实现单独统计。其他原始弱导入只列出，不能据此保证调用路径都有可用性检查。

`os16_macho.py` 读取 arm64 Mach-O 的导出 trie、整库重导出、逐符号转发与改名，同时区分经典 bind/lazy bind 和 chained fixups。运行时遍历不离开 RuntimeRoot。对普通两级绑定从指定库出发，重导出递归防环，不把另一个库里有同名导出算成成功。TSV 的 `lost` 表示只在基线满足，`provider_changed` 表示重导出路径仍能找到该符号但最终提供者不同，`relocated` 仅供人工选择新绑定库。特殊 flat/weak lookup 只验证依赖闭包中的存在性，不模拟加载顺序、弱定义竞争或运行期 dlopen。模拟器符号表不能完全代表设备共享缓存。

新增 profile 时按唯一的短库名和符号复核缺口。真缺失项添加到 `apps/<app>/data/genuine_K.tsv`，确认能从其他库取得且 ABI 一致的项写 `relocated_K.tsv`。如有新的缺口，先实现并检查别名、弱引用及其调用条件，再按 `gpt/PROFILES_READY.md` 重建报告、重新构建、复跑上面的命令。不要把整份系统表或二进制放入 git。

## 模拟器

`sim.yml` 新增 `runtime`，默认 16.4。可传版本或 build。脚本检查运行时可用且 build 一致。独立宿主可按原方法传单组 `CC_SELFTEST`，也可由 `tools/os16_hosts.sh` 在一次构建中依次开不同设备，子目录分别保存结果。独立宿主不取应用。示例为

```json
{"workflow":"sim.yml","note":"16.2 host","inputs":{"app":"chatgpt328","runtime":"16.2","taps":"none","tag":"hosts162","extra":"CC_TEST_HOST=1 CC_OS_GROUPS=c,d,g,h,os"}}
{"workflow":"sim.yml","note":"16.2 first screen","inputs":{"app":"chatgpt328","runtime":"16.2","taps":"none","tag":"bare162","wait":"60","dump_at":"54","extra":"CC_BARE=1 CC_QUICK=1"}}
```

应用启动测试仅观察未登录首屏，不点击。核对 screen.png、running.txt、checks.txt、诊断与崩溃摘要。ObjC 和 SPI 差异复核见 [docs/os16_objc.md](docs/os16_objc.md)。未提供 iOS 16.2 设备崩溃日志。

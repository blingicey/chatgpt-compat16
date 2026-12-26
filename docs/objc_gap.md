# iOS 16 Objective-C compatibility

## 1.2026.342 的 ObjC 差异

对两版分别运行 `APP=<profile> python3 tools/objc_gap.py app <原始 .app> --data <profile 数据目录>/objc_app_objc.tsv`，范围为主程序与七个内嵌框架。单独检查 342 的 libswiftCompatibilitySpan.dylib，未发现 ObjC 类、类导入或 selector 引用。328 重建的库、类、详情请求和 selector 哈希与原表一致。342 的私有方法名不写入表。两版统计如下。

| 静态项 | 328 | 342 |
| --- | ---: | ---: |
| 系统库 | 150 | 156 |
| 导入类 | 672 | 690 |
| 请求运行时详情的类 | 31 | 35 |
| selector 哈希 | 14,118 | 14,391 |
| 在引用中也由应用实现 | 9,337 | 9,499 |
| 发现直接代码引用 | 10,403 | 10,684 |

342 新增 331 个 selector，移除 58 个。排除静态识别到的自有实现后，新进入直接引用集合的有 138 个。132 个能匹配 SDK 声明，匹配只能给出候选接收者。其余六个分三类，静态检查未覆盖动态派发的所有路径。

- CGF +0x60d75d8 和 XPLAT +0x944b58 对应 XPLAT 内两条带 D 标记的动态属性。未对系统类添加同名接口。
- CGF +0x8890850 和 +0x8890868 将回调 selector 和场景通知配对，经 +0x889377c 交给 `addObserver:selector:name:object:`。未验证回调对象在真机上响应这些消息。
- CGF +0x70e824、+0x70e844 的 `pencilKitResponderState` 和 +0x70e838 的 `setActiveToolPicker:` 与 +0x70e85c 的 Swift visibility setter 同属 PaperKit 控制器。已找到的视图构造入口在 +0x6fcea0 检查 iOS 26.0，+0x6fcea4 的失败分支到 +0x6fcf28，跳过视图构造。这个上层判断不能证明其他所有实例化入口都受保护。

### API 逐点复核

- 首批崩溃中涉及的 `UITraitCollection.imageDynamicRange` 现在于 CGF +0x6fa4bf0 读取，+0x6fa4bfc 调用 Swift 可变 trait setter。原先的两侧兼容实现均保留。新增的 `UIUpdateInfo.completionDeadlineTime` 在 +0x988173c 取 selector，+0x9881744 调用，现有替身已将该字段设为目标帧时间。
- `isReadyForDisplay` 也出现在 iOS 17.4 的 AVSampleBufferDisplayLayer。CGF +0x47e451c 调用 `AVPlayerLayer.playerLayerWithPlayer:`，+0x47e4528 将返回值写到 +0x18，+0x47e3ce4 调用前从 +0x18 取接收者。另两处 +0x47e4dd4、+0x4bbaf24 是 key path 的 getter 和 selector helper，+0xa01a030 和 +0xa056258 两份描述的根类型均为 AVPlayerLayer。AVPlayerLayer 自 iOS 4 已有该属性，保留系统实现。
- CGF +0x3357188、XPLAT +0x268780 分别直接设置 iOS 17 引入的 accessibilityFrameBlock 和 accessibilityHeaderElementsBlock。兼容库仅添加系统缺少的 block 属性，按对象复制 block，在原有 setter 可用时提交赋值时的快照。不会随之后的布局或 VoiceOver 查询反复求值，空矩形不写入。
- 新增强导入 PKToolPickerItem、PKToolPickerInkingItem、PKToolPickerEraserItem、PKToolPickerLassoItem。Swift 分配初始化器使用系统 PKInkingTool 和 PKEraserTool，套入相应的 ObjC 替身。CGF +0x70f454 调用 `initWithToolItems:`，兼容路径从原生调色板选择列表的第一件工具。+0x70e80c、+0x70eb78 写读 accessoryItem。iOS 16 只保留该对象，不提供自定义调色板或显示额外按钮。

静态 UIKit 专项检查使用 `tools/objc_ui.py`。CGF 命中 38 个类引用位置和 93 个 selector 引用位置，没有找到脚本识别的版本检查。XPLAT 命中 14 处和 17 处，其中 12 处有形似 iOS 26 判断且失败跳过引用的分支，6 处只在附近命中，13 处未判定。此项只覆盖固定 API 清单，不证明全部调用路径。

### 342 的 SDK 与运行时对照

`apiscan.yml` 51916443566（75b9c24）中 `tools/objc_new_api.py` 扫描 179 个框架，日志的编译错误和未解析项均为 0。iOS 18.6 和 16.4 均完成 15,205 个查询，分别枚举 77,717 和 59,936 个独立类名。iOS 16.4 无法加载 AlarmKit、DeclaredAgeRange、FinanceKit、FoundationModels、ManagedApp、MarketplaceKit、PaperKit 和 Symbols。这个任务只运行系统 API 查询工具，不加载应用或本次兼容库。

`tools/objc_gap.py cand` 生成 `apps/chatgpt342/data/objc_candidates.tsv`，含 292 个必查项、11 个较新接口、685 个提示项和 35 个缺失类（17 强、18 弱）。与 328 相比，原 277 个必查项保留 276 个，新增 16 个。其中 12 个是工具选择器及其条目方法，两个是无障碍 block setter，一个是 UIUpdateInfo 的时间属性，还有一个是上文的 AVSampleBufferDisplayLayer 同名候选。原 19 个已审查例外在这两版的类导入和 selector 标志完全一致。

仅对 342 固定清单中的 `-[AVSampleBufferDisplayLayer isReadyForDisplay]`，当来源、版本、标志与参考编码均吻合且运行时结果为 GAP 时，验证器才将此项计入已审查。该项仍在原始缺口清单中，`verify` 仍以非零退出。缺类、记录不全和编码不符不会被豁免。`tools/objc_gap.py inc` 从已提交的两个 TSV 再生成清单，与扫描产物直接生成的 include 逐字节相同。

### 342 的独立宿主与设备构建证据

- 51916294759（1fa1e60）在启动独立宿主时收到 FBSOpenApplicationServiceErrorDomain 4，未执行任何断言。
- 在 33c42dc 上，51917461120 的模拟器构建明确排除两组新实现，`objc342` 为 1 项通过、9 项失败，只有原生 AVPlayerLayer 的检查通过。未找到目标类或方法时不会进入依赖它的断言。启用实现的 51917476886 为 19/19，涵盖 block 写读与清除、四个类绑定、两个 Swift 构造器、套索选择和 accessoryItem 往返。该轮工作流因另一组 `std342` 失败。
- 51917672577（303ea65）在 iOS 16.4 独立宿主完成 `objc342` 19/19、`objc` 35/35。运行时检查覆盖全部 988 对、35 个类。17 个强导入类均由兼容库提供，18 个弱类仍缺失。292 个必查项中，兼容层实现 262，系统实现 9，动态响应 1，已审查缺口 20，未审查缺口 0。262 个替身中 210 个有参考编码且匹配，其余 52 个无直接参考编码。清单或 ABI 错误为 0。宿主未加载原应用，未验证应用动态方法、VoiceOver 或实际绘图路径。
- 设备构建 51918392946（023a2e1）的 `exported.txt` 包含四组 Picker class/metaclass 和两个 Swift 构造器，未列入 `stubs.s` 或 `missing_data.txt`，没有 `objc342` 和 `pencil342` 自测入口。未在设备运行。

## 328 integrated checks

The iOS 16.4 application workflow `049_integrated` passed. The standard Objective-C test passed 35/35, the ownership test 8/8, the composer 22/22 and the combined conversation fixture 16/16. The latter two run in independent windows in the application process. They do not exercise the signed-in conversation controller.

* The ownership test measured seven native display frames, three primary callbacks and two callbacks added during the first frame. It disabled the replacement link at native frame three. The queue delay was 0.004 seconds, the first and last callbacks arrived at 0.015 and 0.082 seconds, and the check completed in 0.214 seconds. No callbacks arrived from the 96 released links or the link whose view had disappeared.
* The inventory checked 969/969 pairs and 31/31 classes. All 13 strong replacement classes resolved. The 277 mandatory results were 248 replacements, nine system methods, one dynamic response and 19 reviewed exceptions. All 203 available replacement reference encodings matched. The remaining 45 lack direct reference encodings. There were no additional gaps or inventory errors.
* The 18 weak classes were absent and nine of 11 later API pairs remained unavailable. The UI availability scan repeated the findings of `041_all` exactly. The protocol pass matched 274 of 624 unique names. The static analysis still leaves 210 directly referenced names without SDK or registered protocol declarations. The review below describes the uncertain receivers and version checks.
* Metadata enumeration took 23.626 seconds in the background. The candidate phase finished at 39.594 seconds elapsed. The UI probes took 0.074 seconds on the main thread. Run the inventory separately from latency measurements and leave enough time for the final completion marker.
* The application inventory found all three WebKit replacements. Their behavior was tested separately in the standalone host, including `050_conform`. The replacement stores are isolated in memory and **do not persist across process exits**. Removal explicitly returns an unsupported error. A new UUID requested off the main thread can return nil. See the WebKit section for caller risks.

## What is measured

The deployment target of the input is iOS 18.0. The last device exception was an unrecognized `-[UITraitCollection imageDynamicRange]` during conversation view loading. The back-fill returns `UIImageDynamicRangeUnspecified` for ordinary iOS 16 trait collections. A runtime name alone does not fix a missing dyld binding. Each replacement class has a linkable `_OBJC_CLASS_$_` definition, and the smoke test compares the result of `dlsym` with the Objective-C runtime lookup.

The inputs have different strengths. `apps/chatgpt328/data/objc_app_objc.tsv` stores 14,118 selector hashes from eight images, flags for methods defined by the app and direct code references, and per-image class import strengths. Names in public SDK headers and runtime method lists can be matched to those hashes. A selector match does not determine which receiver the app uses. A missing direct reference is inconclusive for Swift bridging, dynamic dispatch and callbacks. `gpt/missing_classified.tsv` supplies strong and weak binding evidence. The reference counts below count adjacent GOT loads found in the first audit, a lower bound rather than call counts.

## Inventory scope

`001_api` scanned 179 framework headers with no reported parse errors or unparsed declarations. The runtime tool queried 14,982 class/selector pairs on both iOS 18.6 and 16.4. It enumerated 77,696 and 59,915 distinct class names, with 56,569 in common. On common classes it found 3,298 top-level method gains, including 440 on public classes. The SDK could not load AlarmKit and DeclaredAgeRange on either runtime, and additionally FinanceKit, ManagedApp, MarketplaceKit and Symbols on 16.4. The old scanner output was not in the worktree for an exact before/after diff.

`009_inventory` generated the checked-in candidate list from this scan. It contains 277 mandatory pairs including replacements, 11 pairs introduced after iOS 18.0 and 681 informational pairs. Of the latter, 221 concern private methods on public types, 52 concern private classes, four concern unavailable declarations and 404 concern implementation of older protocols. Installing broad fallbacks for optional protocol methods would change UIKit feature checks. See `apps/chatgpt328/data/objc_candidates.tsv` for the per-pair rationale and observed method encodings. The row classes represent the scanner's confidence, not an observation that the app sent the message. `shim/ObjCInventoryData.inc` is the 328 fixture. Simulator builds now regenerate the include from the selected profile with `tools/objc_gap.py inc`. An app without an inventory can build and run ordinary tests, but cannot pass an inventory check. The device build excludes the inventory.

## Strong class gaps

The merged baseline `000_build` had 28 missing Objective-C class targets. The simulator compile `005_simcompile` exported all ten strong ones in the following table. The missing-data count fell from 248 to 238, with the 37 reserved requirement and associated-type descriptors left null. The other three strong replacement classes were already present in the baseline (`AVAudioApplication`, `AVCaptureDeviceRotationCoordinator`, `ASWebAuthenticationSessionCallback`).

The device-library export list in `019_device` contains all thirteen strong classes and no `_cc_selftest_*` or `_cc_traits_smoke` test entry point. A local text comparison found the same 969 method keys and classifications in the two generated inventory files. App run `016_explore` crashed in Swift reference counting before any inventory output was written, so it provides no evidence of selector coverage.

| Class | Import and observed GOT loads | Behavior and limitations on iOS 16 |
| --- | --- | --- |
| AVCaptureEventInteraction (17.2) | CGF 1 | UIInteraction lifecycle and enabled state. No hardware shutter delivery. |
| MXSignpostRecord (17.0) | CGF 0 | Metadata available for type checks. The older diagnostic API produces no new records. |
| UIStandardTextCursorView (17.4) | CGF 1 | Tint-colored, steady cursor. |
| UITab (18.0) | CGF 0 | Provider-created view controllers mapped to the old tab bar, selection, visibility, accessibility identifiers and badge propagation. No sidebar. |
| UITextItemMenuConfiguration (17.0) | CGF 0 | The Swift allocating entry can return an actual instance. The older text view has no item-preview pipeline. |
| UITextSelectionDisplayInteraction (17.0) | CGF 0, XPLAT 0 | Weak view/input references, activation and cursor. Standard input controls retain system rendering. Custom selection handles are unsupported. |
| UIUpdateActionPhase (18.0) | CGF 4 | Ordered singleton phases on the display link. |
| UIUpdateLink (18.0) | CGF 5 | CADisplayLink and weak anchors. Ordered callbacks share the display timestamp. They do not run at distinct transaction boundaries. |
| UIViewControllerTransition (18.0) | CGF 0 | Standard presentation without zoom. |
| UIZoomTransitionOptions (18.0) | CGF 4 | Options accepted, provider contexts never fabricated. |

## Weak class gaps

The scanner reports public introductions at 18.4 for UIConversationEntry, UIInputSuggestion, UIMessageConversationContext, UIMessageConversationEntry and UISmartReplySuggestion. BGContinuedProcessingTask and BGContinuedProcessingTaskRequest also existed in the iOS 18.6 runtime but had no public SDK declaration in the scan. The other eleven classes were missing from both runtimes. The exact release for those thirteen types is unconfirmed.

The 18 remaining class names were weak imports on every referencing image in the original binding tables. No compatibility class is synthesized for these names. The later APIs must remain detectable as unavailable. Weak linkage is not proof that every caller tests availability. The current worktree has no original framework for a fresh per-instruction guard audit.

| Importers | Class names |
| --- | --- |
| CGF | AVCaptureDeviceDescriptor, AVCaptureDeviceDirectionCoordinator, MKReverseGeocodingRequest, UIConversationEntry, UIHingeInteraction, UIInputSuggestion, UIMessageConversationContext, UIMessageConversationEntry, UIPhotoSearchSuggestion, UISmartReplySuggestion |
| XPLAT | UICornerConfiguration, UICornerRadius, UIGlassContainerEffect |
| CGF and XPLAT | BGContinuedProcessingTask, BGContinuedProcessingTaskRequest, UIGlassEffect, UIScrollEdgeEffectStyle, UIScrollEdgeElementContainerInteraction |

## Application results on iOS 16.4

Application run `018_legacy` finished the inventory, including 66,463 classes, 1,191,630 method entries and 568,630 distinct selectors. It checked all 969 candidate pairs and 31 class names. All 13 strong class bindings resolved to the shim. The 18 absent classes were weak imports. The overall workflow failed, and the custom trait copy smoke check failed. These inventory measurements stand independently of those test failures.

| Mandatory pairs | Count | Evidence |
| --- | ---: | --- |
| Replacement method | 248 | All 203 with a reference encoding matched. The remaining 45 comprise 42 mutable trait methods, two UITextView writing-tools methods and UIUpdateInfo.modelTime. |
| System method | 9 | Four AVSpeechSynthesisVoice properties and five inherited UIView methods on UIStandardTextCursorView. |
| Dynamic resolution | 1 | AVSpeechSynthesisVoice.gender. |
| Unresolved | 19 | All receiver classes were present. The reasons to retain each exception are listed below. |

Run `020_fixture` checked the same table in a standalone simulator scene. It reported 24 unresolved pairs because the standalone host did not load MetricKit. All five additional methods resolved in the real application. The host now links MetricKit explicitly. The first fixture detected failures of custom trait independence and style change delivery. The fixes separate one-element trait merges from their inputs and observe explicit style overrides on registered environments.

In `024_components` the standalone host matched all 277 mandatory application rows exactly. Its Objective-C fixture passed all 29 assertions, including the custom trait, original collection independence and callback checks. The style went from light to dark, with one callback and no horizontal-size-class callback. The independent composer fixture passed 22 assertions. The combined workflow still failed a separate scroll test. Application run `026_glyph` subsequently passed the custom trait and original collection checks as well.

Application run `030_all` passed **35 of 35 Objective-C checks** and 22 of 22 composer checks. The six extra Objective-C checks covered tab accessibility, hiding and restoring tabs, disabled buttons, weak link lifetime and absence of ticks after release. The clock check also verifies that callbacks receive the actual sender on the main thread. The verifier compared 203 of 248 replacement encodings and reported 19 reviewed gaps, zero new gaps and zero inventory or ABI errors. The full combined workflow failed outside these checks.

Standalone run `034_daily` repeated all 35 checks with the bulk inventory on a utility queue. It enumerated 59,111 classes and 1,096,832 methods in 3.119 seconds off the main thread. The candidate phase completed at 3.441 seconds. The representative UI smoke probes took 0.182 seconds on the main thread. The 277 mandatory statuses matched the application counts. The host does not contain the original application's selectors, so this timing excludes the application-specific selector and protocol scans.

The separate host in `036_border` finished its metadata pass in 2.636 seconds, its candidate phase in 2.889 seconds and its main-thread probes in 0.126 seconds. The host stopped during a subsequent test, before the later self-tests. Device-library build `038_device` still exported the replacement types without the simulator test entry points.

Application run `041_all` enumerated 66,466 classes and 1,191,653 method entries. Its metadata pass took 14.863 seconds on a utility queue and the inventory reached the end of the candidate phase at 15.088 seconds. The UI smoke probes took 0.044 seconds on the main thread. The protocol pass took 0.509 seconds and matched the earlier 274 names. The measured background duration is significant. This opt-in diagnostic should be disabled for performance measurements.

### Lifetime regression

Use `CC_SELFTEST=objclife` to exercise the replacement frame scheduler in the foreground. The first group creates 96 links, disables half of them explicitly and drops all 96 at a pool boundary. The test checks that none remain and no stray frames arrive. A separate link loses its view anchor while its handler retains an independent object. The test checks that the scheduler stops and releases the handler. Finally a background task queues a frame rate, callback and enable change. The callback adds another callback during the first frame. The expected order is three primary callbacks and two secondary callbacks, all on the main thread. The second secondary callback stops the link. The expected result is `DONE objclife pass=8 fail=0`.

This exercise checks bounded ownership and delivery. It does not exercise every application capture graph, a retained owner that also owns the view, device refresh-rate limits, long-running battery use or scene transitions under memory pressure.

Both `041_all` in the application and `042_fixture` in the standalone host passed 8 of 8 lifetime checks. The application also passed 35 of 35 standard Objective-C checks and repeated the 19 reviewed gaps with no unreviewed gaps or encoding mismatches. Unrelated test failures kept both workflows from passing as a whole.

Run `045_webstore` recorded only one primary callback and no secondary callbacks by the original fixed two-second deadline. Six of the eight assertions passed. That run did not measure independent display frames, so it cannot distinguish simulator stalls from a delivery issue. The revised test logs the native CADisplayLink frame count, activation state, queue latency and callback times. It waits for both secondary callbacks and two additional native frames after disable, with a 6.5-second deadline. A timeout or an extra callback fails the test.

Standalone run `050_conform` passed all eight revised lifetime checks. It observed seven native frames, disabled the link at native frame three, and received exactly three primary and two secondary callbacks. The test took 0.218 seconds with no orphan callback. It also repeated all eight WebKit checks and all 16 combined input, streaming and scroll checks. These timings describe one simulator run.

### Unmatched selector references

In `018_legacy`, the app images contained 17,281 selector references. Of the references absent from the system and shim, the static app definitions accounted for 6,961. The checker deduplicated the remaining references by image and selector, yielding **776 pairs across three images, or 624 distinct selectors**. The following classification matches these names to the SDK scan and the app's static code-reference flags. It is independent of the per-receiver table above.

| SDK match | Direct code reference | No direct reference found |
| --- | ---: | ---: |
| Class or category member | 15 | 1 |
| Protocol only | 1 | 232 |
| No match in scanned headers | 280 | 95 |
| Total | 296 | 328 |

Of 233 protocol-only selectors, 204 appear on a protocol whose name includes Delegate, DataSource, Listener or Observer. Examples include edit menus, text attachments, Writing Tools, app lifecycle and tab selection callbacks. A protocol declaration alone does not show that the app sends a message to a missing implementation. The one class selector without a direct reference is Metal's shader validation setting.

Of 16 directly referenced names in the SDK, 12 have iOS 18.4 declarations. They include conversation context, message entries, CarPlay list loading, a URL-session configuration property and a text input delegate callback. The remaining four require separate analysis.

* `automaticStyle` is public on UIHoverStyle, which has no class import. It also appears as a private UIPointerStyle selector on the newer runtime. The receiver is unknown.
* `exceptionName` belongs to a newer MetricKit exception object. The iOS 16 diagnostic shim returns nil for exceptionReason.
* `willBegin` and `zoomedViewController` are provided by newer zoom transition context types. The presentation shim uses ordinary transitions without invoking those providers.

The loaded framework set matters. In `023_route` the earlier scan saw 61,691 classes and 913 unmatched pairs, or 755 unique selectors. All 277 mandatory outcomes were identical to `018_legacy`. The 131 additional names were SDK protocol declarations, including 127 Metal methods, two UIApplicationDelegate methods and two UITabBarControllerDelegate methods. All 17 with direct code loads were Metal methods.

### Registered protocol evidence

Run `026_glyph` reproduced the 624 names in `018_legacy` exactly. A separate background scan of 13,337 registered Objective-C protocols took 0.437 seconds and matched 274 names. The following table uses the actual required/optional method lists from that process.

| Runtime declaration | Direct code reference | No direct reference found |
| --- | ---: | ---: |
| Optional | 46 | 165 |
| Required | 24 | 39 |
| No declaration in the registered Objective-C protocols | 226 | 124 |

All 70 directly referenced names that matched a runtime protocol had a declaration in the app bundle. Of these, 48 had a declaration on a protocol with a delegate-like name. A declaration does not identify the receiver, and a required declaration by itself does not verify a conformer's implementation. Of the 226 remaining directly referenced names, 16 were matched to the SDK as described above. That leaves **210 direct names without either kind of declaration**. By image, 60 are unique to CGF, 117 unique to XPLAT, 19 unique to the media framework and 14 shared by CGF and XPLAT.

These names include callbacks and features beyond the scanned SDK. Check newer scroll edge treatments, navigation pop gestures, tab-bar minimization, glass controls, corner configuration and web-view content insets during device testing. Some associated classes are weak imports. The setter or getter on an older receiver still needs a caller check. Avoid installing guessed methods on existing classes, especially where the return value could be a struct.

### UI code references

The targeted scan in `030_all` counted 34 UIKit class references and 99 selector references in CGF, plus 14 class references and 17 selector references in XPLAT. These are static instruction matches, and the same API can have many references. The scan confirmed references to `imageDynamicRange`, three zoom-context `willBegin` references and three `zoomedViewController` references in CGF, plus seven `automaticStyle` references across the two images. It found no named availability stubs in either image. Consequently, the first pass could not establish which references have OS-version guards.

In `041_all`, eight XPLAT calls matched a repeated unnamed check with arguments shaped like an iOS 26.0.0 comparison. A forward failure branch appeared to skip 12 references, including glass, automatic-style and scroll-edge API. Six more references had such a call nearby. The remaining 13 XPLAT references and all 133 CGF references were inconclusive. This is a prioritization aid only. The target's identity and all call paths remain unproved.

## Reproduction

1. Use the same `app` input throughout. Run `apiscan.yml` with `runtime=1`. It scans SDK declarations, compiles the simulator-only inventory tool, and compares two installed simulator runtimes without realizing app classes.
2. Run `build.yml` with the scanner run ID as `api_run`. That run writes the inventory to its artifact. For subsequent simulator builds, regenerate and check in the matching profile's candidate TSV. Run the following from the root with `APP` set and `rt` pointing to the scanner artifact's runtime subdirectory.

   ```sh
   source tools/app_profile.sh
   python3 tools/objc_gap.py cand rt/api_app.tsv.gz rt "$APP_DATA/objc_app_objc.tsv" --tsv "$APP_DATA/objc_candidates.tsv"
   ```

3. Run `sim.yml` with `CC_SELFTEST=objc CC_OBJC_INV=1 CC_OBJC_INV_AT=32` and enough time after second 32. `selftest_objc.txt` checks class bindings, actual getters and interactions, tab selection, callbacks and the frame clock. `objc_gap.txt` records system, dynamic or shim ownership per pair. Each mandatory pair without a class or method is unresolved. The file reports unavailable inventory inputs as errors. `objc_unimpl.txt` additionally lists unmatched selector references after excluding app-defined methods. These can include optional protocol methods, methods on newer types, dynamically resolved messages and missing frameworks.
4. Run `python3 tools/objc_gap.py verify "$APP_DATA/objc_candidates.tsv" sim-result`. This checks every table row, the strong class list, mandatory method results and replacement method encodings where a reference exists. It exits nonzero on a missing mandatory method, even if a documented exception applies. The standalone fixture checks unreviewed gaps and ABI errors separately. A signature match cannot prove ownership conventions, block argument signatures or functional behavior.
5. Compare the launch screenshots, process status, exceptions and safety log. Workflow completion alone cannot establish that the app stayed alive.
6. Add `CC_OBJC_PROTOCOLS=1` to an application inventory run to classify the unmatched set against registered Objective-C protocol declarations on a utility queue. `objc_protocols.tsv` contains selector hashes and declaration flags. It does not realize application classes. Run `python3 tools/objc_gap.py unmatched "$APP_DATA/objc_app_objc.tsv" sim-result rt/api_app.tsv.gz` to correlate the protocol evidence and the SDK. A standalone host has no application references to classify. The bulk metadata scan also uses a utility queue. Dynamic method resolution and UI probes run on the main thread. Check `objc_inv_progress.txt` for separate timings and the final `done` marker.
7. The optional read-only `tools/objc_ui.py` scan takes the original CGF and XPLAT paths before simulator processing. It reports a fixed list of public UI names. A `skip-N` result means that the nearby availability test appears to branch over that reference on older OS versions. `near-N` indicates only a nearby availability lookup. The additional `shape` marker means the target was unnamed. This heuristic requires version-shaped arguments, boolean branches and at least three distinct calls to the same target. Neither a named nor an inferred check proves that it dominates all paths. Unknown results include caller guards, helper functions and inlined or indirect checks.

## Selectors that need special handling

The following cases remain in the mandatory table. They need an explicit review when reported by the simulator. The inventory uses class metadata, so a missing implementation on a base class can have a different interpretation from an observed exception on an instance.

| Candidates | Count | Decision |
| --- | ---: | --- |
| NSURLProtocol.task | 1 | Public iOS 8 API. A base-class method-list difference can reflect a class cluster or forwarding on real instances. Preserve system dispatch. |
| CKSyncEngine.state, CKSyncEngineConfiguration.delegate and setter, PKDisbursementRequest merchant and network properties | 8 | These classes have iOS 17 SDK introductions, no direct class import in the app inventory and only shared selector names as evidence. Avoid registering methods on iOS 16 private implementations of CloudKit and payment classes. |
| GCController.input, GCGearShifterElement.sources, GCSteeringWheelElement.sources | 3 | No class imports and no identified controller usage. A generic input or sources name is insufficient evidence to supply a fake hardware object. |
| MTLCompileOptions.maxTotalThreadsPerThreadgroup and shaderValidation on four Metal descriptors | 5 | No direct selector load in the static scan. Leave system driver behavior intact. |
| AVContentKey.revoke, ASAuthorizationPlatformPublicKeyCredentialRegistrationRequest.setExcludedCredentials: | 2 | These operations have no verified equivalent on iOS 16. A no-op would incorrectly imply that rights were revoked or an exclusion policy was enforced. Both receiver classes lack direct imports but framework-produced instances remain possible. Do not infer support for protected-content or credential registration flows. |

The 11 later-release pairs are separately marked W. They include CarPlay loading indicators, indexing callbacks, a URL-session configuration flag, tab enabled state, input suggestions and conversation context. Only the tab replacement exposes the later enabled property. Weak or later API markers cannot establish which checks the machine code executes.

## Runtime limits

* Registration adds missing methods to named classes only. The existing implementation wins for both direct and inherited methods. Adding a method still changes `respondsToSelector:` and can cause an app to choose a newer path. The iOS 16 shims retain settings for unsupported visual effects without providing all their rendering behavior. The accessibility expansion getter on NSObject has particularly broad scope. Never treat a positive selector probe as proof of hardware, system-service or private API support.
* UIKit views, tab providers, interaction attachment and trait registrations require the main thread. A trait token stores its previous collection, filters by requested keys and clears the handler when unregistered. The base hooks call the original implementations first. Registrations that strongly capture their owner still need explicit removal or a weak capture.
* UIUpdateLink uses a weak reference to its scene or view. Its CADisplayLink retains a proxy that acquires the actual link only for the duration of a callback. Enable, rate and action-list changes from other threads are queued on the main thread, so a background setter may return before a read sees its change. Each frame uses a snapshot of the actions. Disabling the link stops later actions in that tick. Registered blocks are retained for re-enabling. A handler that captures its owner strongly can still form a cycle. Prefer the sender argument or a weak reference. An active link drops its handlers when the anchor disappears. There is no exact equivalent of UIKit 18's update scheduling or low-latency phases.
* The frame fallback runs a display link for as long as the link is enabled and has work. On iOS 16 the continuous-update flag cannot reproduce UIKit 18's idle scheduling. Measure frame cost and battery use on device. A zoom request uses ordinary presentation. Custom text selection lacks system handles, and per-axis scroll properties store settings without reproducing every gesture behavior.
* The media renderer shim returns the older display layer. Its queue and flush operations are available, but newer renderer-specific type checks can fail. The AVAudioFile close shim has no equivalent early file close on iOS 16. File lifetime still controls finalization. A hardware or recording test is necessary before relying on an immediate flush.

## WebKit store isolation

The original fallback shared WebKit's default data store across profile identifiers and reported success without deleting anything. This was unsafe for profiles that expect separation. The replacement installs the three methods together on iOS 16 only if the factory, identifier getter and removal method are all absent. Existing WebKit implementations take precedence. No default store is requested or changed.

Each distinct UUID requests a separate `nonPersistentDataStore`. Equal UUID values return the same object during the process lifetime. An associated UUID identifies the store. The lookup table holds strong references to maintain identity, so memory use can grow with the number of distinct profiles. No persistent profile is created, removed or restored. Removal reports `NSCocoaErrorDomain / NSFeatureUnsupportedError` asynchronously on the main thread and leaves the in-memory objects in place.

Use the factory on the main thread. The cache can return an existing object from a background lookup, but a **new UUID on a background thread returns nil**. This avoids waiting on a blocked main queue or substituting a shared profile. A caller assuming the SDK's nonoptional return may trap in this unsupported situation. Invalid identifiers and failure to create a distinct nonpersistent store also return nil. WebKit operations remain subject to the framework's thread requirements.

Run `CC_TEST_HOST=1 CC_SELFTEST=webstore CC_OBJC_INV=1 CC_OBJC_INV_AT=5` with at least 35 seconds. The test first checks that all three method implementations point to the shim. It uses synthetic UUID values without logging them, compares object identity and persistence flags, checks rejection of off-main creation, and verifies that a removal request returns one unsupported error without changing either object. It never opens a web view or accesses a network, account, cookie, browser session or website data. These checks establish local object-level separation only. They cannot establish whether every app path handles the loss of persistent storage or a refused removal.

The standalone host in `045_webstore` passed all eight WebKit checks. All three methods were attributed to the shim with the expected encodings. The inventory still reported 248 replacements, nine system methods, one dynamic result, 19 reviewed gaps, no unreviewed gaps and no ABI or inventory errors. The device-library export check in `046_checks` included all 13 strong classes and no WebKit fixture, Objective-C smoke or self-test entry points.

## Device checks

Validate the actual conversation controller, text selection, keyboard dismissal, dark-mode switching and rendering during continuous updates. The simulator does not reproduce real capture hardware, MetricKit payloads, high-refresh-rate timing or all framework availability. The trait bridge listens for UIKit 16 trait changes on registered views and controllers. Subclasses that skip the base implementation, custom trait propagation, and exact transaction timing remain outside this guarantee.


# ChatGPT 342 · iOS 16 兼容层首帧覆盖

共 **187** 个渲染目标（441 个导入符号），已有执行证据 **73** 个。新增独立宿主三版本五步均通过 **0** 个，合计 **73** 个。首表按初始缺口排列。同一风险级别内先看直接调用多的目标，再看类型引用数。

调用、取址、类型为静态计数。路径相对 shim/。~ 表示由调用者推得的候选，^ 表示前后两个已标记函数同模块的区间推测，? 表示未归属。无直接调用时列出引用模块。完整名称和模块计数见 [导入明细](cover_imports.tsv)，每个直接调用点见 [调用清单](cover_calls.tsv)。

## 开始时没有已核实的渲染测试

|目标|实现|调用 / 取址 / 类型|镜像和样例偏移|模块|风险|既有测试|新用例及通过版本|
|---|---|---:|---|---|---|---|---|
|View.visualEffect|Scroll.swift:1627|18 / 34 / 20|CGF+1bea6cc|~TibroCore、^ChatGPTConversationHome、~ChatGPTCalpicoRooms 等14|图入口|—|visual 待验|
|PagingScrollTargetBehavior|Scroll.swift:218|17 / 19 / 6|CGF+1eb8278|^ChatGPTImageGen、~ChatGPTImageGen、^ChatGPTMessages 等5|图入口|—|inputs 待验|
|Environment.required|SwiftUIObs.swift:72|9 / 0 / 0|CGF+4cb9900|~ChatGPTBrowserAuth、~ChatGPTPresentation、^ChatGPTPresentation|trap|—|environment 16.1 16.4|
|View.scrollTransition|Scroll.swift:1631|3 / 1 / 3|CGF+2ab6a00|^ChatGPTFamily、^ChatGPTPlaces、~ChatGPTConversationHome|图入口|—|scrollEffect 待验|
|ForEach.map|G_MapView.swift:141|2 / 0 / 0|CGF+6d70528|^ChatGPTPlacesUI|重解释|—|map 待验|
|Map.position|G_MapView.swift:47|1 / 0 / 0|CGF+6d6f134|~ChatGPTPlacesUI|重解释、布局|—|map 待验|
|MapContentView|G_MapView.swift:8|0 / 0 / 1|CGF body+b2d233c|ChatGPTPlacesUI|重解释|—|map 待验|
|LinkShapeStyle|Tabs18.swift:353|2 / 4 / 0|CGF+7917e50|^ChatGPTBugReportLocalToolsPlugins、^ChatGPTRemindersLocalToolsPlugins|布局|—|link 16.1 16.4|
|_TextRendererViewModifier|Tabs18.swift:293|1 / 2 / 3|CGF+7fc144c|^OAIMarkdownUI|布局|—|renderer 16.1 16.4|
|Shape.buttonBorder|G_ButtonBorder.swift:6|1 / 0 / 0|CGF+9334414|^SwiftUIStyleguide|布局|—|borderShape 待验|
|_GeometryGroupEffect|Animation17.swift:439|0 / 23 / 41|CGF body+a99094e|ChatGPTMessageInput、ChatGPTImageGen、^ChatGPTMessageInput 等36 +?|布局|—|safeArea 16.1 16.4|
|_ShapeSubtraction|Tabs18.swift:371|0 / 1 / 3|CGF body+aa2227e|ChatGPTBusinessAgentUI、TibroCore、SwiftUIStyleguide 等4|布局|—|subtraction 16.1 16.4|
|FillShapeStyle|Tabs18.swift:361|0 / 0 / 2|CGF body+b3649f6|ChatGPTMessageInputUI|布局|—|hierarchy 16.1 16.4|
|HierarchicalShapeStyleModifier|Tabs18.swift:365|0 / 0 / 2|CGF body+b3649f6|ChatGPTMessageInputUI|布局|—|hierarchy 16.1 16.4|
|PlaceholderTextShapeStyle|Tabs18.swift:357|0 / 4 / 0|CGF ldr+6f4ae0|~ChatGPTBugReport、^SwiftUIToolbelt|布局|—|placeholder 待验|
|View.hoverEffect|SwiftUIView.swift:274|75 / 114 / 115|CGF+236e1c8|~SwiftUIStyleguide、~ChatGPTReadAloud、~ChatGPTVoiceFeedback 等41 +?|常规|—|hover 16.1|
|PlaceholderContentView|Animation17.swift:237|74 / 102 / 78|CGF+1c17d7c|^CodexRemoteThread、^ChatGPTCalpicoRooms、^ChatGPTMessageRow 等22 +?|常规|—|transaction 16.1 16.4|
|View.animation|Animation17.swift:418|70 / 86 / 81|CGF+1c7d43c|^ChatGPTMessageInputUI、~ChatGPTImageGen、~ChatGPTMessageInputUI 等33 +?|常规|—|animation 16.1 16.4|
|Image.resource|SwiftUIScene.swift:349|48 / 0 / 0|CGF+1e0868c|~TibroCore、~ChatGPTSettings、^ChatGPTSharing 等28 +?|常规|—|resourceImage 16.1|
|SafeAreaPaddingModifier|Misc17.swift:319|37 / 66 / 32|CGF+2063460|~SwiftUIStyleguide、^ChatGPTProjects、~ChatGPTProjects 等21 +?|常规|—|safeArea 16.1 16.4|
|Color.mix|Batch5.swift:87|32 / 0 / 0|CGF+2079ae8|^ChatGPTCloudBrowser、~TibroCore、~ChatGPTNotifications 等15|常规|—|mix 16.1|
|View.defaultScrollAnchor.role|Scroll.swift:1510|27 / 54 / 32|CGF+1eb8ec4|~ChatGPTLogin、~CodexRemoteThread、~ChatGPTCalpicoRooms 等19 +?|常规|—|anchor 待验|
|UITraitDefinition|UIKitTraits.swift:11|25 / 0 / 98|CGF+57d6338|ChatGPTCalpicoRooms、ChatGPTElicitationUI、ChatGPTConversationInterface 等8|常规|—|platform 待验|
|View.coordinateSpace|CoordinateSpaces.swift:42|23 / 48 / 28|CGF+1eb2620|~TibroCore、~ChatGPTCloudBrowser、~ChatGPTMessages 等16 +?|常规|—|tap 16.1|
|Environment.optional|SwiftUIObs.swift:77|22 / 0 / 0|CGF+226738c|~ChatGPTLogin、^ChatGPTCalpicoRooms、^ChatGPTValdi 等11|常规|—|environment 16.1 16.4|
|View.toolbarBackgroundVisibility|SwiftUIView.swift:229|19 / 33 / 16|CGF+1e2bc64|~ChatGPTImageGen、~ChatGPTNovaRoot、~TibroCore 等12 +?|常规|—|chrome 16.1|
|View.environment|SwiftUIObs.swift:85|19 / 23 / 8|CGF+22a2e34|~ChatGPTBrowserAuth、^ChatGPTValdi、^ChatGPTLogin 等10 +?|常规|—|sdkEnvironment 待验|
|UITraitPreferredContentSizeCategory|UIKitTraits.swift:65|18 / 22 / 0|CGF+21d0a74|~ChatGPTCalpicoRooms、^ChatGPTLockedChats、~TibroCore 等13 +?|常规|—|platform 待验|
|UITraitUserInterfaceStyle|UIKitTraits.swift:57|17 / 26 / 0|CGF+2db9e1c|~ChatGPTCalpicoRooms、^ChatGPTSites、^CodexRemoteThread 等15 +?|常规|—|platform 待验|
|View.popover.isPresented|SwiftUIView.swift:235|15 / 0 / 0|CGF+26a32c4|~CodexRemoteThread、^ChatGPTProjects、~ChatGPTSpaces 等10 +?|常规|—|popover 16.1|
|EnvironmentValues.bridged|SwiftUIScene.swift:389|13 / 7 / 0|CGF+57d3030|~ChatGPTCalpicoRooms、^ChatGPTCalpicoRooms、^ChatGPTEcosystemInterface 等5 +?|常规|—|values 待验|
|View.sensoryFeedback.trigger|Misc17.swift:73|12 / 20 / 14|CGF+1bea290|~ChatGPTMessageInputUI、~ChatGPTConversationHome、~TibroCore 等8|常规|—|feedback 16.1|
|View.containerBackground|Misc17.swift:363|12 / 12 / 13|CGF+1e871dc|^CodexRemoteThread、~TibroCore、^ChatGPTWallet 等8 +?|常规|—|chrome 16.1|
|Color.resource|SwiftUIScene.swift:345|11 / 0 / 0|CGF+2c824ec|~ChatGPTLoginNoAuthUI、^ChatGPTBeacons、~ChatGPTWritingBlocks 等17 +?|常规|—|resourceColor 16.1|
|View.accessibilityHidden|SwiftUIView.swift:9|11 / 0 / 0|CGF+2e0d424|~ChatGPTSites、~ChatGPTMessageRow、^ChatGPTMessageRow 等6|常规|—|a11yFlags 16.1|
|View.containerRelativeFrame.closure|SwiftUIView.swift:195|9 / 4 / 10|CGF+394a1d4|~ChatGPTCalpico、^ChatGPTCalpico、~CodexRemoteThread 等6 +?|常规|—|relativeClosure 待验|
|View.onKeyPress.key|Misc17.swift:110|7 / 8 / 7|CGF+3922548|~CodexRemoteThread、~ChatGPTNotifications|常规|—|key 16.1|
|View.onScrollPhaseChange.context|Scroll.swift:1482|7 / 9 / 6|CGF+1ece89c|~CodexRemoteThread、~ChatGPTImageGen、^ChatGPTImageGen 等5 +?|常规|—|paging 待验|
|View.presentationSizing|Misc17.swift:220|7 / 8 / 3|CGF+1d8ac60|^ChatGPTHealth、^ChatGPTMediaPhotoPicker、~ChatGPTModelSelection 等6 +?|常规|—|sizing 16.1|
|UIViewRepresentable._layoutOptions|G_Layout.swift:13|7 / 0 / 0|CGF+97be864|Sentry、ValdiUIIOS、ValdiLayerFilters 等5 +?|常规|—|platform 待验|
|View.accessibilityLabel.text|SwiftUIView.swift:15|7 / 0 / 0|CGF+2fab9d0|~ChatGPTSpace、^ChatGPTSpace、~TibroCore 等6 +?|常规|—|a11yLabel 16.1|
|MapStyle|G_MapCamera.swift:19|6 / 0 / 0|CGF+6d6ede8|~ChatGPTPlacesUI|常规|—|map 待验|
|UITraitHorizontalSizeClass|UIKitTraits.swift:63|6 / 7 / 0|CGF+2402568|^ChatGPTNovaRoot、^ChatGPTMessageRow、^OAIMarkdownUI 等5 +?|常规|—|platform 待验|
|View.accessibilityValue.string|SwiftUIView.swift:26|6 / 0 / 0|CGF+3956e08|~CodexRemoteThread、^CodexRemoteThread、~ChatGPTBrowserAuth 等7|常规|—|a11yValue 16.1|
|View.contentMargins.insets|Scroll.swift:1500|5 / 12 / 6|CGF+23df5dc|~SwiftUIStyleguide、^ChatGPTNovaRoot、~ChatGPTCodex 等5|常规|—|insets 待验|
|View.keyframeAnimator.trigger|Keyframes17.swift:311|5 / 7 / 6|CGF+4fa9f7c|~ChatGPTMedia、~ChatGPTCalpicoRooms、~ChatGPTMessageRow 等5|常规|—|keyModifier 16.1 16.4|
|View.menuActionDismissBehavior|OS16Presentation.swift:102|5 / 5 / 5|CGF+23e2160|~ChatGPTNovaRoot、^ChatGPTVoiceFeedback、^ChatGPTWritingBlocks +?|常规|—|menu 待验|
|View.sensoryFeedback.condition|Misc17.swift:76|5 / 6 / 5|CGF+23a34b4|~ChatGPTMedia、~ChatGPTMessageReactions、~ChatGPTFlashcards|常规|—|feedbackIf 16.1|
|TextField.selection|Misc17.swift:142|5 / 0 / 0|CGF+2f201c4|~ChatGPTBrowserUI、~ChatGPTSpaces、~CodexRemoteHost 等5|常规|—|field 16.1|
|UITraitAccessibilityContrast|UIKitTraits.swift:67|5 / 5 / 0|CGF+39bd448|^CodexRemoteThread、^TibroVoiceBackground、~ChatGPTCalpicoRooms 等4 +?|常规|—|platform 待验|
|UITraitVerticalSizeClass|UIKitTraits.swift:64|5 / 6 / 0|CGF+6633664|^ChatGPTMessageRow、^OAIMarkdownUI、~ChatGPTCalpicoRooms 等4 +?|常规|—|platform 待验|
|View.transaction|Animation17.swift:422|4 / 11 / 8|CGF+1ec5260|~ChatGPTImageGen、~CodexRemoteThread、~ChatGPTElicitationUI 等5|常规|—|transaction 16.1 16.4|
|Text.LayoutKey|UI342.swift:67|4 / 2 / 1|CGF+49f0a04|^TibroCore|常规|—|renderer 16.1 16.4|
|EnvironmentValues.appearsActive|SwiftUIObs.swift:96|4 / 0 / 0|CGF+24032c0|~ChatGPTNovaRoot、~ChatGPTConversationSidebar|常规|—|values 待验|
|UITraitDisplayScale|UIKitTraits.swift:62|4 / 4 / 0|CGF+5767b90|^ChatGPTCalpicoRooms、^ChatGPTWalletUI、~ChatGPTWalletUI 等5|常规|—|platform 待验|
|UITraitLayoutDirection|UIKitTraits.swift:61|4 / 4 / 0|CGF+5767ba4|^ChatGPTCalpicoRooms、~ChatGPTCalpicoRooms、^ChatGPTMessageInputUI +?|常规|—|platform 待验|
|View.accessibilityLabel.string|SwiftUIView.swift:19|4 / 0 / 0|CGF+480deb8|~TibroCore、^SwiftUIStyleguide +?|常规|—|a11yLabel 16.1|
|View.colorEffect|Tabs18.swift:220|3 / 4 / 3|CGF+6f7b64c|~DotBall、~SwiftUIStyleguide +?|常规|—|shader 16.1|
|View.keyframeAnimator.loop|Keyframes17.swift:317|3 / 5 / 3|CGF+23d690c|~ChatGPTNovaRoot、~ChatGPTCalpicoRooms、~SwiftUIStyleguide|常规|—|keyLoop 16.1 16.4|
|View.scrollIndicatorsFlash|SwiftUIView.swift:216|3 / 3 / 3|CGF+5008648|^ChatGPTMedia、~ChatGPTMessages、~ChatGPTMessageRowUI|常规|—|insets 待验|
|PlainTextEditorStyle|Misc17.swift:162|3 / 4 / 1|CGF+267aa40|^ChatGPTProjects|常规|—|editor 16.1|
|View.matchedTransitionSource.config|Tabs18.swift:347|3 / 3 / 1|CGF+3a5c080|^CodexRemoteThread、^ChatGPTWritingBlocks、~SwiftUIToolbelt|常规|—|zoom 16.1|
|Color.resolved|Animation17.swift:511|3 / 0 / 0|CGF+276a734|^CodexRemoteThread、~ChatGPTReadAloud|常规|—|resolved 16.1|
|KeyframeAnimator.loop|Keyframes17.swift:301|3 / 0 / 0|CGF+39fd274|~CodexRemoteThread、~PhoneUI、~SwiftUIStyleguide|常规|—|keyRepeat 16.1 16.4|
|KeyframeAnimator.trigger|Keyframes17.swift:295|3 / 0 / 0|CGF+58153bc|~ChatGPTCalpicoRooms、~ChatGPTMessageRow、~ChatGPTFlashcards|常规|—|keyTrigger 16.1 16.4|
|ModifiedContent.accessibilityValue.string|SwiftUIView.swift:287|3 / 0 / 0|CGF+54f22d8|~ChatGPTWallet、~ChatGPTCalpicoRooms、^SwiftUIStyleguide|常规|—|a11yAttached 16.1|
|UIViewRepresentable.animate|Animation17.swift:220|3 / 0 / 0|CGF+1ef6bfc|~ChatGPTImageGen、~ChatGPTCalpicoRooms +?|常规|—|platform 待验|
|View.onContinuousHover|CoordinateSpaces.swift:49|2 / 5 / 6|CGF+6481574|^ChatGPTMessageWidgets +?|常规|—|continuous 16.1|
|View.focusEffectDisabled|SwiftUIView.swift:211|2 / 5 / 3|CGF+7056574|~EmojiKit +?|常规|—|phases 16.1|
|View.typesettingLanguage.locale|Misc17.swift:377|2 / 2 / 3|CGF+4cc5168|~ChatGPTBrowserAuth|常规|—|locale 16.1|
|PhaseAnimator|Keyframes17.swift:358|2 / 2 / 2|CGF+7d21ba8|~ChatGPTMessageInputUI|常规|—|phase 16.1 16.4|
|View.containerRelativeFrame.count|SwiftUIView.swift:201|2 / 4 / 2|CGF+23d5f30|?|常规|—|relativeCount 待验|
|View.onGeometryChange|SwiftUIView.swift:100|2 / 10 / 2|CGF+6442db4|~ChatGPTMessageWidgets、^ChatGPTMessageInputUI|常规|—|geometry 待验|
|View.presentationCompactAdaptation.axes|OS16Presentation.swift:98|2 / 6 / 2|CGF+1e25c24|^ChatGPTImageGen、~ChatGPTCollegePlan|常规|—|sheetAxes 16.1|
|View.sensoryFeedback.closure|Misc17.swift:80|2 / 3 / 2|CGF+4eb8c88|~ChatGPTCloudBrowser、~ChatGPTMessageInputUI|常规|—|feedbackChoice 16.1|
|EnvironmentValues.accessibilityPlayAnimatedImages|SwiftUIObs.swift:102|2 / 0 / 0|CGF+1e371d8|^ChatGPTImageGen +?|常规|—|values 待验|
|EnvironmentValues.navigationIndicatorVisibility|Misc17.swift:428|2 / 0 / 0|CGF+7c762f8|?|常规|—|values 待验|
|ModifiedContent.accessibilityValue.text|SwiftUIView.swift:283|2 / 0 / 0|CGF+2faba34|~ChatGPTSpace、^ChatGPTSpace|常规|—|a11yAttached 16.1|
|UITraitDisplayGamut|UIKitTraits.swift:66|2 / 2 / 0|CGF+4c72a8c|^TibroVoiceBackground、^ChatGPTCalpicoRooms|常规|—|platform 待验|
|UIViewControllerRepresentable._layoutOptions|G_Layout.swift:18|2 / 0 / 0|CGF+7c76828|~ChatGPTAccountRoot、~ChatGPTBugReport、Sentry|常规|—|controller 待验|
|View.popover.item|SwiftUIView.swift:239|2 / 0 / 0|CGF+7c76d3c|~ChatGPTMessageInput、^SwiftUIToolbelt|常规|—|popoverItem 16.1|
|TransactionKey|Animation17.swift:170|1 / 0 / 6|CGF+5821028|ChatGPTCalpicoRooms、SwiftUIStyleguide|常规|—|txn 待验|
|View.typesettingLanguage.explicit|Misc17.swift:378|1 / 1 / 2|CGF+8c260e8|^Files|常规|—|typeset 16.1|
|Shape.size.size|Tabs18.swift:397|1 / 0 / 1|CGF+9323d44|^SwiftUIStyleguide|常规|—|sized 16.1 16.4|
|Shape.size.width|UI342.swift:37|1 / 2 / 1|CGF+7c76e5c|?|常规|—|sized 16.1 16.4|
|Transition.apply|Animation17.swift:270|1 / 1 / 1|CGF+7d21568|~ChatGPTMessageInputUI|常规|—|transition 待验|
|View.accessibilityLabel.builder|Animation17.swift:426|1 / 1 / 1|CGF+58115e0|~ChatGPTCalpicoRooms|常规|—|a11yLabel 16.1|
|View.fileExporter|Misc17.swift:462|1 / 1 / 1|CGF+6578ef8|~ChatGPTFileOpener|常规|—|export 16.1|
|View.fontDesign|OS16Font.swift:7|1 / 1 / 1|CGF+22816f0|~ChatGPTLogin|常规|—|font 16.1|
|View.labelsVisibility|SwiftUIView.swift:212|1 / 1 / 1|CGF+2bc3dc0|~ChatGPTModelSelection|常规|—|selectionTrait 16.1 16.4|
|View.mapStyle|G_MapCamera.swift:36|1 / 3 / 1|CGF+6d6f200|~ChatGPTPlacesUI|常规|—|map 待验|
|View.onKeyPress.keys|Misc17.swift:113|1 / 1 / 1|CGF+7c76a80|~ChatGPTConversation|常规|—|keys 16.1|
|View.onKeyPress.phases|Misc17.swift:117|1 / 2 / 1|CGF+7056658|~EmojiKit|常规|—|phases 16.1|
|View.onMapCameraChange|G_MapCamera.swift:37|1 / 1 / 1|CGF+6d6fdd8|^ChatGPTPlacesUI|常规|—|map 待验|
|View.onTapGesture|CoordinateSpaces.swift:45|1 / 1 / 1|CGF+7c76b00|?|常规|—|tap 16.1|
|View.phaseAnimator|Keyframes17.swift:372|1 / 2 / 1|CGF+665da8c|~ChatGPTMessageRow|常规|—|phaseModifier 16.1 16.4|
|View.textEditorStyle|Misc17.swift:183|1 / 2 / 1|CGF+267ac24|^ChatGPTProjects|常规|—|editor 16.1|
|EnvironmentValues.allowedDynamicRange|Misc17.swift:422|1 / 1 / 0|CGF+4a6c178|?|常规|—|values 待验|
|EnvironmentValues.backgroundProminence|Misc17.swift:419|1 / 1 / 0|CGF+7c762dc|?|常规|—|values 待验|
|EnvironmentValues.listSectionSpacing|Misc17.swift:425|1 / 1 / 0|CGF+7c762c4|?|常规|—|values 待验|
|ModifiedContent.accessibilityHint.string|UI342.swift:8|1 / 0 / 0|CGF+578d3e4|~ChatGPTCalpicoRooms|常规|—|a11yAttached 16.1|
|ModifiedContent.accessibilityLabel.string|SwiftUIView.swift:280|1 / 0 / 0|CGF+48b57ac|~TibroCore|常规|—|a11yAttached 16.1|
|Text.typesettingLanguage|Misc17.swift:381|1 / 0 / 0|CGF+4caba10|~ChatGPTBrowserAuth|常规|—|locale 16.1|
|UITraitUserInterfaceIdiom|UIKitTraits.swift:56|1 / 2 / 0|CGF+7c7596c|?|常规|—|platform 待验|
|UITraitUserInterfaceLevel|UIKitTraits.swift:71|1 / 1 / 0|CGF+5767b54|^ChatGPTCalpicoRooms|常规|—|platform 待验|
|UIViewControllerRepresentable.animate|Animation17.swift:227|1 / 0 / 0|CGF+4d84a00|~ChatGPTCalpico|常规|—|controller 待验|
|View.accessibilityHint.string|SwiftUIView.swift:30|1 / 0 / 0|CGF+7cc8870|^ChatGPTMessageInputUI|常规|—|a11yValue 16.1|
|View.accessibilityIdentifier|SwiftUIView.swift:12|1 / 0 / 0|XPLAT+95ed8|?|常规|—|a11yFlags 16.1|
|WindowGroup.lazyContent|SwiftUIScene.swift:313|1 / 0 / 0|MAIN+141c4|?|常规|—|window 待验|
|UITraitBridgedEnvironmentKey|SwiftUIScene.swift:380|0 / 0 / 39|CGF witness+9da1f04|ChatGPTCalpicoRooms、ChatGPTConversationInterface、SwiftUIStyleguide 等7|常规|—|values 待验|
|KeyframeAnimator|Keyframes17.swift:293|0 / 7 / 6|CGF body+ab63f8c|~ChatGPTMessageRow、ChatGPTFlashcards、CodexRemoteThread 等11 +?|常规|—|keyTrigger 16.1 16.4|
|IsSelectionEnabledTraitKey|G_Layout.swift:22|0 / 0 / 2|CGF body+ade13ba|ChatGPTModelSelection、CodexRemoteThread|常规|—|selectionTrait 16.1 16.4|
|EnvironmentValues.overlayArrangementZIndex|Misc17.swift:431|0 / 0 / 0|CGF|?|常规|—|values 待验|
|EnvironmentValues.splitArrangementAxis|Misc17.swift:434|0 / 0 / 0|CGF|?|常规|—|values 待验|

## 已有执行证据

|目标|实现|调用 / 取址 / 类型|镜像和样例偏移|模块|风险|既有测试|新用例及通过版本|
|---|---|---:|---|---|---|---|---|
|LazyState|SwiftUIObs.swift:227|3791 / 609 / 2491|CGF+1bea350|^CodexRemoteThread、^SwiftUIStyleguide、^ChatGPTMessageInputUI 等225 +?|图入口、布局|space16|—|
|EmptyVisualEffect|Scroll.swift:1539|56 / 30 / 22|CGF+1c2ef50|^CodexRemoteThread、~TibroCore、^ChatGPTCalpicoRooms 等20 +?|图入口|spacegraph|inputs 待验|
|ViewAlignedScrollTargetBehavior|Scroll.swift:203|42 / 19 / 10|CGF+1f2fcb0|^ChatGPTPlaces、~ChatGPTImageGen、^TibroCore 等8 +?|图入口|library16|inputs 待验|
|View.scrollTargetBehavior|Scroll.swift:1497|13 / 31 / 17|CGF+1eb8e58|^ChatGPTImageGen、~ChatGPTImageGen、~ChatGPTPluginsDirectory 等10 +?|图入口|library16|paging 待验|
|TabBarOnlyTabViewStyle|Tabs18.swift:164|3 / 2 / 1|CGF+343acb8|~ChatGPTSpacesUI、^ChatGPTSpacesUI|图入口、布局|space16|—|
|TabContent|Tabs18.swift:10|3 / 4 / 0|CGF+1d29480|^ChatGPTHealth +?|trap|space16|—|
|Tab.value|Tabs18.swift:122|2 / 0 / 0|CGF+343c2a4|^ChatGPTSpacesUI +?|trap、布局|space16|—|
|Layout._makeLayoutView|G_Layout.swift:31|1 / 0 / 0|CGF+7c76ea4|~ChatGPTBazaar|图入口|spacegraph|inputs 待验|
|ForEach.TabContent|Tabs18.swift:63|0 / 2 / 0|CGF ldr+343aeec|~ChatGPTSpacesUI、^ChatGPTSpacesUI|trap、布局|space16|—|
|Text.foregroundStyle|Animation17.swift:531|227 / 0 / 0|CGF+1d19dfc|~ChatGPTCalpicoRooms、~ChatGPTConnectors、^ChatGPTSettings 等86 +?|布局|space16|hierarchy 16.1 16.4|
|Subview|Containers17.swift:86|89 / 50 / 31|CGF+27e7e5c|^SwiftUIStyleguide、^ChatGPTMessageRow、~SwiftUIStyleguide 等7 +?|下标|library16|—|
|Section|Section17.swift:11|57 / 129 / 194|CGF+28f8f2c|^SwiftUIStyleguide、^ChatGPTMessageRow、^ChatGPTModelSelection 等20 +?|布局|space16|—|
|SubviewsCollection|Containers17.swift:115|44 / 86 / 62|CGF+26cd428|^SwiftUIStyleguide、^ChatGPTMessageRow、^ChatGPTSettings 等19 +?|下标|library16|—|
|LimitedAvailabilityToolbarContent|Misc17.swift:475|21 / 8 / 0|CGF+1eea420|^ChatGPTNovaRoot、^SwiftUIStyleguide、~ChatGPTImageGen 等15 +?|布局|library16|tabsToolbar 16.1|
|_ValueTransactionModifier|Misc17.swift:542|8 / 54 / 45|CGF+7c7675c|^SwiftUIStyleguide、~ChatGPTCalpico、~ChatGPTCalpicoRooms 等6 +?|布局|modifiers|txn 待验|
|SubviewsCollectionSlice|Containers17.swift:130|8 / 12 / 3|CGF+63f6cec|^ChatGPTMessageWidgets、^SwiftUIStyleguide +?|下标|library16|—|
|StrokeShapeView|ShapeViews.swift:8|7 / 35 / 263|CGF+396f960|^CodexRemoteThread、^SwiftUIStyleguide、~CodexRemoteThread 等4|布局|space16|—|
|View.listSectionSpacing|Misc17.swift:446|6 / 0 / 0|CGF+27fc238|^ChatGPTPresentation、~ChatGPTSettings、~ChatGPTModelSelection 等4|布局|listspacing|spacing 待验|
|Tab|Tabs18.swift:105|4 / 8 / 4|CGF+343ae3c|^ChatGPTSpacesUI、~ChatGPTSpacesUI +?|布局|space16|—|
|_ContainerValueWritingModifier|Containers17.swift:40|2 / 34 / 51|CGF+929ae3c|~SwiftUIStyleguide|布局|modifiers|—|
|_TupleTabContent|Tabs18.swift:51|2 / 4 / 2|CGF+7c761fc|~ChatGPTCreatorProfiles +?|布局|tabs|—|
|Color.style|Symbols17.swift:53|1 / 0 / 0|CGF+5622a18|~ChatGPTCalpicoRooms|布局|style16|—|
|StrokeBorderShapeView|ShapeViews.swift:22|0 / 31 / 262|CGF body+a9671fe|ChatGPTCalpicoRooms、ChatGPTAutomation、ChatGPTCloudBrowser 等103 +?|布局|space16|—|
|_LayoutDirectionBehaviorEffect|Animation17.swift:451|0 / 16 / 18|CGF body+ab5a6b2|SwiftUIStyleguide、~SwiftUIStyleguide、^SwiftUIStyleguide 等16|布局|space16|—|
|ButtonBorderShape.Shape|conf/Conformances.swift:22|0 / 2 / 0|CGF ldr+9334428|^SwiftUIStyleguide|布局|border|borderShape 待验|
|Bindable|SwiftUIObs.swift:13|2618 / 142 / 392|CGF+1c7b308|^CodexRemoteThread、~ChatGPTImageGen、~TibroCore 等126 +?|常规|library16|environment 16.1 16.4|
|View.onChange.pair|SwiftUIView.swift:75|658 / 687 / 1311|CGF+1c7d2bc|~CodexRemoteThread、~TibroCore、~ChatGPTWallet 等129 +?|常规|space16|—|
|View.onChange.zero|SwiftUIView.swift:79|132 / 161 / 189|CGF+1c7dd7c|~CodexRemoteThread、~ChatGPTImageGen、~TibroCore 等59 +?|常规|onchange17|—|
|View.scrollBounceBehavior|OS16Presentation.swift:105|109 / 171 / 150|CGF+1be9ec0|~ChatGPTSharing、~CodexRemoteThread、~ChatGPTCalpico 等67 +?|常规|space16|—|
|View.contentMargins.length|Scroll.swift:1503|63 / 118 / 88|CGF+1ca26e0|~ChatGPTSettings、~SwiftUIStyleguide、^ChatGPTProjects 等41 +?|常规|space16|—|
|View.presentationBackground|OS16Presentation.swift:80|59 / 150 / 110|CGF+1d1cfc0|~ChatGPTVoiceConversationUI、~SwiftUIStyleguide、~ChatGPTHealth 等49 +?|常规|library16|—|
|View.scrollClipDisabled|SwiftUIView.swift:215|51 / 85 / 64|CGF+1d9dd94|~ChatGPTImageGen、~ChatGPTMessageWidgets、~ChatGPTProjects 等35|常规|library16|—|
|ContentUnavailableView|Misc17.swift:225|47 / 40 / 54|CGF+1d9573c|~ChatGPTSites、^CodexRemoteThread、~CodexRemoteThread 等27 +?|常规|space16|empty 16.1|
|UIGestureRecognizerRepresentable|GestureRepresentable.swift:8|46 / 1 / 91|CGF+1bebe64|~ChatGPTCloudBrowser、~SwiftUIToolbelt、~ChatGPTVoice 等14|常规|gesturelocation|hold 16.1|
|View.onScrollGeometryChange|Scroll.swift:1478|38 / 68 / 41|CGF+1bea170|~SwiftUIStyleguide、^CodexRemoteThread、~CodexRemoteThread 等25 +?|常规|library16|—|
|View.toolbarVisibility|SwiftUIView.swift:224|32 / 52 / 38|CGF+1e2bc20|~TibroCore、^ChatGPTNovaRoot、~ChatGPTSettings 等24 +?|常规|space16|—|
|View.scrollTargetLayout|SwiftUIView.swift:217|28 / 41 / 31|CGF+1eb956c|^ChatGPTImageGen、^ChatGPTPluginsDirectory、~ChatGPTPluginsDirectory 等17 +?|常规|library16|—|
|View.toolbarTitleDisplayMode|Misc17.swift:351|27 / 60 / 51|CGF+1e87294|~ChatGPTSettings、^ChatGPTSettings、^ChatGPTFileOpener 等20 +?|常规|library16|chrome 16.1|
|View.navigationDestination|SwiftUIView.swift:252|25 / 29 / 28|CGF+1ee2d00|~ChatGPTSettings、~ChatGPTSpace、~TibroCore 等18|常规|library16|—|
|View.onScrollPhaseChange.pair|Scroll.swift:1485|18 / 32 / 22|CGF+1bea210|^ChatGPTImageGen、^CodexRemoteThread、^TibroCore 等15|常规|library16|—|
|View.gesture|GestureRepresentable.swift:128|17 / 31 / 15|CGF+1beb568|~ChatGPTVoice、^ChatGPTCloudBrowser、~ChatGPTConversationHome 等14|常规|gesturelocation|hold 16.1|
|View.onScrollVisibilityChange|SwiftUIView.swift:220|16 / 18 / 16|CGF+1ec3794|~ChatGPTImageGen、^EmojiKit、^ChatGPTImageGen 等14|常规|space16|—|
|View.scrollPosition.id|Scroll.swift:1494|15 / 32 / 17|CGF+1eb8f68|^ChatGPTImageGen、~ChatGPTPluginsDirectory、~ChatGPTSkillsDirectory 等12|常规|library16|—|
|GroupElementsOfContent|Containers17.swift:156|15 / 12 / 11|CGF+287b4a8|^SwiftUIStyleguide、~SwiftUIStyleguide、^SwiftUIToolbelt 等7 +?|常规|library16|—|
|ButtonBorderShape.circle|OS16Presentation.swift:66|15 / 0 / 0|CGF+286a2c0|~ChatGPTSettings、~ChatGPTFileLibrary、^ChatGPTFileLibrary 等9 +?|常规|library16|tabsToolbar 16.1|
|View.presentationCompactAdaptation.one|OS16Presentation.swift:95|14 / 25 / 17|CGF+2145d28|^ChatGPTSpaces、^ChatGPTLanguageLearningBlocks、^ChatGPTProjects 等12 +?|常规|library16|—|
|View.scrollPosition.position|Scroll.swift:1491|14 / 27 / 14|CGF+1ecdcac|~CodexRemoteThread、^ChatGPTSpace、~ChatGPTImageGen 等10 +?|常规|space16|—|
|Group.subviews|Containers17.swift:165|13 / 0 / 0|CGF+287bd68|^SwiftUIStyleguide、~SwiftUIStyleguide、~SwiftUIToolbelt 等5 +?|常规|library16|—|
|View.presentationCornerRadius|OS16Presentation.swift:83|12 / 131 / 93|CGF+251ab48|~ChatGPTVoiceConversationUI、~ChatGPTPluginsDirectory、~ChatGPTModelSelectionUI 等12|常规|library16|—|
|View.defaultScrollAnchor.anchor|Scroll.swift:1513|10 / 20 / 12|CGF+21730c0|~ChatGPTLogin、~ChatGPTLearningBlocks、^ChatGPTLogin 等8|常规|scroll|anchor 待验|
|View.presentationBackgroundInteraction|OS16Presentation.swift:91|10 / 19 / 9|CGF+2cba118|~ChatGPTSharing、~ChatGPTSpaces、~ChatGPTFileLibrary 等6 +?|常规|library16|—|
|View.containerRelativeFrame.axes|SwiftUIView.swift:191|8 / 20 / 12|CGF+1bfbe8c|^ChatGPTFileLibrary、^ChatGPTConversationHome、~ChatGPTMemory 等6 +?|常规|library16|—|
|ContentUnavailableView.search|Misc17.swift:272|7 / 0 / 0|CGF+1d2b008|~ChatGPTHealth、~ChatGPTSettings、~ChatGPTMemory 等6 +?|常规|library16|searchEmpty 16.1|
|View.toolbar|Misc17.swift:350|6 / 27 / 11|CGF+1eaf8b4|~ChatGPTImageGen、~ChatGPTSpace、~ChatGPTNovaRoot +?|常规|space16|chrome 16.1|
|View.presentationContentInteraction|OS16Presentation.swift:87|4 / 6 / 4|CGF+2d27068|~ChatGPTSharing、~ChatGPTFileLibrary、~ChatGPTEcosystem 等4|常规|library16|—|
|View.onScrollTargetVisibilityChange|Scroll.swift:1488|4 / 9 / 3|CGF+1ece5f0|~ChatGPTImageGen、~TibroCore、^ChatGPTWalletUI +?|常规|targets|paging 待验|
|TabContentBuilder|Tabs18.swift:32|3 / 5 / 3|CGF+343af18|~ChatGPTSpacesUI、^ChatGPTSpacesUI、~ChatGPTCreatorProfiles|常规|space16|—|
|Tab.label|Tabs18.swift:129|3 / 0 / 0|CGF+1d29398|^ChatGPTHealth +?|常规|tabs|—|
|TabView.selection|Tabs18.swift:147|3 / 0 / 0|CGF+1d29228|~ChatGPTHealth、~ChatGPTSpacesUI +?|常规|space16|—|
|View.navigationTransition|Tabs18.swift:345|2 / 3 / 1|CGF+3a55428|^CodexRemoteThread、~SwiftUIToolbelt|常规|library16|zoom 16.1|
|ForEach.sections|Containers17.swift:284|2 / 0 / 0|CGF+7c76f64|~ChatGPTCustomInstructions、^SwiftUIStyleguide|常规|containerrows|—|
|View.accessibilityValue.text|SwiftUIView.swift:22|2 / 0 / 0|CGF+2fb5a2c|~ChatGPTSpace、^ChatGPTSpace|常规|space16|a11yValue 16.1|
|View.searchable|SwiftUIView.swift:244|1 / 4 / 3|CGF+9597e70|~ChatGPTSettings|常规|space16|—|
|GroupSectionsOfContent|UI342.swift:20|1 / 0 / 1|CGF+7c76624|~ChatGPTBugReport|常规|ui342|groupSections 待验|
|ForEach.subviews|Containers17.swift:280|1 / 0 / 0|CGF+95d662c|?|常规|containerrows|—|
|Group.sections|UI342.swift:29|1 / 0 / 0|CGF+7c76e0c|?|常规|ui342|groupSections 待验|
|View.matchedTransitionSource.id|Tabs18.swift:346|1 / 1 / 0|CGF+958af88|~SwiftUIToolbelt|常规|library16|zoom 16.1|
|ContainerValueKey|Containers17.swift:6|0 / 0 / 20|CGF witness+9cdbfbc|SwiftUIStyleguide、ChatGPTMessageRow、ChatGPTBugReport|常规|modifiers|—|
|ListSectionSpacingTraitKey|Misc17.swift:407|0 / 0 / 20|CGF body+a9d87f0|ChatGPTSettings、ChatGPTConnectors、ChatGPTCalpicoRooms 等12|常规|listspacing|spacing 待验|
|SearchUnavailableContent.Actions|Misc17.swift:262|0 / 0 / 6|CGF body+ac188ae|ChatGPTHealth、ChatGPTSettings、ChatGPTMemory 等6|常规|library16|searchEmpty 16.1|
|SearchUnavailableContent.Description|Misc17.swift:256|0 / 0 / 6|CGF body+ac188ae|ChatGPTHealth、ChatGPTSettings、ChatGPTMemory 等6|常规|library16|searchEmpty 16.1|
|SearchUnavailableContent.Label|Misc17.swift:253|0 / 0 / 6|CGF body+ac188ae|ChatGPTHealth、ChatGPTSettings、ChatGPTMemory 等6|常规|library16|searchEmpty 16.1|
|DefaultTabLabel|Tabs18.swift:92|0 / 2 / 1|CGF body+ac0eb6c|^ChatGPTHealth、ChatGPTHealth|常规|tabs|—|

## 已执行的既有宿主测试

* border — 52157268263
* containerrows — 52155935973
* gesturelocation — 52157268263
* library16 — 52155853981
* listspacing — 52157268263
* modifiers — 52155935973
* onchange17 — 52155935973
* scroll — 52155935973
* space16 — 52115880349
* spacegraph — 52157268263
* style16 — 52155853981
* tabs — 52155935973
* targets — 52155935973
* ui342 — 52157268263

## 新用例的运行记录

|用例|独立宿主|16.1|16.2|16.4|
|---|---|---|---|---|
|window|待验|—|—|—|
|sdkEnvironment|待验|—|—|—|
|inputs|待验|—|—|—|
|visual|待验|—|—|—|
|scrollEffect|待验|—|—|—|
|paging|待验|—|—|—|
|insets|待验|—|—|—|
|anchor|待验|—|—|—|
|geometry|待验|—|—|—|
|relativeClosure|待验|—|—|—|
|relativeCount|待验|—|—|—|
|transition|待验|—|—|—|
|map|待验|—|—|—|
|platform|待验|—|—|—|
|controller|待验|—|—|—|
|values|待验|—|—|—|
|txn|待验|—|—|—|
|placeholder|待验|—|—|—|
|borderShape|待验|—|—|—|
|menu|待验|—|—|—|
|spacing|待验|—|—|—|
|groupSections|待验|—|—|—|
|environment|coverenv|52157250055|—|52156608258|
|hierarchy|coverink|52157250055|—|52156608258|
|link|coverink|52157250055|—|52156608258|
|renderer|coverink|52157250055|—|52156608258|
|safeArea|coverink|52157250055|—|52156608258|
|transaction|coverink|52157250055|—|52156608258|
|animation|coverink|52157250055|—|52156608258|
|subtraction|coverink|52157250055|—|52156608258|
|sized|coverink|52157250055|—|52156608258|
|selectionTrait|coverink|52157250055|—|52156608258|
|phase|covermotion|52157250055|—|52156608258|
|phaseModifier|covermotion|52157250055|—|52156608258|
|keyTrigger|covermotion|52157250055|—|52156608258|
|keyRepeat|covermotion|52157250055|—|52156608258|
|keyModifier|covermotion|52157250055|—|52156608258|
|keyLoop|covermotion|52157250055|—|52156608258|
|field|coverinput|52157250055|—|—|
|editor|coverinput|52157250055|—|—|
|key|coverinput|52157250055|—|—|
|keys|coverkeys|52157250055|—|—|
|phases|coverinput|52157250055|—|—|
|hover|coverinput|52157250055|—|—|
|continuous|coverinput|52157250055|—|—|
|tap|coverinput|52157250055|—|—|
|hold|coverinput|52157250055|—|—|
|feedback|coverinput|52157250055|—|—|
|feedbackIf|coverinput|52157250055|—|—|
|feedbackChoice|coverinput|52157250055|—|—|
|export|covernav|52157250055|—|—|
|popover|covernav|52157250055|—|—|
|popoverItem|covernav|52157250055|—|—|
|zoom|covernav|52157250055|—|—|
|chrome|covernav|52157250055|—|—|
|sizing|covernav|52157250055|—|—|
|sheetAxes|covernav|52157250055|—|—|
|empty|covernav|52157250055|—|—|
|searchEmpty|covernav|52157250055|—|—|
|tabsToolbar|covernav|52157250055|—|—|
|locale|covertext|52157250055|—|—|
|typeset|covertext|52157250055|—|—|
|font|covertext|52157250055|—|—|
|a11yLabel|covertext|52157250055|—|—|
|a11yValue|covertext|52157250055|—|—|
|a11yAttached|covertext|52157250055|—|—|
|a11yFlags|covertext|52157250055|—|—|
|resourceImage|covertext|52157250055|—|—|
|resourceColor|covertext|52157250055|—|—|
|mix|covertext|52157250055|—|—|
|resolved|covertext|52157250055|—|—|
|shader|covertext|52157250055|—|—|

## 统计口径与复查方法

从项目根目录运行 python gpt/cover_scan.py <ChatGPT.app> .ci/local/sites.json，再运行 python gpt/cover_report.py。
前者只读原镜像，后者读取本机 .ci/results 内由 cover01 生成的别名表和各宿主结果。全程不需要账号或应用进程。
输出表依据 genuine 和 relocated 与各自 report 的 F/A/D 交集。系统重定位没有进入本轮兼容库交集。
同一类型的元数据、访问器、构造及见证归到该类型，返回不同结构或参数不同的 View 重载单列，opaque 描述符合入对应方法。
同时保留环境值、UIKit 特征键、布局和图入口。仅作为参数的数值、动画曲线、手势值、ChartContent、非视图 MapContent 等不单列。
NULL 是构建索引没有导出的槽，包括弱描述符，不尝试执行。它们在导入明细中单列，不能算通过。

调用为 __text 中到导入桩的 B/BL 指令数，包括尾调用。取址为相邻且寄存器匹配的 ADRP+LDR/ADD。
类型列按 Body、关联类型、字段与见证引用的出现次数计，同一类型字符串可以有多个使用者。
对符号引用解相对指针和绑定，按 Swift 名义类型父链求模块。按 LC_FUNCTION_STARTS 归并函数，
从已知类型访问器与见证经至多四级直接调用推断候选。共享入口可对应多个模块，模块次数不能相加。
未覆盖动态调用、非相邻寻址及所有间接跳转。编译器合并函数和版本分支会影响可达性。
风险取实现和已知辅助入口内的图操作、强制转换、解包、布局、陷阱与下标，命中不等于发生故障。

旧测试只认已执行且挂载相应子树的证据。新测试要求同一用例的五项断言和整个测试的零失败 DONE，
五步是挂载、改变输入、移除、重挂、再次移除。仅有元数据、构造或布局尺寸检查不计。
探针检查 SwiftUI 返回树的挂载和销毁，不能证明每个像素、用户操作、异步分支或登录后页面可用。

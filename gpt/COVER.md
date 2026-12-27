# ChatGPT 342 · iOS 16 兼容层首帧覆盖

共 **187** 个目标（447 个导入符号），已有执行证据 **73** 个。新增独立宿主三版本五步均通过 **113** 个，合计 **186** 个。不计入分组的界面相关 NULL 符号另列 **199** 个。首表按初始缺口排列。同一风险级别内先看直接调用多的目标，再看类型引用数。

五步复测三版本均通过 **186** 个渲染目标，另有 **1** 个非视图构造目标。各用例对应的类型记录、见证或调用位置见 [泛型样本](cover_shapes.tsv)。验证范围与系统对照见 [用例说明](COVER_cases.md)。

调用、取址、类型为静态计数。路径相对 shim/。~ 表示由调用者推得的候选，^ 表示前后两个已标记函数同模块的区间推测，~^ 表示直接调用者所在区间一致，? 表示未归属。无直接调用时列出引用模块。只有间接证据时标“引用”。完整名称和模块计数见 [导入明细](cover_imports.tsv)，每个直接调用点见 [调用清单](cover_calls.tsv)。

## 开始时没有已核实的渲染测试

|目标|实现|调用 / 取址 / 类型|镜像和样例偏移|模块|风险|既有测试|新用例及通过版本|
|---|---|---:|---|---|---|---|---|
|View.visualEffect|Scroll.swift:1627|21 / 34 / 20|CGF+161c1ec|^ChatGPTConversationHome、~TibroCore、~ChatGPTCalpicoRooms 等15|图入口|—|visual 16.1 16.2 16.4|
|PagingScrollTargetBehavior|Scroll.swift:218|18 / 19 / 6|CGF+b78d70|^ChatGPTImageGen、~ChatGPTImageGen、^ChatGPTMessages 等5|图入口|—|inputs 16.1 16.2 16.4|
|Environment.required|SwiftUIObs.swift:72|9 / 0 / 0|CGF+4cb9900|~ChatGPTBrowserAuth、~ChatGPTPresentation、^ChatGPTPresentation|trap|—|environment 16.1 16.2 16.4|
|View.scrollTransition|Scroll.swift:1631|3 / 1 / 3|CGF+1be8a80|^ChatGPTFamily、^ChatGPTPlaces、~ChatGPTConversationHome|图入口|—|scrollEffect 16.1 16.2 16.4|
|ForEach.map|G_MapView.swift:141|2 / 0 / 0|CGF+6d70528|^ChatGPTPlacesUI|重解释|—|map 16.1 16.2 16.4（仅构造）|
|Map.position|G_MapView.swift:47|1 / 0 / 0|CGF+6d6f134|~ChatGPTPlacesUI|重解释、布局|—|map 16.1 16.2 16.4|
|MapContentView|G_MapView.swift:8|0 / 0 / 1|CGF body+b2d233c|ChatGPTPlacesUI|重解释|—|map 16.1 16.2 16.4|
|LinkShapeStyle|Tabs18.swift:353|2 / 4 / 0|CGF+7917e50|~ChatGPTBugReportLocalToolsPlugins、^ChatGPTRemindersLocalToolsPlugins|布局|—|link 16.1 16.2 16.4|
|_TextRendererViewModifier|Tabs18.swift:293|1 / 2 / 3|CGF+7fc144c|^OAIMarkdownUI|布局|—|renderer 16.1 16.2 16.4|
|Shape.buttonBorder|G_ButtonBorder.swift:6|1 / 0 / 0|CGF+9334414|^SwiftUIStyleguide|布局|—|borderShape 16.1 16.2 16.4|
|_GeometryGroupEffect|Animation17.swift:439|0 / 23 / 41|CGF body+a99094e|ChatGPTMessageInput、ChatGPTImageGen、^ChatGPTMessageInput 等38 +?|布局|—|safeArea 16.1 16.2 16.4|
|_ShapeSubtraction|Tabs18.swift:371|0 / 1 / 3|CGF body+aa2227e|ChatGPTBusinessAgentUI、TibroCore、SwiftUIStyleguide 等4|布局|—|subtraction 16.1 16.2 16.4|
|FillShapeStyle|Tabs18.swift:361|0 / 0 / 2|CGF body+b3649f6|ChatGPTMessageInputUI|布局|—|hierarchy 16.1 16.2 16.4|
|HierarchicalShapeStyleModifier|Tabs18.swift:365|0 / 0 / 2|CGF body+b3649f6|ChatGPTMessageInputUI|布局|—|hierarchy 16.1 16.2 16.4|
|PlaceholderTextShapeStyle|Tabs18.swift:357|0 / 4 / 0|CGF ldr+6f4ae0|~ChatGPTBugReport、^SwiftUIToolbelt|布局|—|placeholder 16.1 16.2 16.4|
|View.hoverEffect|SwiftUIView.swift:274|108 / 114 / 115|CGF+214258|~SwiftUIStyleguide、~ChatGPTReadAloud、~ChatGPTVoiceFeedback 等51|常规|—|hover 16.1 16.2 16.4|
|PlaceholderContentView|Animation17.swift:237|97 / 102 / 78|CGF+913c40|^CodexRemoteThread、^ChatGPTConversationHome、^ChatGPTCalpicoRooms 等26 +?|常规|—|transaction 16.1 16.2 16.4|
|View.animation|Animation17.swift:418|82 / 86 / 81|CGF+4438ac|^ChatGPTMessageInputUI、~ChatGPTImageGen、~ChatGPTMessageInputUI 等39 +?|常规|—|animation 16.1 16.2 16.4|
|Image.resource|SwiftUIScene.swift:349|60 / 0 / 0|CGF+32b098|~TibroCore、~ChatGPTSettings、^ChatGPTSharing 等38 +?|常规|—|resourceImage 16.1 16.2 16.4|
|SafeAreaPaddingModifier|Misc17.swift:319|45 / 66 / 32|CGF+caef4|~SwiftUIStyleguide、^ChatGPTProjects、~ChatGPTProjects 等26 +?|常规|—|safeArea 16.1 16.2 16.4|
|View.defaultScrollAnchor.role|Scroll.swift:1510|34 / 54 / 32|CGF+3bb730|~ChatGPTLogin、~CodexRemoteThread、~ChatGPTCalpicoRooms 等22|常规|—|anchor 16.1 16.2 16.4|
|Color.mix|Batch5.swift:87|32 / 0 / 0|CGF+2079ae8|^ChatGPTCloudBrowser、~ChatGPTImageGenLoadingGames、~TibroCore 等14|常规|—|mix 16.1 16.2 16.4|
|View.coordinateSpace|CoordinateSpaces.swift:42|23 / 48 / 28|CGF+11c3518|~TibroCore、~ChatGPTCloudBrowser、~ChatGPTMessages 等17 +?|常规|—|tap 16.1 16.2 16.4|
|Environment.optional|SwiftUIObs.swift:77|22 / 0 / 0|CGF+1811464|~ChatGPTLogin、~ChatGPTCalpicoRooms、~ChatGPTValdi 等10|常规|—|environment 16.1 16.2 16.4|
|UITraitDefinition|UIKitTraits.swift:11|20 / 0 / 98|CGF+17c8334|ChatGPTHistory、ChatGPTCalpicoRooms、ChatGPTConversationInterface 等4|常规|—|platform 16.1 16.2 16.4|
|UITraitUserInterfaceStyle|UIKitTraits.swift:57|20 / 26 / 0|CGF+21827c|~ChatGPTCalpicoRooms、^ChatGPTSites、^CodexRemoteThread 等20 +?|常规|—|platform 16.1 16.2 16.4|
|View.environment|SwiftUIObs.swift:85|19 / 23 / 8|CGF+13bdd04|~^ChatGPTCalpicoRooms、~ChatGPTBrowserAuth、~ChatGPTValdi 等11 +?|常规|—|sdkEnvironment 16.1 16.2 16.4|
|UITraitPreferredContentSizeCategory|UIKitTraits.swift:65|19 / 22 / 0|CGF+21bc18|^ValdiUIIOS、~TibroCore、~ChatGPTCalpicoRooms 等16 +?|常规|—|platform 16.1 16.2 16.4|
|View.toolbarBackgroundVisibility|SwiftUIView.swift:229|18 / 33 / 16|CGF+1e2bc64|~ChatGPTImageGen、~ChatGPTNovaRoot、~TibroCore 等13|常规|—|chrome 16.1 16.2 16.4|
|View.popover.isPresented|SwiftUIView.swift:235|18 / 0 / 0|CGF+4c704c|~CodexRemoteThread、^ChatGPTProjects、~ChatGPTSpaces 等12 +?|常规|—|popover 16.1 16.2 16.4|
|Color.resource|SwiftUIScene.swift:345|15 / 0 / 0|CGF+8bca80|~ChatGPTLoginNoAuthUI、^ChatGPTBeacons、~ChatGPTWritingBlocks 等19 +?|常规|—|resourceColor 16.1 16.2 16.4|
|View.sensoryFeedback.trigger|Misc17.swift:73|14 / 20 / 14|CGF+d0218c|~ChatGPTMessageInputUI、~ChatGPTMessageInput、~ChatGPTConversationHome 等8|常规|—|feedback 16.1 16.2 16.4|
|View.containerBackground|Misc17.swift:363|13 / 12 / 13|CGF+8f9db4|^CodexRemoteThread、~TibroCore、^ChatGPTWallet 等10|常规|—|chrome 16.1 16.2 16.4|
|EnvironmentValues.bridged|SwiftUIScene.swift:389|13 / 7 / 0|CGF+17b1c74|~ChatGPTCalpicoRooms、^ChatGPTCalpicoRooms、^ChatGPTEcosystemInterface 等9|常规|—|values 16.1 16.2 16.4|
|View.accessibilityHidden|SwiftUIView.swift:9|13 / 0 / 0|CGF+4c2760|~ChatGPTSites、~ChatGPTBazaar、~ChatGPTMessageRow 等6|常规|—|a11yFlags 16.1 16.2 16.4|
|View.containerRelativeFrame.closure|SwiftUIView.swift:195|9 / 4 / 10|CGF+2f8e34c|~ChatGPTCalpico、^ChatGPTCalpico、~^ChatGPTSpace 等7|常规|—|relativeClosure 16.1 16.2 16.4|
|View.accessibilityValue.string|SwiftUIView.swift:26|8 / 0 / 0|CGF+14c1ca8|~ChatGPTHistory、~CodexRemoteThread、^CodexRemoteThread 等7|常规|—|a11yValue 16.1 16.2 16.4|
|View.transaction|Animation17.swift:422|7 / 11 / 8|CGF+1871ba0|~ChatGPTImageGen、~CodexRemoteThread、~ChatGPTElicitationUI 等6 +?|常规|—|transaction 16.1 16.2 16.4|
|View.onKeyPress.key|Misc17.swift:110|7 / 8 / 7|CGF+3922548|~CodexRemoteThread、~ChatGPTNotifications|常规|—|key 16.1 16.2 16.4|
|View.contentMargins.insets|Scroll.swift:1500|7 / 12 / 6|CGF+9b7728|~SwiftUIStyleguide、^ChatGPTNovaRoot、~SwiftUIToolbelt 等6|常规|—|insets 16.1 16.2 16.4|
|View.presentationSizing|Misc17.swift:220|7 / 8 / 3|CGF+b8a17c|~ChatGPTHealth、~ChatGPTMediaPhotoPicker、~ChatGPTModelSelection 等7|常规|—|sizing 16.1 16.2 16.4|
|UITraitHorizontalSizeClass|UIKitTraits.swift:63|7 / 7 / 0|CGF+13beccc|^ChatGPTConversationSidebar、^ChatGPTNovaRoot、~TibroCore 等8|常规|—|platform 16.1 16.2 16.4|
|View.accessibilityLabel.text|SwiftUIView.swift:15|7 / 0 / 0|CGF+16dd5fc|~ChatGPTSpace、^ChatGPTSpace、~TibroCore 等7|常规|—|a11yLabel 16.1 16.2 16.4|
|View.keyframeAnimator.trigger|Keyframes17.swift:311|6 / 7 / 6|CGF+241674|~ChatGPTMedia、~ChatGPTCalpicoRooms、~ChatGPTMessageRow 等6|常规|—|keyModifier 16.1 16.2 16.4|
|View.onScrollPhaseChange.context|Scroll.swift:1482|6 / 9 / 6|CGF+1ece89c|~CodexRemoteThread、~ChatGPTImageGen、^ChatGPTImageGen 等5|常规|—|paging 16.1 16.2 16.4|
|EnvironmentValues.appearsActive|SwiftUIObs.swift:96|6 / 0 / 0|CGF+13b98a4|~ChatGPTConversationSidebar、~ChatGPTNovaRoot|常规|—|values 16.1 16.2 16.4|
|MapStyle|G_MapCamera.swift:19|6 / 0 / 0|CGF+6d6ede8|~ChatGPTPlacesUI|常规|—|map 16.1 16.2 16.4|
|UITraitVerticalSizeClass|UIKitTraits.swift:64|6 / 6 / 0|CGF+13bece4|^ChatGPTConversationSidebar、~TibroCore、^ChatGPTMessageRow 等7|常规|—|platform 16.1 16.2 16.4|
|TransactionKey|Animation17.swift:170|5 / 0 / 6|CGF+581dc0c|~ChatGPTCalpicoRooms、~SwiftUIStyleguide、^ChatGPTCalpicoRooms 等6|常规|—|txn 16.1 16.2 16.4|
|View.onContinuousHover|CoordinateSpaces.swift:49|5 / 5 / 6|CGF+211d94|^ChatGPTADAVisualizationChartWidget、^ChatGPTMessageWidgets、^ChatGPTADAVisualization 等4|常规|—|continuous 16.1 16.2 16.4|
|View.menuActionDismissBehavior|OS16Presentation.swift:102|5 / 5 / 5|CGF+23e2160|~ChatGPTNovaRoot、^ChatGPTVoiceFeedback、^ChatGPTWritingBlocks 等4 +?|常规|—|menu 16.1 16.2 16.4|
|View.sensoryFeedback.condition|Misc17.swift:76|5 / 6 / 5|CGF+16043c8|~ChatGPTMedia、~ChatGPTMessageReactions、~ChatGPTFlashcards|常规|—|feedbackIf 16.1 16.2 16.4|
|TextField.selection|Misc17.swift:142|5 / 0 / 0|CGF+150b024|~ChatGPTBrowserUI、~ChatGPTSpaces、~CodexRemoteHost 等5|常规|—|field 16.1 16.2 16.4|
|UITraitAccessibilityContrast|UIKitTraits.swift:67|5 / 5 / 0|CGF+39bd448|^CodexRemoteThread、^TibroVoiceBackground、~ChatGPTCalpicoRooms 等4 +?|常规|—|platform 16.1 16.2 16.4|
|Text.LayoutKey|UI342.swift:67|4 / 2 / 1|CGF+49f0a04|^TibroCore|常规|—|renderer 16.1 16.2 16.4|
|UITraitDisplayScale|UIKitTraits.swift:62|4 / 4 / 0|CGF+5767b90|^ChatGPTCalpicoRooms、^ChatGPTWalletUI、~ChatGPTWalletUI 等6|常规|—|platform 16.1 16.2 16.4|
|UITraitLayoutDirection|UIKitTraits.swift:61|4 / 4 / 0|CGF+4af02c8|~TibroCore、^ChatGPTCalpicoRooms、~ChatGPTCalpicoRooms 等4|常规|—|platform 16.1 16.2 16.4|
|UIViewControllerRepresentable._layoutOptions|G_Layout.swift:18|4 / 0 / 0|CGF+2a4cc4|Sentry、ChatGPTAccountRoot、ChatGPTBugReport 等4|常规|—|controller 16.1 16.2 16.4|
|View.accessibilityLabel.string|SwiftUIView.swift:19|4 / 0 / 0|CGF+d41718|~TibroCore、^SwiftUIStyleguide、^ChatGPTMessageInput|常规|—|a11yLabel 16.1 16.2 16.4|
|View.colorEffect|Tabs18.swift:220|3 / 4 / 3|CGF+46582c|~DotBall、~SwiftUIStyleguide、^ChatGPTAvatar|常规|—|shader 16.1 16.2 16.4|
|View.keyframeAnimator.loop|Keyframes17.swift:317|3 / 5 / 3|CGF+23d690c|~ChatGPTNovaRoot、~ChatGPTCalpicoRooms、~SwiftUIStyleguide|常规|—|keyLoop 16.1 16.2 16.4|
|View.scrollIndicatorsFlash|SwiftUIView.swift:216|3 / 3 / 3|CGF+5008648|^ChatGPTMedia、~ChatGPTMessages、~ChatGPTMessageRowUI|常规|—|insets 16.1 16.2 16.4|
|PlainTextEditorStyle|Misc17.swift:162|3 / 4 / 1|CGF+267aa40|^ChatGPTProjects|常规|—|editor 16.1 16.2 16.4|
|View.matchedTransitionSource.config|Tabs18.swift:347|3 / 3 / 1|CGF+3a5c080|^CodexRemoteThread、^ChatGPTWritingBlocks、~SwiftUIToolbelt|常规|—|zoom 16.1 16.2 16.4|
|Color.resolved|Animation17.swift:511|3 / 0 / 0|CGF+276a734|^CodexRemoteThread、~ChatGPTReadAloud|常规|—|resolved 16.1 16.2 16.4|
|EnvironmentValues.navigationIndicatorVisibility|Misc17.swift:428|3 / 0 / 0|CGF+18868c0|~ChatGPTHistory|常规|—|values 16.1 16.2 16.4|
|KeyframeAnimator.loop|Keyframes17.swift:301|3 / 0 / 0|CGF+39fd274|~CodexRemoteThread、~PhoneUI、~SwiftUIStyleguide|常规|—|keyRepeat 16.1 16.2 16.4|
|KeyframeAnimator.trigger|Keyframes17.swift:295|3 / 0 / 0|CGF+161249c|~ChatGPTCalpicoRooms、~ChatGPTMessageRow、~ChatGPTFlashcards|常规|—|keyTrigger 16.1 16.2 16.4|
|ModifiedContent.accessibilityValue.string|SwiftUIView.swift:287|3 / 0 / 0|CGF+54f22d8|~ChatGPTWallet、~ChatGPTCalpicoRooms、^SwiftUIStyleguide|常规|—|a11yAttached 16.1 16.2 16.4|
|UIViewRepresentable._layoutOptions|G_Layout.swift:13|3 / 0 / 0|CGF+21ba64|Sentry、^ChatGPTADAVisualization|常规|—|platform 16.1 16.2 16.4|
|View.focusEffectDisabled|SwiftUIView.swift:211|2 / 5 / 3|CGF+c5580|~EmojiKit、^ChatGPT|常规|—|phases 16.1 16.2 16.4|
|View.typesettingLanguage.locale|Misc17.swift:377|2 / 2 / 3|CGF+4cc5168|~ChatGPTBrowserAuth|常规|—|locale 16.1 16.2 16.4|
|PhaseAnimator|Keyframes17.swift:358|2 / 2 / 2|CGF+7d21ba8|~ChatGPTMessageInputUI|常规|—|phase 16.1 16.2 16.4|
|View.containerRelativeFrame.count|SwiftUIView.swift:201|2 / 4 / 2|CGF+1479f8c|~^ChatGPTNovaRoot、^ChatGPTCustomInstructions|常规|—|relativeCount 16.1 16.2 16.4|
|View.onGeometryChange|SwiftUIView.swift:100|2 / 10 / 2|CGF+6442db4|~ChatGPTMessageWidgets、^ChatGPTMessageInputUI|常规|—|geometry 16.1 16.2 16.4|
|View.presentationCompactAdaptation.axes|OS16Presentation.swift:98|2 / 6 / 2|CGF+aefb64|^ChatGPTImageGen、~ChatGPTCollegePlan|常规|—|sheetAxes 16.1 16.2 16.4|
|View.sensoryFeedback.closure|Misc17.swift:80|2 / 3 / 2|CGF+4eb8c88|~ChatGPTCloudBrowser、~ChatGPTMessageInputUI|常规|—|feedbackChoice 16.1 16.2 16.4|
|ModifiedContent.accessibilityValue.text|SwiftUIView.swift:283|2 / 0 / 0|CGF+2faba34|~ChatGPTSpace、^ChatGPTSpace|常规|—|a11yAttached 16.1 16.2 16.4|
|UITraitDisplayGamut|UIKitTraits.swift:66|2 / 2 / 0|CGF+4c72a8c|^TibroVoiceBackground、^ChatGPTCalpicoRooms|常规|—|platform 16.1 16.2 16.4|
|UITraitUserInterfaceIdiom|UIKitTraits.swift:56|2 / 2 / 0|CGF+13becb4|^ChatGPTConversationSidebar|常规|—|platform 16.1 16.2 16.4|
|UIViewRepresentable.animate|Animation17.swift:220|2 / 0 / 0|CGF+1ef6bfc|~ChatGPTImageGen、~ChatGPTCalpicoRooms|常规|—|platform 16.1 16.2 16.4|
|View.popover.item|SwiftUIView.swift:239|2 / 0 / 0|CGF+d386e4|^SwiftUIToolbelt、~ChatGPTMessageInput|常规|—|popoverItem 16.1 16.2 16.4|
|EnvironmentValues.listSectionSpacing|Misc17.swift:425|1 / 1 / 17|CGF+589fa8|~SwiftUIStyleguide|常规|—|values 16.1 16.2 16.4|
|EnvironmentValues.backgroundProminence|Misc17.swift:419|1 / 1 / 11|CGF+147b2b8|~SwiftUIStyleguide|常规|—|values 16.1 16.2 16.4|
|EnvironmentValues.accessibilityPlayAnimatedImages|SwiftUIObs.swift:102|1 / 0 / 6|CGF+1e371d8|~ChatGPTImageGen|常规|—|values 16.1 16.2 16.4|
|EnvironmentValues.allowedDynamicRange|Misc17.swift:422|1 / 1 / 2|CGF+4a6c178|~TibroCore|常规|—|values 16.1 16.2 16.4|
|View.typesettingLanguage.explicit|Misc17.swift:378|1 / 1 / 2|CGF+8c260e8|^Files|常规|—|typeset 16.1 16.2 16.4|
|Shape.size.size|Tabs18.swift:397|1 / 0 / 1|CGF+9323d44|^SwiftUIStyleguide|常规|—|sized 16.1 16.2 16.4|
|Shape.size.width|UI342.swift:37|1 / 2 / 1|CGF+1a1f0d0|^ChatGPTConversation|常规|—|sized 16.1 16.2 16.4|
|Transition.apply|Animation17.swift:270|1 / 1 / 1|CGF+7d21568|~ChatGPTMessageInputUI|常规|—|transition 16.1 16.2 16.4|
|View.accessibilityLabel.builder|Animation17.swift:426|1 / 1 / 1|CGF+58115e0|~ChatGPTCalpicoRooms|常规|—|a11yLabel 16.1 16.2 16.4|
|View.fileExporter|Misc17.swift:462|1 / 1 / 1|CGF+6578ef8|~ChatGPTFileOpener|常规|—|export 16.1 16.2 16.4|
|View.fontDesign|OS16Font.swift:7|1 / 1 / 1|CGF+22816f0|~ChatGPTLogin|常规|—|font 16.1 16.2 16.4|
|View.labelsVisibility|SwiftUIView.swift:212|1 / 1 / 1|CGF+2bc3dc0|~ChatGPTModelSelection|常规|—|selectionTrait 16.1 16.2 16.4|
|View.mapStyle|G_MapCamera.swift:36|1 / 3 / 1|CGF+6d6f200|~ChatGPTPlacesUI|常规|—|map 16.1 16.2 16.4|
|View.onKeyPress.keys|Misc17.swift:113|1 / 1 / 1|CGF+197de4c|~ChatGPTConversation|常规|—|keys 16.1 16.2 16.4|
|View.onKeyPress.phases|Misc17.swift:117|1 / 2 / 1|CGF+7056658|~EmojiKit|常规|—|phases 16.1 16.2 16.4|
|View.onMapCameraChange|G_MapCamera.swift:37|1 / 1 / 1|CGF+6d6fdd8|^ChatGPTPlacesUI|常规|—|map 16.1 16.2 16.4|
|View.onTapGesture|CoordinateSpaces.swift:45|1 / 1 / 1|CGF+211c78|^ChatGPTADAVisualization|常规|—|tap 16.1 16.2 16.4|
|View.phaseAnimator|Keyframes17.swift:372|1 / 2 / 1|CGF+665da8c|~ChatGPTMessageRow|常规|—|phaseModifier 16.1 16.2 16.4|
|View.textEditorStyle|Misc17.swift:183|1 / 2 / 1|CGF+267ac24|^ChatGPTProjects|常规|—|editor 16.1 16.2 16.4|
|ModifiedContent.accessibilityHint.string|UI342.swift:8|1 / 0 / 0|CGF+578d3e4|~ChatGPTCalpicoRooms|常规|—|a11yAttached 16.1 16.2 16.4|
|ModifiedContent.accessibilityLabel.string|SwiftUIView.swift:280|1 / 0 / 0|CGF+48b57ac|~TibroCore|常规|—|a11yAttached 16.1 16.2 16.4|
|Text.typesettingLanguage|Misc17.swift:381|1 / 0 / 0|CGF+4caba10|~ChatGPTBrowserAuth|常规|—|locale 16.1 16.2 16.4|
|UITraitUserInterfaceLevel|UIKitTraits.swift:71|1 / 1 / 0|CGF+5767b54|^ChatGPTCalpicoRooms|常规|—|platform 16.1 16.2 16.4|
|UIViewControllerRepresentable.animate|Animation17.swift:227|1 / 0 / 0|CGF+4d84a00|~ChatGPTCalpico|常规|—|controller 16.1 16.2 16.4|
|View.accessibilityHint.string|SwiftUIView.swift:30|1 / 0 / 0|CGF+7cc8870|^ChatGPTMessageInputUI|常规|—|a11yValue 16.1 16.2 16.4|
|View.accessibilityIdentifier|SwiftUIView.swift:12|1 / 0 / 0|XPLAT+95ed8|^ValdiUIIOS|常规|—|a11yFlags 16.1 16.2 16.4|
|WindowGroup.lazyContent|SwiftUIScene.swift:313|1 / 0 / 0|MAIN+141c4|~ChatGPTAppLauncher|常规|—|window 16.1 16.2 16.4|
|UITraitBridgedEnvironmentKey|SwiftUIScene.swift:380|0 / 0 / 39|CGF witness+9da1f04|ChatGPTCalpicoRooms、ChatGPTConversationInterface、SwiftUIStyleguide 等7|常规|—|values 16.1 16.2 16.4|
|KeyframeAnimator|Keyframes17.swift:293|0 / 7 / 6|CGF body+ab63f8c|~ChatGPTMessageRow、ChatGPTFlashcards、CodexRemoteThread 等11 +?|常规|—|keyTrigger 16.1 16.2 16.4|
|EnvironmentValues.overlayArrangementZIndex|Misc17.swift:431|0 / 0 / 2|CGF keypath+4e59bd0|^ChatGPTCloudBrowser|常规|—|values 16.1 16.2 16.4|
|IsSelectionEnabledTraitKey|G_Layout.swift:22|0 / 0 / 2|CGF body+ade13ba|ChatGPTModelSelection、CodexRemoteThread|常规|—|selectionTrait 16.1 16.2 16.4|
|EnvironmentValues.splitArrangementAxis|Misc17.swift:434|0 / 0 / 1|CGF descriptor+9f6511c|?|常规|—|values 16.1 16.2 16.4|

## 已有执行证据

|目标|实现|调用 / 取址 / 类型|镜像和样例偏移|模块|风险|既有测试|新用例及通过版本|
|---|---|---:|---|---|---|---|---|
|LazyState|SwiftUIObs.swift:227|5049 / 609 / 2491|CGF+c5434|^CodexRemoteThread、~TibroCore、~CodexRemoteThread 等362 +?|图入口、布局|space16|lazyScroll 16.1 16.2 16.4|
|EmptyVisualEffect|Scroll.swift:1539|57 / 30 / 22|CGF+161c194|^CodexRemoteThread、~TibroCore、^ChatGPTCalpicoRooms 等21|图入口|spacegraph|inputs 16.1 16.2 16.4|
|ViewAlignedScrollTargetBehavior|Scroll.swift:203|48 / 19 / 10|CGF+53790c|^ChatGPTPlaces、~ChatGPTImageGen、^TibroCore 等11|图入口|library16|inputs 16.1 16.2 16.4|
|View.scrollTargetBehavior|Scroll.swift:1497|16 / 31 / 17|CGF+537c24|^ChatGPTImageGen、~ChatGPTImageGen、^ChatGPTBazaar 等13|图入口|library16|paging 16.1 16.2 16.4|
|TabContent|Tabs18.swift:10|4 / 4 / 0|CGF+1439ea8|^ChatGPTHealth、^ChatGPTCreatorProfiles|trap|space16|pages 16.1 16.2 16.4|
|TabBarOnlyTabViewStyle|Tabs18.swift:164|3 / 2 / 1|CGF+343acb8|~ChatGPTSpacesUI、^ChatGPTSpacesUI|图入口、布局|space16|pages 16.1 16.2 16.4|
|Layout._makeLayoutView|G_Layout.swift:31|2 / 0 / 0|CGF+572afc|ChatGPTBazaar、^ChatGPTCollegePlan|图入口|spacegraph|inputs 16.1 16.2 16.4|
|ForEach.TabContent|Tabs18.swift:63|0 / 2 / 0|CGF ldr+343aeec|~ChatGPTSpacesUI、^ChatGPTSpacesUI|trap、布局|space16|pages 16.1 16.2 16.4|
|Text.foregroundStyle|Animation17.swift:531|304 / 0 / 0|CGF+1faeb4|~ChatGPTCalpicoRooms、~ChatGPTSettings、~ChatGPTConnectors 等130 +?|布局|space16|hierarchy 16.1 16.2 16.4|
|Subview|Containers17.swift:86|97 / 50 / 31|CGF+6d2e40|^SwiftUIStyleguide、^ChatGPTMessageRow、~SwiftUIStyleguide 等11 +?|下标|library16|groups 16.1 16.2 16.4|
|Section|Section17.swift:11|63 / 129 / 194|CGF+6eee6c|^SwiftUIStyleguide、^ChatGPTBugReport、~ChatGPTMessageRow 等28|布局|space16|eachSection 16.1 16.2 16.4|
|SubviewsCollection|Containers17.swift:115|63 / 86 / 62|CGF+68cabc|^SwiftUIStyleguide、^ChatGPTMessageRow、~SwiftUIStyleguide 等34 +?|下标|library16|groups 16.1 16.2 16.4|
|LimitedAvailabilityToolbarContent|Misc17.swift:475|29 / 8 / 0|CGF+b761d0|~ChatGPTConversation、^ChatGPTNovaRoot、^SwiftUIStyleguide 等17|布局|library16|tabsToolbar 16.1 16.2 16.4|
|_ValueTransactionModifier|Misc17.swift:542|9 / 54 / 45|CGF+d1475c|^SwiftUIStyleguide、~ChatGPTCalpico、~ChatGPTCalpicoRooms 等6 +?|布局|modifiers|txn 16.1 16.2 16.4|
|SubviewsCollectionSlice|Containers17.swift:130|8 / 12 / 3|CGF+2f8e214|^ChatGPTMessageWidgets、~^ChatGPTSpace、~SwiftUIStyleguide +?|下标|library16|groups 16.1 16.2 16.4|
|StrokeShapeView|ShapeViews.swift:8|7 / 35 / 263|CGF+396f960|~CodexRemoteThread、^SwiftUIStyleguide、^CodexRemoteThread 等4|布局|space16|stroke 16.1 16.2 16.4|
|View.listSectionSpacing|Misc17.swift:446|6 / 0 / 0|CGF+27fc238|^ChatGPTPresentation、~ChatGPTSettings、~ChatGPTModelSelection 等4|布局|listspacing|spacing 16.1 16.2 16.4|
|Tab|Tabs18.swift:105|4 / 8 / 4|CGF+1439ac4|^ChatGPTSpacesUI、~ChatGPTSpacesUI、^ChatGPTCreatorProfiles|布局|space16|pages 16.1 16.2 16.4|
|_TupleTabContent|Tabs18.swift:51|4 / 4 / 2|CGF+14389c4|^ChatGPTCreatorProfiles、~ChatGPTCreatorProfiles|布局|tabs|tabTuple 16.1 16.2 16.4|
|_ContainerValueWritingModifier|Containers17.swift:40|2 / 34 / 51|CGF+929ae3c|~SwiftUIStyleguide|布局|modifiers|containerKey 16.1 16.2 16.4|
|Color.style|Symbols17.swift:53|1 / 0 / 0|CGF+5622a18|~ChatGPTCalpicoRooms|布局|style16|styleColor 16.1 16.2 16.4|
|StrokeBorderShapeView|ShapeViews.swift:22|0 / 31 / 262|CGF body+a9671fe|ChatGPTCalpicoRooms、ChatGPTAutomation、ChatGPTCloudBrowser 等103 +?|布局|space16|stroke 16.1 16.2 16.4|
|_LayoutDirectionBehaviorEffect|Animation17.swift:451|0 / 16 / 18|CGF body+ab5a6b2|SwiftUIStyleguide、~SwiftUIStyleguide、^SwiftUIStyleguide 等16|布局|space16|stroke 16.1 16.2 16.4|
|ButtonBorderShape.Shape|conf/Conformances.swift:22|0 / 2 / 0|CGF ldr+9334428|^SwiftUIStyleguide|布局|border|borderShape 16.1 16.2 16.4|
|Bindable|SwiftUIObs.swift:13|3875 / 142 / 392|CGF+c4490|~ChatGPTImageGen、^CodexRemoteThread、~ChatGPTConversation 等242 +?|常规|library16|environment 16.1 16.2 16.4|
|View.onChange.pair|SwiftUIView.swift:75|917 / 687 / 1311|CGF+c5330|~CodexRemoteThread、~TibroCore、~ChatGPTWallet 等183 +?|常规|space16|events 16.1 16.2 16.4|
|View.onChange.zero|SwiftUIView.swift:79|173 / 161 / 189|CGF+25fc00|~CodexRemoteThread、~ChatGPTMessageInput、~ChatGPTImageGen 等68|常规|onchange17|events 16.1 16.2 16.4|
|View.scrollBounceBehavior|OS16Presentation.swift:105|141 / 171 / 150|CGF+32b9d8|~ChatGPTSharing、~CodexRemoteThread、~ChatGPTCalpico 等78 +?|常规|space16|lazyScroll 16.1 16.2 16.4|
|View.contentMargins.length|Scroll.swift:1503|86 / 118 / 88|CGF+2e279c|~ChatGPTSettings、~SwiftUIStyleguide、~ChatGPTModelSelection 等49 +?|常规|space16|lazyScroll 16.1 16.2 16.4|
|View.presentationBackground|OS16Presentation.swift:80|76 / 150 / 110|CGF+2d57dc|~ChatGPTBazaar、~ChatGPTVoiceConversationUI、~SwiftUIStyleguide 等56|常规|library16|policy 16.1 16.2 16.4|
|View.scrollClipDisabled|SwiftUIView.swift:215|58 / 85 / 64|CGF+537bd0|~ChatGPTImageGen、~ChatGPTMessageWidgets、~ChatGPTProjects 等38|常规|library16|lazyScroll 16.1 16.2 16.4|
|ContentUnavailableView|Misc17.swift:225|55 / 40 / 54|CGF+1fc3e0|~CodexRemoteThread、~ChatGPTSites、~ChatGPTSettings 等30|常规|space16|empty 16.1 16.2 16.4|
|View.toolbarTitleDisplayMode|Misc17.swift:351|49 / 60 / 51|CGF+35fe24|~ChatGPTSettings、~ChatGPTAutomation、~ChatGPTCustomize 等29|常规|library16|chrome 16.1 16.2 16.4|
|UIGestureRecognizerRepresentable|GestureRepresentable.swift:8|43 / 1 / 91|CGF+160be5c|~ChatGPTCloudBrowser、~SwiftUIToolbelt、~ChatGPTVoice 等12|常规|gesturelocation|hold 16.1 16.2 16.4|
|View.onScrollGeometryChange|Scroll.swift:1478|42 / 68 / 41|CGF+3a7a08|~SwiftUIStyleguide、^CodexRemoteThread、~CodexRemoteThread 等29|常规|library16|lazyScroll 16.1 16.2 16.4|
|View.toolbarVisibility|SwiftUIView.swift:224|40 / 52 / 38|CGF+31ca80|~TibroCore、~ChatGPTConversation、^ChatGPTNovaRoot 等26|常规|space16|pages 16.1 16.2 16.4|
|View.scrollTargetLayout|SwiftUIView.swift:217|32 / 41 / 31|CGF+53e7e8|^ChatGPTImageGen、^ChatGPTPluginsDirectory、~ChatGPTPluginsDirectory 等21|常规|library16|lazyScroll 16.1 16.2 16.4|
|View.navigationDestination|SwiftUIView.swift:252|28 / 29 / 28|CGF+51dc60|~ChatGPTSettings、~ChatGPTSpace、~TibroCore 等18|常规|library16|directory 16.1 16.2 16.4|
|ContainerValueKey|Containers17.swift:6|25 / 9 / 20|CGF+6ef738|^SwiftUIStyleguide、~^SwiftUIStyleguide、~ChatGPTMessageRow 等7|常规|modifiers|containerKey 16.1 16.2 16.4|
|View.onScrollPhaseChange.pair|Scroll.swift:1485|21 / 32 / 22|CGF+b790d0|~ChatGPTConversationHome、^ChatGPTImageGen、^CodexRemoteThread 等16|常规|library16|lazyScroll 16.1 16.2 16.4|
|ButtonBorderShape.circle|OS16Presentation.swift:66|19 / 0 / 0|CGF+3bc228|~ChatGPTSettings、~ChatGPTFileLibrary、^ChatGPTFileLibrary 等15|常规|library16|tabsToolbar 16.1 16.2 16.4|
|View.presentationCompactAdaptation.one|OS16Presentation.swift:95|18 / 25 / 17|CGF+4c7590|^ChatGPTCommerce、^ChatGPTSpaces、^ChatGPTLanguageLearningBlocks 等15|常规|library16|policy 16.1 16.2 16.4|
|View.onScrollVisibilityChange|SwiftUIView.swift:220|18 / 18 / 16|CGF+3a0424|~ChatGPTImageGen、^EmojiKit、^ChatGPTImageGen 等15|常规|space16|lazyScroll 16.1 16.2 16.4|
|View.gesture|GestureRepresentable.swift:128|18 / 31 / 15|CGF+11c3644|~ChatGPTVoice、^ChatGPTCloudBrowser、~ChatGPTConversationHome 等15|常规|gesturelocation|hold 16.1 16.2 16.4|
|View.scrollPosition.id|Scroll.swift:1494|17 / 32 / 17|CGF+6a3508|^ChatGPTImageGen、~ChatGPTPluginsDirectory、~ChatGPTSkillsDirectory 等13|常规|library16|lazyScroll 16.1 16.2 16.4|
|GroupElementsOfContent|Containers17.swift:156|15 / 12 / 11|CGF+287b4a8|~SwiftUIStyleguide、^SwiftUIStyleguide、^SwiftUIToolbelt 等8|常规|library16|groups 16.1 16.2 16.4|
|View.presentationCornerRadius|OS16Presentation.swift:83|14 / 131 / 93|CGF+740090|~ChatGPTVoiceConversationUI、~ChatGPTPluginsDirectory、~ChatGPTModelSelectionUI 等13|常规|library16|policy 16.1 16.2 16.4|
|View.scrollPosition.position|Scroll.swift:1491|14 / 27 / 14|CGF+1be4b0c|~CodexRemoteThread、^ChatGPTSpace、~ChatGPTImageGen 等11|常规|space16|lazyScroll 16.1 16.2 16.4|
|Group.subviews|Containers17.swift:165|13 / 0 / 0|CGF+287bd68|^SwiftUIStyleguide、~SwiftUIStyleguide、~SwiftUIToolbelt 等6|常规|library16|groups 16.1 16.2 16.4|
|View.containerRelativeFrame.axes|SwiftUIView.swift:191|11 / 20 / 12|CGF+8f7b50|^ChatGPTFileLibrary、^ChatGPTCodex、^ChatGPTConversationHome 等9|常规|library16|lazyScroll 16.1 16.2 16.4|
|View.defaultScrollAnchor.anchor|Scroll.swift:1513|11 / 20 / 12|CGF+3bb6ac|~ChatGPTLogin、~ChatGPTLearningBlocks、^ChatGPTLogin 等9|常规|scroll|anchor 16.1 16.2 16.4|
|View.presentationBackgroundInteraction|OS16Presentation.swift:91|11 / 19 / 9|CGF+11b8a70|~ChatGPTSharing、~ChatGPTSpaces、^ChatGPTSharing 等9|常规|library16|policy 16.1 16.2 16.4|
|View.toolbar|Misc17.swift:350|10 / 27 / 11|CGF+11c7634|^ChatGPTConversationSidebar、~ChatGPTImageGen、~ChatGPTSpace 等5|常规|space16|chrome 16.1 16.2 16.4|
|ContentUnavailableView.search|Misc17.swift:272|6 / 0 / 0|CGF+1d2b008|~ChatGPTHealth、~ChatGPTSettings、~ChatGPTMemory 等6|常规|library16|searchEmpty 16.1 16.2 16.4|
|View.presentationContentInteraction|OS16Presentation.swift:87|4 / 6 / 4|CGF+2d27068|~ChatGPTSharing、~ChatGPTFileLibrary、~ChatGPTEcosystem 等4|常规|library16|policy 16.1 16.2 16.4|
|View.searchable|SwiftUIView.swift:244|4 / 4 / 3|CGF+17f3c94|~ChatGPTHistory、~ChatGPTSettings、^ChatGPTSharing +?|常规|space16|directory 16.1 16.2 16.4|
|TabContentBuilder|Tabs18.swift:32|3 / 5 / 3|CGF+144f7c0|~ChatGPTSpacesUI、^ChatGPTSpacesUI、~ChatGPTCreatorProfiles|常规|space16|pages 16.1 16.2 16.4|
|View.onScrollTargetVisibilityChange|Scroll.swift:1488|3 / 9 / 3|CGF+1ece5f0|~ChatGPTImageGen、~TibroCore、^ChatGPTWalletUI|常规|targets|paging 16.1 16.2 16.4|
|Tab.value|Tabs18.swift:122|3 / 0 / 0|CGF+1439b48|^ChatGPTCreatorProfiles、^ChatGPTSpacesUI|常规|space16|pages 16.1 16.2 16.4|
|TabView.selection|Tabs18.swift:147|3 / 0 / 0|CGF+1439514|~ChatGPTHealth、~ChatGPTSpacesUI、^ChatGPTCreatorProfiles|常规|space16|pages 16.1 16.2 16.4|
|View.navigationTransition|Tabs18.swift:345|2 / 3 / 1|CGF+3a55428|^CodexRemoteThread、~SwiftUIToolbelt|常规|library16|zoom 16.1 16.2 16.4|
|ForEach.sections|Containers17.swift:284|2 / 0 / 0|CGF+1468558|^SwiftUIStyleguide、~ChatGPTCustomInstructions|常规|containerrows|eachSection 16.1 16.2 16.4|
|Tab.label|Tabs18.swift:129|2 / 0 / 0|CGF+1d29398|^ChatGPTHealth|常规|tabs|tabTuple 16.1 16.2 16.4|
|View.accessibilityValue.text|SwiftUIView.swift:22|2 / 0 / 0|CGF+2fb5a2c|~ChatGPTSpace、^ChatGPTSpace|常规|space16|a11yValue 16.1 16.2 16.4|
|GroupSectionsOfContent|UI342.swift:20|1 / 0 / 1|CGF+723000|~ChatGPTBugReport|常规|ui342|groupSections 16.1 16.2 16.4|
|ForEach.subviews|Containers17.swift:280|1 / 0 / 0|CGF+95d662c|~^SwiftUIToolbelt|常规|containerrows|eachRow 16.1 16.2 16.4|
|Group.sections|UI342.swift:29|1 / 0 / 0|CGF+6ee828|^ChatGPTBugReport|常规|ui342|groupSections 16.1 16.2 16.4|
|View.matchedTransitionSource.id|Tabs18.swift:346|1 / 1 / 0|CGF+958af88|~SwiftUIToolbelt|常规|library16|zoom 16.1 16.2 16.4|
|ListSectionSpacingTraitKey|Misc17.swift:407|0 / 0 / 20|CGF body+a9d87f0|ChatGPTSettings、ChatGPTConnectors、ChatGPTCalpicoRooms 等12|常规|listspacing|spacing 16.1 16.2 16.4|
|SearchUnavailableContent.Actions|Misc17.swift:262|0 / 0 / 6|CGF body+ac188ae|ChatGPTHealth、ChatGPTSettings、ChatGPTMemory 等6|常规|library16|searchEmpty 16.1 16.2 16.4|
|SearchUnavailableContent.Description|Misc17.swift:256|0 / 0 / 6|CGF body+ac188ae|ChatGPTHealth、ChatGPTSettings、ChatGPTMemory 等6|常规|library16|searchEmpty 16.1 16.2 16.4|
|SearchUnavailableContent.Label|Misc17.swift:253|0 / 0 / 6|CGF body+ac188ae|ChatGPTHealth、ChatGPTSettings、ChatGPTMemory 等6|常规|library16|searchEmpty 16.1 16.2 16.4|
|DefaultTabLabel|Tabs18.swift:92|0 / 2 / 1|CGF body+ac0eb6c|^ChatGPTHealth、ChatGPTHealth|常规|tabs|tabTuple 16.1 16.2 16.4|

共 12,630 个直接调用点。已标记函数 27 个，调用或取址候选 6,603 个，区间候选 4,975 个，调用者区间候选 669 个，未归属 356 个。

## 已执行的既有宿主测试

* border — 52157268263
* containerrows — 52155935973
* gesturelocation — 52157268263
* library16 — 52161769002
* listspacing — 52161769002
* modifiers — 52155935973
* onchange17 — 52161769002
* scroll — 52155935973
* space16 — 52115880349
* spacegraph — 52157268263
* style16 — 52166243594
* tabs — 52155935973
* targets — 52155935973
* ui342 — 52161769002

## 新用例的运行记录

|用例|独立宿主|16.1|16.2|16.4|
|---|---|---|---|---|
|window|coverwindow|52162988152|52162828443|52164474360|
|lazyScroll|coverstate|52162988152|52162828443|52164474360|
|pages|coverstate|52162988152|52162828443|52164474360|
|tabTuple|coverstate|52162988152|52162828443|52164474360|
|groups|coverstate|52162988152|52162828443|52164474360|
|eachRow|coverstate|52162988152|52162828443|52164474360|
|eachSection|coverstate|52162988152|52162828443|52164474360|
|containerKey|coverstate|52162988152|52162828443|52164474360|
|stroke|coverstate|52162988152|52162828443|52164474360|
|styleColor|coverstate|52162988152|52162828443|52164474360|
|events|coverstate|52162988152|52162828443|52164474360|
|directory|coverstate|52162988152|52162828443|52164474360|
|policy|coverstate|52162988152|52162828443|52164474360|
|sdkEnvironment|coverclient|52162988152|52162828443|52164474360|
|inputs|covergraph|52162988152|52166415467|52164474360|
|visual|covergraph|52162988152|52166415467|52164474360|
|scrollEffect|covergraph|52162988152|52166415467|52164474360|
|paging|covergraph|52162988152|52166415467|52164474360|
|insets|covergraph|52162988152|52166415467|52164474360|
|anchor|covergraph|52162988152|52166415467|52164474360|
|geometry|covergraph|52162988152|52166415467|52164474360|
|relativeClosure|covergraph|52162988152|52166415467|52164474360|
|relativeCount|covergraph|52162988152|52166415467|52164474360|
|transition|covergraph|52162988152|52166415467|52164474360|
|map|covermap|52162988152|52166415467|52164474360|
|platform|coverbridge|52162988152|52166415467|52164474360|
|controller|coverbridge|52162988152|52166415467|52164474360|
|values|coverbridge|52162988152|52166415467|52164474360|
|txn|coverbridge|52162988152|52166415467|52164474360|
|placeholder|coverbridge|52162988152|52166415467|52164474360|
|borderShape|coverbridge|52162988152|52166415467|52164474360|
|menu|coverbridge|52162988152|52166415467|52164474360|
|spacing|coverbridge|52162988152|52166415467|52164474360|
|groupSections|coverbridge|52162988152|52166415467|52164474360|
|environment|coverenv|52162988152|52162828443|52164474360|
|hierarchy|coverink|52162988152|52162828443|52164474360|
|link|coverink|52162988152|52162828443|52164474360|
|renderer|coverink|52162988152|52162828443|52164474360|
|safeArea|coverink|52162988152|52162828443|52164474360|
|transaction|coverink|52162988152|52162828443|52164474360|
|animation|coverink|52162988152|52162828443|52164474360|
|subtraction|coverink|52162988152|52162828443|52164474360|
|sized|coverink|52162988152|52162828443|52164474360|
|selectionTrait|coverink|52162988152|52162828443|52164474360|
|phase|covermotion|52162988152|52162828443|52164474360|
|phaseModifier|covermotion|52162988152|52162828443|52164474360|
|keyTrigger|covermotion|52162988152|52162828443|52164474360|
|keyRepeat|covermotion|52162988152|52162828443|52164474360|
|keyModifier|covermotion|52162988152|52162828443|52164474360|
|keyLoop|covermotion|52162988152|52162828443|52164474360|
|field|coverinput|52162988152|52166415467|52164474360|
|editor|coverinput|52162988152|52166415467|52164474360|
|key|coverinput|52162988152|52166415467|52164474360|
|keys|coverkeys|52162988152|52162828443|52164474360|
|phases|coverinput|52162988152|52166415467|52164474360|
|hover|coverinput|52162988152|52166415467|52164474360|
|continuous|coverinput|52162988152|52166415467|52164474360|
|tap|coverinput|52162988152|52166415467|52164474360|
|hold|coverinput|52162988152|52166415467|52164474360|
|feedback|coverinput|52162988152|52166415467|52164474360|
|feedbackIf|coverinput|52162988152|52166415467|52164474360|
|feedbackChoice|coverinput|52162988152|52166415467|52164474360|
|export|covernav|52162988152|52162828443|52164474360|
|popover|covernav|52162988152|52162828443|52164474360|
|popoverItem|covernav|52162988152|52162828443|52164474360|
|zoom|covernav|52162988152|52162828443|52164474360|
|chrome|covernav|52162988152|52162828443|52164474360|
|sizing|covernav|52162988152|52162828443|52164474360|
|sheetAxes|covernav|52162988152|52162828443|52164474360|
|empty|covernav|52162988152|52162828443|52164474360|
|searchEmpty|covernav|52162988152|52162828443|52164474360|
|tabsToolbar|covernav|52162988152|52162828443|52164474360|
|locale|covertext|52162988152|52162828443|52164474360|
|typeset|covertext|52162988152|52162828443|52164474360|
|font|covertext|52162988152|52162828443|52164474360|
|a11yLabel|covertext|52162988152|52162828443|52164474360|
|a11yValue|covertext|52162988152|52162828443|52164474360|
|a11yAttached|covertext|52162988152|52162828443|52164474360|
|a11yFlags|covertext|52162988152|52162828443|52164474360|
|resourceImage|covertext|52162988152|52162828443|52164474360|
|resourceColor|covertext|52162988152|52162828443|52164474360|
|mix|covertext|52162988152|52162828443|52164474360|
|resolved|covertext|52162988152|52162828443|52164474360|
|shader|covertext|52162988152|52162828443|52164474360|

## 统计口径与复查方法

在项目根目录使用带 numpy 的 Python 3.12，预先创建 .ci/local。将下面的 ChatGPT.app 替换为本地应用目录。

```text
python gpt/cover_scan.py ChatGPT.app .ci/local/sites.json
python gpt/cover_report.py
python gpt/cover_shapes.py ChatGPT.app
python gpt/cover_runs.py
```

扫描只读镜像，报告依赖本机 .ci/results 的别名表和宿主结果，执行账本还需 .ci/requests/taken。
cover01 保留初始索引，cover16 起新增可用性保护的弱函数核对。仅有公开源码时无法重新生成执行证据。
主表取 genuine、relocated 两份清单的并集，再与各自 report 的 F/A/D 取交集。系统重定位没有进入本轮兼容库交集。另扫描 genuine 中指向兼容库的界面弱函数，按实际导出表分列。
同一类型的元数据、访问器、构造及见证归到该类型，返回不同结构或参数不同的 View 重载单列，opaque 描述符合入对应方法。
同时保留环境值、UIKit 特征键、容器与事务键的读写、布局和图入口。仅作为参数的数值、动画曲线、手势值、ChartContent、非视图 MapContent 等不单列。
NULL 是构建索引没有导出的槽，包括弱描述符和经可用性保护的弱函数，不尝试执行。它们在导入明细中单列，不能算通过。

调用为 __text 中到导入桩的 B/BL 指令数，包括尾调用。遇到单条 B 指令组成的跳板，改计上游 B/BL，跳板本身不计入。取址为相邻且寄存器匹配的 ADRP+LDR/ADD。
类型列按 Body、关联类型、字段、见证与环境键路径引用的出现次数计，同一类型字符串可以有多个使用者。
对符号引用解相对指针和绑定，按 Swift 名义类型父链求模块。按 LC_FUNCTION_STARTS 归并函数，
从已知类型访问器与见证经至多四级调用推断候选，同时纳入显式取函数地址和键路径访问器。共享入口可对应多个模块，模块次数不能相加。
未覆盖动态调用、非相邻寻址及所有间接跳转。编译器合并函数和版本分支会影响可达性。
风险取实现和已知辅助入口内的图操作、强制转换、解包、布局、陷阱与下标，命中不等于发生故障。
FIN 没有落入本表的渲染目标。splitArrangementAxis 找到键路径描述符，但没有定位到直接代码引用，未推断调用模块。

旧测试只认已执行且挂载相应子树的证据。新测试要求同一用例的五项断言和整个测试的零失败 DONE，
五步是挂载、改变输入、移除、重挂、再次移除。仅有元数据、构造或布局尺寸检查不计。
探针检查 SwiftUI 返回树的挂载和销毁，不能证明每个像素、用户操作、异步分支或登录后页面可用。
Map.position 返回的原生地图会挂载。兼容层没有执行内容构建器，ForEach.map 是 MapContent 而非独立 View，单列构造与数据检查，不加到渲染数。
popover、fileExporter 检查修饰器所在的首帧。未操作选择器、写文件或向外发送。WindowGroup 只创建一次，重挂的是其根内容中的条件子树。
资源名称只用于触发无资源时的回退，不据此判定图标配色。原生对照与异常记录见 [状态](STATUS_cover.md)。

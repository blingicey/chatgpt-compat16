"""Additional pairings scoped to imports left unmatched by previous profiles."""


def add_claude_aliases(SUBS, g_pair_remaining):
    SUBS.extend(('WidgetKit.' + t, 'GPTCompat16.CC' + t) for t in (
        'WidgetAccentedRenderingMode', 'AppIntentTimelineProvider', 'AppIntentRecommendation',
        'WidgetRelevance',
    ))
    SUBS.append(('__C.PKToolPickerInkingItem', 'GPTCompat16.CCPickerInkingItem'))
    g_pair_remaining()
    media(SUBS, g_pair_remaining)
    services(SUBS, g_pair_remaining)


def media(SUBS, g_pair_remaining):
    # The HealthKit descriptors form a single group: their type metadata,
    # conformances and dispatch thunk must all use the same result types.
    SUBS.extend(('HealthKit.' + name, 'GPTCompat16.CC' + name) for name in (
        'HKAsyncQuery', 'HKSamplePredicate', 'HKSampleQueryDescriptor',
        'HKStatisticsQueryDescriptor', 'HKStatisticsCollectionQueryDescriptor',
        'HKWorkoutRouteQueryDescriptor',
    ))
    SUBS.extend(('Vision.' + name, 'GPTCompat16.CCVision' + name) for name in (
        'RecognizeTextRequest', 'ImageProcessingRequest', 'QuadrilateralProviding',
        'RecognizedTextObservation', 'RecognizedText', 'CoordinateOrigin',
        'NormalizedPoint', 'NormalizedRect',
    ))
    SUBS.extend([
        ('ActivityKit.Activity<A>.PushTokenUpdates', 'GPTCompat16.CCLiveUpdates<A>'),
        ('ActivityKit.Activity.PushTokenUpdates', 'GPTCompat16.CCLiveUpdates'),
    ])
    g_pair_remaining()

def services(SUBS, g_pair_remaining):
    SUBS.extend([
        ('AuthenticationServices.ASAuthorizationPublicKeyCredentialPRFAssertionOutput',
         'GPTCompat16.CCPRFAssertionOutput'),
        ('Network.ProxyConfiguration', 'GPTCompat16.CCProxyConfiguration'),
        ('CryptoKit.HPKE', 'GPTCompat16.CCHPKE'),
        ('XPC.XPCDictionary', 'GPTCompat16.CCXPCDictionary'),
        ('XPC.XPCPeerHandler', 'GPTCompat16.CCXPCPeerHandler'),
        ('XPC.XPCRichError', 'GPTCompat16.CCXPCRichError'),
    ])
    g_pair_remaining()

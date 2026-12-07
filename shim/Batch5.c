// Batch 5 C entry points: Swift overlay symbols newer than iOS 16, defined under their mangled names.
#include <errno.h>
#include <stdint.h>
#include <stdio.h>

// Darwin.errno { get set }, Darwin.stderr { get }
int32_t gptc_darwin_errno_get(void) __asm__("_$s6Darwin5errnos5Int32Vvg");
int32_t gptc_darwin_errno_get(void) { return errno; }
void gptc_darwin_errno_set(int32_t v) __asm__("_$s6Darwin5errnos5Int32Vvs");
void gptc_darwin_errno_set(int32_t v) { errno = v; }
FILE *gptc_darwin_stderr(void) __asm__("_$s6Darwin6stderrSpySo7__sFILEVGvg");
FILE *gptc_darwin_stderr(void) { return stderr; }

// Swift.ExecutorJob.init(UnownedJob): both wrap the same job pointer
void *gptc_executorjob_init(void *job) __asm__("_$ss11ExecutorJobVyABScJcfC");
void *gptc_executorjob_init(void *job) { return job; }

// PhotosUI.PHPickerConfiguration iOS 17 properties: ignore (getter 0 = no capabilities disabled / no edges)
uintptr_t gptc_phpicker_get0(void) __asm__("_$s8PhotosUI21PHPickerConfigurationV20disabledCapabilitiesSo0cF0Vvg");
uintptr_t gptc_phpicker_get0(void) { return 0; }
void gptc_phpicker_set0(void) __asm__("_$s8PhotosUI21PHPickerConfigurationV20disabledCapabilitiesSo0cF0Vvs");
void gptc_phpicker_set0(void) {}
uintptr_t gptc_phpicker_get1(void) __asm__("_$s8PhotosUI21PHPickerConfigurationV26edgesWithoutContentMarginsSo21NSDirectionalRectEdgeVvg");
uintptr_t gptc_phpicker_get1(void) { return 0; }
void gptc_phpicker_set1(void) __asm__("_$s8PhotosUI21PHPickerConfigurationV26edgesWithoutContentMarginsSo21NSDirectionalRectEdgeVvs");
void gptc_phpicker_set1(void) {}

// Accessibility.AccessibilitySettings.prefersNonBlinkingTextInsertionIndicator (iOS 18)
_Bool gptc_ax_nonblinking(void) __asm__("_$sSo21AccessibilitySettingsV0A0E40prefersNonBlinkingTextInsertionIndicatorSbvgZ");
_Bool gptc_ax_nonblinking(void) { return 0; }

// PhotosUI.PHPickerConfiguration.Selection iOS 17 cases: resilient enum case tags (WC). iOS 16 only knows
// default (0) / ordered (1), so continuous -> default and continuousAndOrdered -> ordered.
const int32_t gptc_sel_continuous __asm__("_$s8PhotosUI21PHPickerConfigurationV9SelectionO10continuousyA2EmFWC") = 0;
const int32_t gptc_sel_continuous_ordered __asm__("_$s8PhotosUI21PHPickerConfigurationV9SelectionO20continuousAndOrderedyA2EmFWC") = 1;

// Resilient enum case tags (WC) for cases added after iOS 16. NULL here means a crash on first use.
// ControlSize on iOS 16: mini 0, small 1, regular 2, large 3 -> extraLarge falls back to large.
const uint32_t gptc_wc_controlsize_xl __asm__("_$s7SwiftUI11ControlSizeO10extraLargeyA2CmFWC") = 3;
// NWPath.UnsatisfiedReason on iOS 16 has tags 0...3; vpnInactive is only compared against, so never matches.
const uint32_t gptc_wc_nw_vpn __asm__("_$s7Network6NWPathV17UnsatisfiedReasonO11vpnInactiveyA2EmFWC") = 4;

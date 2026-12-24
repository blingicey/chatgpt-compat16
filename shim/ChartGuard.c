// Chart views of the app that cannot be built on iOS 16.
//
// Four SwiftUI views in ChatGPT.framework build a chart whose type is written with parameter packs
// (Charts.BuilderTuple<each ...>): LabeledSeriesChartView and ScatterChartView in module
// ChatGPTADAVisualization, StockWidgetChart in ChatGPTMessageWidgets and SiteTrafficAnalyticsChart in
// ChatGPTSites. The Swift runtime of iOS 16 cannot decode such a type name. For the first three, the first
// time SwiftUI asks the conformance "X : View" for its Body the runtime stops the process (fatalError in
// swift_getAssociatedTypeWitness, "Node kind 205"); the fourth gets a null type from a lookup by name inside
// its body. That happens whenever a message with a data-analysis chart or a stock chart comes on screen, or
// the traffic page of a published site is opened.
// The list is complete for this build of the app: a search from every failing lookup back through all direct
// calls and function addresses ends at these four body getters and at no other of the 5,790 views.
//
// A witness table of a conformance to SwiftUI.View is created by the runtime at first use (View is a
// resilient protocol) in ordinary writable memory. Right after launch we create the four tables and replace
// three slots in each, before SwiftUI can read them:
//   associated type Body          -> CCChartUnavailable (ChartPlaceholder.swift, an empty struct)
//   associated conformance        -> the witness table of CCChartUnavailable : View
//   body getter                   -> a function that returns the (empty) placeholder value
// The message then shows a short note where the chart would be. Nothing else changes.
#include <stdint.h>
#include <string.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <TargetConditionals.h>
#include <dispatch/dispatch.h>
#include <CoreFoundation/CoreFoundation.h>
#include <mach-o/dyld.h>
#include <mach-o/getsect.h>
#include <mach/mach.h>
#include "SafetyNet.h"

typedef struct { const void *md; uintptr_t state; } MetadataResponse;
extern const void *const *swift_getWitnessTable(const void *conformance, const void *type, const void *const *args);
extern const void *const *swift_conformsToProtocol(const void *type, const void *proto);
extern const uint32_t cc_view_proto[] __asm__("_$s7SwiftUI4ViewMp");
extern const char cc_view_req_conf   __asm__("_$s7SwiftUI4ViewP4BodyAC_AaBTn");
extern const char cc_view_req_body   __asm__("_$s4Body7SwiftUI4ViewPTl");
extern const char cc_view_req_getter __asm__("_$s7SwiftUI4ViewP4body4BodyQzvgTq");
extern const void *cc_chart_placeholder_type(void);

static const struct { const char *module, *name; } kViews[] = {
    {"ChatGPTADAVisualization", "LabeledSeriesChartView"},
    {"ChatGPTADAVisualization", "ScatterChartView"},
    {"ChatGPTMessageWidgets", "StockWidgetChart"},
    {"ChatGPTSites", "SiteTrafficAnalyticsChart"},      // file-private: sits in an anonymous context
};
enum { kViewCount = sizeof kViews / sizeof *kViews };

static struct { const void *md; const void *const *wt; int done; } gState[kViewCount];
static unsigned gSlotConf, gSlotBody, gSlotGetter;      // witness table indexes, 0 = unknown
static const void *gPlaceholder; static const void *const *gPlaceholderWT;

static const void *rel(const int32_t *p) { return *p ? (const char *)p + *p : NULL; }
static const void *relind(const int32_t *p) {
    int32_t o = *p;
    if (!o) return NULL;
    if (o & 1) return *(const void *const *)((const char *)p + (o & ~1));
    return (const char *)p + o;
}

// The placeholder is an empty struct, so the witness (result buffer in x8, self in x20) has nothing to do.
static void cc_chart_body(void) {}

// Requirement descriptor -> index in a witness table of View. 0 if it is not one of View's requirements.
static unsigned slot_of(const char *req) {
    const uint32_t *p = cc_view_proto;
    const char *first = (const char *)(p + 6) + (size_t)p[3] * 12;       // after the requirement signature
    if (req < first || (req - first) % 8) return 0;
    size_t i = (size_t)(req - first) / 8;
    return i < p[4] ? (unsigned)i + 1 : 0;
}

// A store that fails instead of faulting when the page is not writable.
static int put(const void *const *slot, const void *value) {
    return vm_write(mach_task_self(), (vm_address_t)slot, (vm_offset_t)&value, sizeof value) == KERN_SUCCESS;
}

static int prepare(void) {
    gSlotConf = slot_of(&cc_view_req_conf); gSlotBody = slot_of(&cc_view_req_body); gSlotGetter = slot_of(&cc_view_req_getter);
    if (!gSlotConf || !gSlotBody || !gSlotGetter) { gptc_log("chart guard: unknown layout of View (%u %u %u)", gSlotConf, gSlotBody, gSlotGetter); return 0; }
    gPlaceholder = cc_chart_placeholder_type();
    const void *const *vwt = gPlaceholder ? ((const void *const *const *)gPlaceholder)[-1] : NULL;
    if (!vwt || (uintptr_t)vwt[8] != 0) { gptc_log("chart guard: placeholder is not an empty type"); return 0; }
    gPlaceholderWT = swift_conformsToProtocol(gPlaceholder, cc_view_proto);
    if (!gPlaceholderWT) { gptc_log("chart guard: placeholder has no View conformance"); return 0; }
    return 1;
}

static void guard_one(int k, const int32_t *cd, const int32_t *desc) {
    MetadataResponse (*access)(uintptr_t) = (MetadataResponse (*)(uintptr_t))rel(&desc[3]);
    if (!access) { gptc_log("chart guard: %s has no metadata accessor", kViews[k].name); return; }
    MetadataResponse r = access(0);
    if (!r.md || r.state != 0) { gptc_log("chart guard: %s metadata incomplete", kViews[k].name); return; }
    const void *const *wt = swift_getWitnessTable(cd, r.md, NULL);
    if (!wt || wt[0] != (const void *)cd) { gptc_log("chart guard: %s has no witness table", kViews[k].name); return; }
    if (!((uintptr_t)wt[gSlotBody] & 1)) {       // already resolved by somebody: leave it alone
        gptc_log("chart guard: %s Body already resolved (%p)", kViews[k].name, wt[gSlotBody]); return;
    }
    int ok = put(&wt[gSlotGetter], (const void *)cc_chart_body) && put(&wt[gSlotConf], gPlaceholderWT) && put(&wt[gSlotBody], gPlaceholder);
    ok = ok && wt[gSlotBody] == gPlaceholder && wt[gSlotConf] == (const void *)gPlaceholderWT && wt[gSlotGetter] == (const void *)cc_chart_body;
    gState[k].md = r.md; gState[k].wt = wt; gState[k].done = ok;
    gptc_log("chart guard: %s %s", kViews[k].name, ok ? "replaced by placeholder" : "COULD NOT be replaced (table not writable)");
}

static int guard_all(void) {
    if (!prepare()) return 0;
    const struct mach_header_64 *mh = NULL;
    for (uint32_t i = 0, n = _dyld_image_count(); i < n && !mh; i++) {
        const char *name = _dyld_get_image_name(i), *suffix = "/ChatGPT.framework/ChatGPT";
        size_t l = name ? strlen(name) : 0, s = strlen(suffix);
        if (l >= s && !strcmp(name + l - s, suffix)) mh = (const struct mach_header_64 *)_dyld_get_image_header(i);
    }
    unsigned long size = 0;
    const int32_t *recs = mh ? (const int32_t *)getsectiondata(mh, "__TEXT", "__swift5_proto", &size) : NULL;
    if (!recs) { gptc_log("chart guard: ChatGPT.framework conformance list not found"); return 0; }
    int found = 0;
    for (unsigned long i = 0; i < size / 4 && found < kViewCount; i++) {
        const int32_t *cd = rel(&recs[i]);
        if (!cd || ((uint32_t)cd[3] >> 3 & 7) != 0) continue;             // direct type descriptors only
        if (relind(&cd[0]) != (const void *)cc_view_proto) continue;
        const int32_t *desc = rel(&cd[1]);
        if (!desc || ((uint32_t)desc[0] & 0x9f) != 17) continue;           // a non-generic struct
        const char *name = rel(&desc[2]);
        const int32_t *parent = relind(&desc[1]);
        while (parent && ((uint32_t)parent[0] & 0x1f) == 2) parent = relind(&parent[1]);   // skip anonymous contexts
        if (!name || !parent || ((uint32_t)parent[0] & 0x1f) != 0) continue;   // otherwise declared in a module
        const char *module = rel(&parent[2]);
        for (int k = 0; k < kViewCount; k++) {
            if (gState[k].wt || strcmp(name, kViews[k].name) || !module || strcmp(module, kViews[k].module)) continue;
            guard_one(k, cd, desc); found++;
        }
    }
    int done = 0; for (int k = 0; k < kViewCount; k++) done += gState[k].done;
    gptc_log("chart guard: %d of %d chart views replaced", done, kViewCount);
    return done;
}

// Runs until every view is replaced; later calls do nothing.
static void guard_once(void) {
    static int complete;
    if (!complete) complete = guard_all() == kViewCount;
}
static void on_launch(CFNotificationCenterRef center, void *observer, CFNotificationName name, const void *object, CFDictionaryRef info) {
    guard_once();
}

// The app's own initializers have not run yet when this library is loaded, so the work cannot be done here.
// Two chances, both on the main thread after every image is loaded. The launch notification is posted before the
// first scene connects, so no view of the app has been built yet. The main-queue block only runs after UIKit's
// launch work (measured: about two seconds later) and is kept as the second attempt.
__attribute__((constructor)) static void cc_chart_guard(void) {
    CFNotificationCenterAddObserver(CFNotificationCenterGetLocalCenter(), NULL, on_launch,
                                    CFSTR("UIApplicationDidFinishLaunchingNotification"), NULL,
                                    CFNotificationSuspensionBehaviorDeliverImmediately);
    dispatch_async(dispatch_get_main_queue(), ^{ guard_once(); });
}

#if TARGET_OS_SIMULATOR
// CC_SELFTEST=chart: ask the Swift runtime for Body and Body : View of the guarded views, exactly as SwiftUI does
// when it first renders them. Without the guard the first call ends the process.
extern MetadataResponse swift_getAssociatedTypeWitness(uintptr_t request, const void *wt, const void *type, const void *reqBase, const void *assocType);
extern const void *swift_getAssociatedConformanceWitness(const void *wt, const void *type, const void *assocType, const void *reqBase, const void *assocConf);
void cc_selftest_chart(void) {
    char path[1100] = "", line[400]; const char *tmp = getenv("TMPDIR");
    if (tmp) { snprintf(path, sizeof path, "%s/cc_out", tmp); mkdir(path, 0755); snprintf(path, sizeof path, "%s/cc_out/selftest_chart.txt", tmp); }
    FILE *f = *path ? fopen(path, "w") : NULL;
    const char *base = (const char *)(cc_view_proto + 6) + (size_t)cc_view_proto[3] * 12 - 8;   // requirement i is slot i + 1
    int pass = 0;
    for (int k = 0; k < kViewCount; k++) {
        int ok = gState[k].done;
        if (ok) {
            MetadataResponse r = swift_getAssociatedTypeWitness(0, gState[k].wt, gState[k].md, base, &cc_view_req_body);
            const void *c = swift_getAssociatedConformanceWitness(gState[k].wt, gState[k].md, r.md, base, &cc_view_req_conf);
            ok = r.md == gPlaceholder && r.state == 0 && c == (const void *)gPlaceholderWT
                && swift_conformsToProtocol(gState[k].md, cc_view_proto) == gState[k].wt
                && gState[k].wt[gSlotGetter] == (const void *)cc_chart_body;
        }
        pass += ok;
        snprintf(line, sizeof line, "%s chart.%s", ok ? "PASS" : "FAIL", kViews[k].name);
        fprintf(stderr, "[GPTCompat16][selftest:chart] %s\n", line); if (f) fprintf(f, "%s\n", line);
    }
    snprintf(line, sizeof line, "slots conf=%u body=%u getter=%u", gSlotConf, gSlotBody, gSlotGetter);
    fprintf(stderr, "[GPTCompat16][selftest:chart] %s\n", line); if (f) fprintf(f, "%s\n", line);
    snprintf(line, sizeof line, "DONE chart pass=%d fail=%d", pass, kViewCount - pass);
    fprintf(stderr, "[GPTCompat16][selftest:chart] %s\n", line); if (f) { fprintf(f, "%s\n", line); fclose(f); }
}
#endif

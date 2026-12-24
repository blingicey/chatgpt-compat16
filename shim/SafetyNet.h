// Consolidated log of the compatibility layer: <app container>/Documents/GPTCompat16.log
// (implemented in SafetyNet.m; on device the owner takes the file out with the Files app).
//
// One line per call: a time stamp, the time since process start and the thread are prepended and a
// newline is appended. Thread-safe, never buffered (a crash right after the call does not lose the
// line), also mirrored to the unified log and to stderr with a "[GPTCompat16] " prefix.
// Safe to call from any constructor or +load of this library. NOT async-signal-safe.
#ifndef GPTC_SAFETYNET_H
#define GPTC_SAFETYNET_H

#ifdef __cplusplus
extern "C" {
#endif

void gptc_log(const char *fmt, ...) __attribute__((format(printf, 1, 2)));
void gptc_logc(const char *text);      // plain C string; from Swift: @_silgen_name("gptc_logc") func gptc_logc(_ s: UnsafePointer<CChar>)
#ifdef __OBJC__
@class NSString;
void gptc_logs(NSString *text);        // from Swift: @_silgen_name("gptc_logs") func gptc_logs(_ s: NSString)
#endif

#ifdef __cplusplus
}
#endif
#endif

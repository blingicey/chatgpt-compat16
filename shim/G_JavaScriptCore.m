// BigInt is supported by Safari's JS engine on iOS 16. The four C API
// conveniences are newer. Pass every value as an argument, never as source.
@import JavaScriptCore;
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>

static JSValueRef callBigInt(JSContextRef ctx, const char *body, size_t count,
                             const JSValueRef *args, JSValueRef *exception) {
    JSStringRef script = JSStringCreateWithUTF8CString(body);
    JSObjectRef fn = JSObjectMakeFunction(ctx, NULL, 0, NULL, script, NULL, 1, exception);
    JSStringRelease(script);
    if (!fn) return NULL;
    return JSObjectCallAsFunction(ctx, fn, NULL, count, args, exception);
}

JSValueRef g16_bigint_string(JSContextRef, JSStringRef, JSValueRef *)
    __asm__("_JSBigIntCreateWithString");
JSValueRef g16_bigint_string(JSContextRef ctx, JSStringRef text, JSValueRef *exception) {
    JSValueRef value = JSValueMakeString(ctx, text);
    return callBigInt(ctx, "return BigInt(arguments[0])", 1, &value, exception);
}

JSValueRef g16_bigint_i64(JSContextRef, int64_t, JSValueRef *)
    __asm__("_JSBigIntCreateWithInt64");
JSValueRef g16_bigint_i64(JSContextRef ctx, int64_t number, JSValueRef *exception) {
    char text[32];
    snprintf(text, sizeof text, "%" PRId64, number);
    JSStringRef s = JSStringCreateWithUTF8CString(text);
    JSValueRef result = g16_bigint_string(ctx, s, exception);
    JSStringRelease(s);
    return result;
}

int64_t g16_value_i64(JSContextRef, JSValueRef, JSValueRef *)
    __asm__("_JSValueToInt64");
int64_t g16_value_i64(JSContextRef ctx, JSValueRef value, JSValueRef *exception) {
    JSValueRef result = callBigInt(ctx,
        "let x=arguments[0]; if(typeof x !== 'bigint'){"
        "x=Number(x); if(!Number.isFinite(x))return '0'; x=BigInt(Math.trunc(x))}"
        "return BigInt.asIntN(64,x).toString()", 1, &value, exception);
    if (!result) return 0;
    JSStringRef s = JSValueToStringCopy(ctx, result, exception);
    if (!s) return 0;
    char text[32];
    size_t n = JSStringGetUTF8CString(s, text, sizeof text);
    JSStringRelease(s);
    return n ? strtoll(text, NULL, 10) : 0;
}

JSRelationCondition g16_compare_i64(JSContextRef, JSValueRef, int64_t, JSValueRef *)
    __asm__("_JSValueCompareInt64");
JSRelationCondition g16_compare_i64(JSContextRef ctx, JSValueRef value, int64_t n, JSValueRef *exception) {
    JSValueRef rhs = g16_bigint_i64(ctx, n, exception);
    if (!rhs) return kJSRelationConditionUndefined;
    JSValueRef args[] = {value, rhs};
    JSValueRef result = callBigInt(ctx,
        "let [a,b]=arguments;return a==b?0:a<b?-1:a>b?1:2", 2, args, exception);
    if (!result) return kJSRelationConditionUndefined;
    double order = JSValueToNumber(ctx, result, exception);
    if (order == 0) return kJSRelationConditionEqual;
    if (order == -1) return kJSRelationConditionLessThan;
    if (order == 1) return kJSRelationConditionGreaterThan;
    return kJSRelationConditionUndefined;
}

#if TARGET_OS_SIMULATOR
int32_t cc_round_bigint(void) {
    JSGlobalContextRef ctx = JSGlobalContextCreate(NULL);
    if (!ctx) return -1;
    int32_t passed = 0;
    const int64_t values[] = {INT64_MIN, -9007199254740993LL, 0, 9007199254740993LL, INT64_MAX};
    for (unsigned i = 0; i < sizeof(values)/sizeof(values[0]); ++i) {
        JSValueRef ex = NULL;
        JSValueRef v = g16_bigint_i64(ctx, values[i], &ex);
        if (!v || ex) continue;
        JSValueProtect(ctx, v);
        if (g16_value_i64(ctx, v, &ex) == values[i] && !ex &&
            g16_compare_i64(ctx, v, values[i], &ex) == kJSRelationConditionEqual && !ex) passed++;
        JSValueUnprotect(ctx, v);
    }
    JSValueRef ex = NULL;
    JSStringRef overflow = JSStringCreateWithUTF8CString("18446744073709551615");
    JSValueRef v = g16_bigint_string(ctx, overflow, &ex);
    if (v && !ex && g16_value_i64(ctx, v, &ex) == -1 && !ex) passed++;
    JSStringRelease(overflow);
    JSStringRef invalid = JSStringCreateWithUTF8CString("not-an-integer");
    ex = NULL;
    if (!g16_bigint_string(ctx, invalid, &ex) && ex) passed++;
    JSStringRelease(invalid);
    JSGlobalContextRelease(ctx);
    return passed;
}
#endif

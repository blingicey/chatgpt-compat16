#import <TargetConditionals.h>
#if !TARGET_OS_SIMULATOR
#import <dispatch/dispatch.h>

extern void cc_prime_storefront(void);

__attribute__((constructor))
static void cc_storefront_boot(void) {
    // Run after initializers and the logging setup have completed.
    dispatch_async(dispatch_get_main_queue(), ^{
        cc_prime_storefront();
    });
}
#endif

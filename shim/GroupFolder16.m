// A shared folder for a package that was signed again.
//
// Both apps keep data in the folder of their app group and count on it: the store installation always has it. A tool that
// signs the package with another team cannot keep the group, and iOS then has no folder to give. Nobody else reads it here
// (the package has no widgets or extensions), so the app gets one of its own instead. Only for the group of each app: a
// library that asks for another one means to learn that it is not there. An answer of the system is never replaced, and a
// package that kept the right, as TrollStore's do, never gets the other folder: its data must not end up in two places.
#import <Foundation/Foundation.h>
#import <Security/Security.h>
#import <dlfcn.h>
#import <objc/runtime.h>
#include "SafetyNet.h"

typedef NSURL *(*Ask)(NSFileManager *, SEL, NSString *);
static Ask systemAsk;

// Whether this package was certainly signed without the group. The functions are not in the public headers; without an answer
// the app gets what the system says, rather than a second folder.
static BOOL signedWithout(NSString *group) {
    CFTypeRef (*fromSelf)(CFAllocatorRef) = dlsym(RTLD_DEFAULT, "SecTaskCreateFromSelf");
    CFTypeRef (*copy)(CFTypeRef, CFStringRef, CFErrorRef *) = dlsym(RTLD_DEFAULT, "SecTaskCopyValueForEntitlement");
    CFTypeRef task = fromSelf && copy ? fromSelf(NULL) : NULL;
    if (!task) return NO;
    CFErrorRef error = NULL;
    id groups = CFBridgingRelease(copy(task, CFSTR("com.apple.security.application-groups"), &error));
    CFRelease(task);
    if (error) {
        gptc_log("shared folder: the package's rights cannot be read (%ld)", (long)CFErrorGetCode(error));
        CFRelease(error);
        return NO;
    }
    return ![groups isKindOfClass:NSArray.class] || ![groups containsObject:group];
}

static NSURL *ownFolder(NSFileManager *files, NSString *group) {
    if (![@[@"group.com.openai.chat", @"group.com.anthropic.claude"] containsObject:group] || !signedWithout(group)) return nil;
    NSURL *support = [files URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *folder = [[support URLByAppendingPathComponent:@"AppGroups" isDirectory:YES] URLByAppendingPathComponent:group isDirectory:YES];
    // The folders the system puts into a new one.
    for (NSString *inside in @[@"Library/Caches", @"Library/Preferences", @"Library/Application Support"]) {
        NSError *error = nil;
        if (![files createDirectoryAtURL:[folder URLByAppendingPathComponent:inside isDirectory:YES] withIntermediateDirectories:YES
                              attributes:nil error:&error]) {
            gptc_log("shared folder: cannot make one (%ld)", (long)error.code);
            return nil;
        }
    }
    return folder;
}

static NSURL *ask(NSFileManager *self, SEL cmd, NSString *group) {
    NSURL *url = systemAsk(self, cmd, group);
    if (url || ![group isKindOfClass:NSString.class]) return url;
    url = ownFolder(self, group);
    static dispatch_once_t once;
    if (url) dispatch_once(&once, ^{ gptc_log("shared folder: not allowed here, the app uses one of its own"); });
    return url;
}

__attribute__((constructor)) static void installOwnFolder(void) {
    Method m = class_getInstanceMethod(NSFileManager.class, @selector(containerURLForSecurityApplicationGroupIdentifier:));
    if (!m || method_getNumberOfArguments(m) != 3) return;
    systemAsk = (Ask)method_getImplementation(m);
    method_setImplementation(m, (IMP)ask);
}

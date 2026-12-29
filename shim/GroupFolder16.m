// A shared folder for a package that was signed again.
//
// Both apps keep data in the folder of their app group and count on it: the store installation always has it. A tool that
// signs the package with another team cannot keep the group, and iOS then has no folder to give. Nobody else reads it here
// (the package has no widgets or extensions), so the app gets one of its own instead. An answer of the system is never
// replaced: with the original rights, as TrollStore keeps them, nothing changes.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include "SafetyNet.h"

typedef NSURL *(*Ask)(NSFileManager *, SEL, NSString *);
static Ask systemAsk;

static NSURL *ownFolder(NSFileManager *files, NSString *group) {
    // As the system: a group's name begins with "group.", and it names one folder.
    if (![group hasPrefix:@"group."] || group.length > 200 || [group rangeOfString:@"/"].length) return nil;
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

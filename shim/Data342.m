#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

// The app reads pointer storage at all three imports. iOS 16 has no ISO
// gain map decoder. Queries with the unsupported auxiliary type return nil.
// Use separate local identifiers to avoid inheriting SDK availability.
NSString *const ccMimeKey __asm__("_AVURLAssetOverrideMIMETypeKey") = @"AVURLAssetOverrideMIMETypeKey";
NSString *const ccImageSpace __asm__("_kCGImageAuxiliaryDataInfoColorSpace") = @"ColorSpace";
NSString *const ccGainMap __asm__("_kCGImageAuxiliaryDataTypeISOGainMap") = @"urn:iso:std:iso:ts:21496:-1";
UIAccessibilityTraits ccToggleTrait __asm__("_UIAccessibilityTraitToggleButton");

__attribute__((constructor)) static void cc_init_toggle_trait(void) {
    ccToggleTrait = UIAccessibilityTraitButton;
}

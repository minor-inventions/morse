#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>

typedef NS_ENUM(NSInteger, MorseLensResult) {
    MorseLensResultPending,
    MorseLensResultApplied,
    MorseLensResultUnsupported,
};

/// The layer inside native glass that bends what's behind it, once AppKit has made it.
CALayer * _Nullable MorseFindLens(CALayer * _Nonnull layer);

/// A failed write can leave partial changes. Discard the view on unsupported.
MorseLensResult MorseApplyChatLens(CALayer * _Nonnull layer, NSDictionary<NSString *, NSNumber *> * _Nonnull profile);

NSGlassEffectView * _Nonnull MorseMakeInspectorGlass(void) API_AVAILABLE(macos(27.0));

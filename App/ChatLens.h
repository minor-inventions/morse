#import <QuartzCore/QuartzCore.h>

typedef NS_ENUM(NSInteger, MorseLensResult) {
    MorseLensResultPending,
    MorseLensResultApplied,
    MorseLensResultUnsupported,
};

/// A failed write can leave partial changes. Discard the view on unsupported.
MorseLensResult MorseApplyChatLens(CALayer * _Nonnull layer, NSDictionary<NSString *, NSNumber *> * _Nonnull profile);

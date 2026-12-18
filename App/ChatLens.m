#import "ChatLens.h"

// Restrict undocumented KVC to the chat's own glass. Swift cannot catch an
// Objective-C exception if a system update removes a key or makes it read-only.
static MorseLensResult tune(CALayer *layer, NSDictionary<NSString *, NSNumber *> *profile) {
    for (NSObject *filter in layer.filters) {
        if (![filter respondsToSelector:NSSelectorFromString(@"name")] ||
            ![[filter valueForKey:@"name"] isEqual:@"glassBackground"]) continue;

        if (![filter respondsToSelector:NSSelectorFromString(@"inputKeys")]) return MorseLensResultUnsupported;
        NSArray *keys = [filter valueForKey:@"inputKeys"];
        NSMutableDictionary<NSString *, NSNumber *> *changes = [NSMutableDictionary dictionary];
        for (NSString *key in profile) {
            if (![keys containsObject:key]) return MorseLensResultUnsupported;
            NSString *path = [@"filters.glassBackground." stringByAppendingString:key];
            NSNumber *current = [layer valueForKeyPath:path];
            if (![current isKindOfClass:NSNumber.class] || !isfinite(current.doubleValue)) {
                return MorseLensResultUnsupported;
            }
            if (fabs(current.doubleValue - profile[key].doubleValue) > 0.001) changes[path] = profile[key];
        }
        for (NSString *path in changes) [layer setValue:changes[path] forKeyPath:path];
        for (NSString *path in changes) {
            NSNumber *actual = [layer valueForKeyPath:path];
            if (![actual isKindOfClass:NSNumber.class] || !isfinite(actual.doubleValue) ||
                fabs(actual.doubleValue - changes[path].doubleValue) > 0.001) return MorseLensResultUnsupported;
        }
        return MorseLensResultApplied;
    }
    for (CALayer *child in layer.sublayers) {
        MorseLensResult result = tune(child, profile);
        if (result != MorseLensResultPending) return result;
    }
    return MorseLensResultPending;
}

MorseLensResult MorseApplyChatLens(CALayer *layer, NSDictionary<NSString *, NSNumber *> *profile) {
    @try {
        return tune(layer, profile);
    } @catch (NSException *exception) {
        return MorseLensResultUnsupported;
    }
}

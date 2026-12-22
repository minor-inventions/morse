#import "Glass.h"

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
            // A listed input with no value yet is only off.
            if (current && (![current isKindOfClass:NSNumber.class] || !isfinite(current.doubleValue))) {
                return MorseLensResultUnsupported;
            }
            if (!current || fabs(current.doubleValue - profile[key].doubleValue) > 0.001) changes[path] = profile[key];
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

CALayer *MorseFindLens(CALayer *layer) {
    @try {
        for (NSObject *filter in layer.filters) {
            if ([filter respondsToSelector:NSSelectorFromString(@"name")] &&
                [[filter valueForKey:@"name"] isEqual:@"glassBackground"]) return layer;
        }
        for (CALayer *child in layer.sublayers) {
            CALayer *found = MorseFindLens(child);
            if (found) return found;
        }
    } @catch (NSException *exception) {
    }
    return nil;
}

MorseLensResult MorseApplyChatLens(CALayer *layer, NSDictionary<NSString *, NSNumber *> *profile) {
    @try {
        return tune(layer, profile);
    } @catch (NSException *exception) {
        return MorseLensResultUnsupported;
    }
}

// On macOS 27 the undocumented Inspector preset keeps a warm gray over white windows.
// A rejected write can leave the view partially configured, so fall back to fresh regular glass.
NSGlassEffectView *MorseMakeInspectorGlass(void) {
    NSGlassEffectView *glass = [NSGlassEffectView new];
    @try {
        if ([glass respondsToSelector:NSSelectorFromString(@"set_variant:")] &&
            [glass respondsToSelector:NSSelectorFromString(@"_variant")]) {
            NSNumber *inspector = @18;
            [glass setValue:inspector forKey:@"_variant"];
            if ([inspector isEqual:[glass valueForKey:@"_variant"]]) return glass;
        }
    } @catch (NSException *exception) {
        // AppKit can reject an undocumented key even when the selectors exist.
    }
    return [NSGlassEffectView new];
}

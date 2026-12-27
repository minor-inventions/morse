#import "PhoneControl.h"
#import <dlfcn.h>
#import <objc/runtime.h>
#import <os/log.h>

// Development device only. Use the automation session iOS authorizes for this
// process. Never launch a test runner, change device settings or request a PIN.
@protocol Workspace <NSObject>
+ (instancetype)defaultWorkspace;
- (BOOL)openApplicationWithBundleID:(NSString *)identifier;
@end

BOOL OpenPhoneApp(NSString *bundleID) {
    @try {
        Class<Workspace> cls = NSClassFromString(@"LSApplicationWorkspace");
        if (![cls respondsToSelector:@selector(defaultWorkspace)]) return NO;
        id<Workspace> workspace = [cls defaultWorkspace];
        return [workspace respondsToSelector:@selector(openApplicationWithBundleID:)]
            && [workspace openApplicationWithBundleID:bundleID];
    } @catch (NSException *exception) { return NO; }
}

@protocol SessionPromise <NSObject>
@property(readonly) BOOL promiseFulfilled;
@property(readonly) id value;
@property(readonly) NSError *error;
@end

@protocol SessionProxy <NSObject>
- (void)_XCT_disableAutomationModeWithReply:(void (^)(void))reply;
- (void)_XCT_requestBackgroundAssertionForPID:(int)pid reply:(void (^)(BOOL))reply;
@end

@protocol SessionLink <NSObject>
- (void)invalidate;
@end

@protocol DeveloperSession <NSObject>
- (id<SessionLink>)connection;
+ (id<SessionPromise>)sharedSessionPromiseAndImplicitlyInitiateSession:(BOOL)start;
+ (id)connectionForInitiatingSharedSession;
+ (void)sessionWithConnection:(id)connection completion:(void (^)(id, NSError *))completion;
- (id)registerInvalidationHandler:(void (^)(void))handler;
- (BOOL)supportsAutomationMode;
- (id<SessionProxy>)daemonProxy;
- (BOOL)enableAutomationModeWithError:(NSError **)error;
- (BOOL)disableAutomationModeWithError:(NSError **)error;
- (void)setImplicitEventConfirmationIntervalForCurrentContext:(NSTimeInterval)seconds;
@end

@protocol Snapshot <NSObject>
@property(readonly) NSUInteger elementType;
@property(readonly) NSString *label, *identifier, *placeholderValue;
@property(readonly) id value;
@property(readonly) CGRect frame;
@property(readonly, getter=isEnabled) BOOL enabled;
@property(readonly, getter=isSelected) BOOL selected;
@property(readonly) NSArray<id<Snapshot>> *children;
@end
// Private. A list keeps controls it hasn't drawn yet, at made-up places. This asks iOS what's really there.
@protocol HitPoint <NSObject>
@property(readonly, getter=isHittable) BOOL hittable;
@property(readonly) CGPoint hitPoint;
@end
@protocol HitTested <NSObject>
- (id<HitPoint>)hitPoint:(NSError **)error;
- (id)accessibilityElement;
@end
@protocol FrontApp <NSObject>
@property(readonly) NSString *bundleID;
@end
@protocol HitTester <NSObject>
+ (instancetype)sharedDevice;
- (id<HitTester>)accessibilityInterface;
- (id)hitTestElement:(id)root withPoint:(CGPoint)point error:(NSError **)error;
// Newest first. Private, and the only way to see that one app opened another.
- (NSArray<id<FrontApp>> *)activeForegroundApplications;
@end
// Private on iOS. Without it Morse can't tell which field has the cursor.
@protocol KeyboardFocus <NSObject>
@property(readonly) BOOL hasKeyboardFocus;
@end
@protocol Coordinate
- (id<Coordinate>)coordinateWithOffset:(CGVector)offset;
- (void)tap;
- (void)pressForDuration:(NSTimeInterval)duration;
- (void)pressForDuration:(NSTimeInterval)duration thenDragToCoordinate:(id<Coordinate>)other
            withVelocity:(CGFloat)velocity thenHoldForDuration:(NSTimeInterval)hold;
@end
@protocol Picture <NSObject>
@property(readonly) id image;
@end
@protocol Adjustable <NSObject>
- (id<Adjustable>)elementBoundByIndex:(NSUInteger)index;
- (void)adjustToPickerWheelValue:(NSString *)value;
- (void)adjustToNormalizedSliderPosition:(CGFloat)position;
@end
@protocol Application
+ (instancetype)alloc;
- (id<Adjustable>)descendantsMatchingType:(NSUInteger)type;
- (instancetype)initWithBundleIdentifier:(NSString *)identifier;
- (void)activate;
@property(readonly) NSUInteger state;
- (id<Snapshot>)snapshotWithError:(NSError **)error;
- (id<Coordinate>)coordinateWithNormalizedOffset:(CGVector)offset;
- (void)typeText:(NSString *)text;
- (void)setDoesNotHandleUIInterruptions:(BOOL)value;
- (BOOL)hasUIInterruptions;
- (void)setCurrentInteractionOptions:(unsigned int)options;
- (id<Picture>)screenshot;
- (NSInteger)interfaceOrientation;
@end

// Only one command runs at a time. An invalidation can arrive on any queue.
@interface PhoneSession : NSObject
@property (atomic) BOOL invalidated;
@property (nonatomic, strong) id<DeveloperSession> session;
@property (nonatomic, strong) id observation;
@property (nonatomic, strong) dispatch_semaphore_t closed;
@property (nonatomic) BOOL reopened;
@property (nonatomic) BOOL cleanupFailed;
@end
@implementation PhoneSession
@end

static BOOL LoadImage(void) {
    // The image can appear after the app starts. Retry from the first missing file.
    static NSUInteger loaded = 0;
    NSArray *files = @[@"Library/PrivateFrameworks/XCTestSupport.framework/XCTestSupport",
                       @"usr/lib/lib_TestingInterop.dylib",
                       @"Library/PrivateFrameworks/XCTestCore.framework/XCTestCore",
                       @"Library/Frameworks/XCUIAutomation.framework/XCUIAutomation"];
    @synchronized(PhoneSession.class) {
        while (loaded < files.count) {
            NSString *path = [@"/System/Developer" stringByAppendingPathComponent:files[loaded]];
            if (!dlopen(path.fileSystemRepresentation, RTLD_NOW | RTLD_GLOBAL)) return NO;
            loaded++;
        }
    }
    return YES;
}

@protocol TestConfiguration <NSObject>
+ (id<TestConfiguration>)activeTestConfiguration;
+ (void)setActiveTestConfiguration:(id<TestConfiguration>)configuration;
@property BOOL initializeForUITesting;
@end

// XCUIApplication throws in a process with no active UI testing configuration.
// Xcode's test runner normally provides one. Morse has no runner.
static BOOL Configure(Class<TestConfiguration> cls) {
    if (![cls respondsToSelector:@selector(activeTestConfiguration)]
        || ![cls respondsToSelector:@selector(setActiveTestConfiguration:)]
        || ![(Class)cls instancesRespondToSelector:@selector(setInitializeForUITesting:)]) return NO;
    if ([cls activeTestConfiguration].initializeForUITesting) return YES;
    id<TestConfiguration> configuration = [(Class)cls new];
    [configuration setInitializeForUITesting:YES];
    [cls setActiveTestConfiguration:configuration];
    return [cls activeTestConfiguration].initializeForUITesting;
}

// XCTest reads and taps other apps only from the main thread. Wait for each call
// off the main thread so Morse stays responsive between them.
static void OnMain(void (^work)(void)) {
    if (NSThread.isMainThread) return work();
    __block NSException *thrown = nil;
    dispatch_sync(dispatch_get_main_queue(), ^{
        @try { work(); } @catch (NSException *exception) { thrown = exception; }
    });
    if (thrown) @throw thrown;
}

static PhoneSession *Observe(id<DeveloperSession> session) {
    PhoneSession *state = [PhoneSession new];
    state.session = session;
    if ([session respondsToSelector:@selector(registerInvalidationHandler:)]) {
        dispatch_semaphore_t closed = dispatch_semaphore_create(0);
        state.closed = closed;
        __weak PhoneSession *weakState = state;
        state.observation = [session registerInvalidationHandler:^{
            weakState.invalidated = YES;
            dispatch_semaphore_signal(closed);
        }];
    }
    return state;
}

static PhoneSession *Connect(Class<DeveloperSession> cls, PhoneResult *failure) {
    static PhoneSession *current;
    if (current.cleanupFailed && !current.invalidated) {
        *failure = PhoneResultCleanupFailed;
        return nil;
    }
    if (current.session && !current.invalidated) return current;
    *failure = PhoneResultSessionUnavailable;
    id<DeveloperSession> session = nil;
    // The shared promise can keep returning a closed session. Never enable that session again.
    if (!current && [cls respondsToSelector:@selector(sharedSessionPromiseAndImplicitlyInitiateSession:)]) {
        id<SessionPromise> promise = [cls sharedSessionPromiseAndImplicitlyInitiateSession:YES];
        if (promise && [promise respondsToSelector:@selector(promiseFulfilled)]
            && [promise respondsToSelector:@selector(value)]) {
            for (int i = 0; i < 300 && !promise.promiseFulfilled; i++) [NSThread sleepForTimeInterval:0.01];
            if (promise.promiseFulfilled) {
                if ([promise respondsToSelector:@selector(error)] && promise.error) return nil;
                session = promise.value;
            } else {
                *failure = PhoneResultSessionTimeout;
            }
        }
    }
    BOOL reopened = !session;
    if (reopened) {
        if (![cls respondsToSelector:@selector(connectionForInitiatingSharedSession)]
            || ![cls respondsToSelector:@selector(sessionWithConnection:completion:)]) return nil;
        id connection = [cls connectionForInitiatingSharedSession];
        if (!connection) return nil;
        dispatch_semaphore_t opened = dispatch_semaphore_create(0);
        __block id result = nil;
        [cls sessionWithConnection:connection completion:^(id value, NSError *error) {
            if (!error) result = value;
            dispatch_semaphore_signal(opened);
        }];
        if (dispatch_semaphore_wait(opened, dispatch_time(DISPATCH_TIME_NOW, 6 * NSEC_PER_SEC))) {
            *failure = PhoneResultSessionTimeout;
            return nil;
        }
        session = result;
    }
    if (!session) return nil;
    if (![session respondsToSelector:@selector(enableAutomationModeWithError:)]
        || ([session respondsToSelector:@selector(supportsAutomationMode)] && !session.supportsAutomationMode)) {
        *failure = PhoneResultUnsupported;
        return nil;
    }
    PhoneSession *state = Observe(session);
    state.reopened = reopened;
    current = state;
    return state.invalidated ? nil : state;
}

// Some iOS versions end automation only when the client disconnects. Only use
// Morse's own connection, and wait for THIS session's invalidation callback.
static BOOL CloseLink(PhoneSession *state, id<SessionLink> link, int64_t timeout) {
    if (state.invalidated) return YES;
    [link invalidate];
    dispatch_semaphore_wait(state.closed, dispatch_time(DISPATCH_TIME_NOW, timeout));
    return state.invalidated;
}

// Establish a way to stop before asking iOS for permission to start.
static BOOL (^Shutdown(PhoneSession *state))(void) {
    id<DeveloperSession> session = state.session;
    if ([session respondsToSelector:@selector(disableAutomationModeWithError:)]) {
        return ^BOOL { return [session disableAutomationModeWithError:NULL]; };
    }
    if (state.observation && state.closed && [session respondsToSelector:@selector(connection)]) {
        id<SessionLink> link = session.connection;
        if ([link respondsToSelector:@selector(invalidate)]) {
            return ^BOOL { return CloseLink(state, link, 2 * NSEC_PER_SEC); };
        }
    }
    if (![session respondsToSelector:@selector(daemonProxy)]) return nil;
    id<SessionProxy> proxy = session.daemonProxy;
    NSMethodSignature *signature = [(NSObject *)proxy methodSignatureForSelector:@selector(_XCT_disableAutomationModeWithReply:)];
    if (signature.numberOfArguments != 3 || strcmp(signature.methodReturnType, "v")
        || strcmp([signature getArgumentTypeAtIndex:2], "@?")) return nil;
    return ^BOOL {
        dispatch_semaphore_t reply = dispatch_semaphore_create(0);
        [proxy _XCT_disableAutomationModeWithReply:^{ dispatch_semaphore_signal(reply); }];
        return dispatch_semaphore_wait(reply, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC)) == 0;
    };
}

// The testing service can keep an app running while another is in front. Ask it to keep Morse.
static BOOL StayAwake(id<DeveloperSession> session) {
    if (![session respondsToSelector:@selector(daemonProxy)]) return NO;
    id<SessionProxy> proxy = session.daemonProxy;
    NSMethodSignature *signature =
        [(NSObject *)proxy methodSignatureForSelector:@selector(_XCT_requestBackgroundAssertionForPID:reply:)];
    if (signature.numberOfArguments != 4 || strcmp([signature getArgumentTypeAtIndex:2], "i")
        || strcmp([signature getArgumentTypeAtIndex:3], "@?")) return NO;
    dispatch_semaphore_t reply = dispatch_semaphore_create(0);
    __block BOOL granted = NO;
    [proxy _XCT_requestBackgroundAssertionForPID:getpid() reply:^(BOOL value) {
        granted = value;
        dispatch_semaphore_signal(reply);
    }];
    return !dispatch_semaphore_wait(reply, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC)) && granted;
}

// After each touch, XCTest waits for the app to confirm it, for five seconds in the apps tried here.
// Morse looks until the screen settles instead. Main thread only, where the touches are made.
static void Hurry(id<DeveloperSession> session) {
    SEL setter = @selector(setImplicitEventConfirmationIntervalForCurrentContext:);
    NSMethodSignature *signature = [(NSObject *)session methodSignatureForSelector:setter];
    if (signature.numberOfArguments != 3 || strcmp([signature getArgumentTypeAtIndex:2], "d")) return;
    [session setImplicitEventConfirmationIntervalForCurrentContext:0.2];
}

// After closing its connection, XCTest can keep the first session in both
// +sharedSession and the local device. Replace both inside Morse for one command,
// then put the lookup back. Preserve iOS's consent flow on the new session.
@protocol TestDevice <NSObject>
+ (instancetype)alloc;
- (instancetype)initLocalDeviceWithPlatform:(NSInteger)platform;
+ (void)setLocalDevice:(id)device;
@end

static PhoneSession *activeReplacement;

static id ReplacementSession(Class cls, SEL selector) {
    @synchronized(PhoneSession.class) {
        return activeReplacement.session;
    }
}

// Returns how to undo it, or nil if nothing was replaced.
static void (^Replace(Class sessionClass, Class<TestDevice> deviceClass, PhoneSession *state))(void) {
    SEL getter = NSSelectorFromString(@"sharedSession");
    Method method = class_getClassMethod(sessionClass, getter);
    SEL initDevice = @selector(initLocalDeviceWithPlatform:);
    NSMethodSignature *initializer = [(Class)deviceClass instanceMethodSignatureForSelector:initDevice];
    NSMethodSignature *setter = [(id)deviceClass methodSignatureForSelector:@selector(setLocalDevice:)];
    NSMethodSignature *reader = [(id)sessionClass methodSignatureForSelector:getter];
    if (!method || reader.numberOfArguments != 2 || reader.methodReturnType[0] != '@'
        || initializer.numberOfArguments != 3 || initializer.methodReturnType[0] != '@'
        || !strchr("qQiI", [initializer getArgumentTypeAtIndex:2][0])
        || setter.numberOfArguments != 3 || setter.methodReturnType[0] != 'v'
        || [setter getArgumentTypeAtIndex:2][0] != '@') return nil;
    @synchronized(PhoneSession.class) {
        if (activeReplacement) return nil;
        activeReplacement = state;
    }
    IMP original = method_setImplementation(method, (IMP)ReplacementSession);
    void (^restore)(void) = ^{
        method_setImplementation(method, original);
        @synchronized(PhoneSession.class) { activeReplacement = nil; }
    };
    @try {
        // XCTest's iOS platform identifier is 2. Rebuild the device's
        // accessibility client before issuing any UI queries.
        id fresh = [[deviceClass alloc] initLocalDeviceWithPlatform:2];
        if (fresh && !state.invalidated) {
            [deviceClass setLocalDevice:fresh];
            return restore;
        }
    } @catch (NSException *exception) {}
    restore();
    return nil;
}

@interface PhoneItem ()
@property (nonatomic) BOOL enabled, selected, focused;
@property (nonatomic) NSInteger parent;
@property (nonatomic, copy) NSString *value;
@property (nonatomic) CGRect frame;
@end
@implementation PhoneItem
- (instancetype)initWithType:(NSUInteger)type label:(NSString *)label hint:(NSString *)hint
                  identifier:(NSString *)identifier frame:(CGRect)frame {
    if ((self = [super init])) {
        _type = type;
        _label = [label copy];
        _identifier = [identifier copy];
        _frame = frame;
        _hint = [hint copy];
        _value = @"";
        _enabled = YES;
        _parent = -1;
    }
    return self;
}
@end

static NSString *Text(id value) {
    return [value isKindOfClass:NSString.class] ? value : [value isKindOfClass:NSNumber.class] ? [value stringValue] : @"";
}

// XCUIElementType values. Nothing else in the driver depends on what an element is.
enum {
    ElementWindow = 4, ElementKeyboard = 19, ElementSlider = 33, ElementWheel = 39, ElementSwitch = 40, ElementToggle = 41,
    ElementIcon = 44, ElementSearchField = 45, ElementTextField = 49, ElementSecureField = 50
};

static void Flatten(id<Snapshot> element, NSInteger parent, NSMutableArray<PhoneItem *> *items, NSMutableArray *elements) {
    if (items.count >= 5000) return;
    NSUInteger type = element.elementType;
    PhoneItem *item = [[PhoneItem alloc] initWithType:type label:Text(element.label)
                                                 hint:Text(element.placeholderValue)
                                           identifier:Text(element.identifier) frame:element.frame];
    // Never read what's in a password field.
    item.value = type == ElementSecureField ? @"" : Text(element.value);
    item.enabled = element.isEnabled;
    item.selected = element.isSelected;
    item.focused = [element respondsToSelector:@selector(hasKeyboardFocus)]
        && ((id<KeyboardFocus>)element).hasKeyboardFocus;
    item.parent = parent;
    NSInteger index = items.count;
    [items addObject:item];
    [elements addObject:element];
    for (id<Snapshot> child in element.children) Flatten(child, index, items, elements);
}

// On its side, an app can still give its upright size. Its window has the size everything in it goes by.
static void Straighten(NSArray<PhoneItem *> *items) {
    CGSize size = items[0].frame.size;
    if (size.width == size.height) return;
    for (PhoneItem *item in items) {
        if (item.type != ElementWindow || item.parent != 0 || !CGPointEqualToPoint(item.frame.origin, CGPointZero)) continue;
        if (CGSizeEqualToSize(item.frame.size, size)) return;
        if (!CGSizeEqualToSize(item.frame.size, CGSizeMake(size.height, size.width))) continue;
        items[0].frame = item.frame;
        return;
    }
}

// A switch can stretch across its row, and only the switch itself takes the tap.
static BOOL Stretched(PhoneItem *item) {
    return (item.type == ElementSwitch || item.type == ElementToggle) && item.frame.size.width > 100;
}

static CGFloat Distance(PhoneItem *a, PhoneItem *b) {
    return hypot(CGRectGetMidX(a.frame) - CGRectGetMidX(b.frame), CGRectGetMidY(a.frame) - CGRectGetMidY(b.frame));
}

static BOOL Same(PhoneItem *a, PhoneItem *b) {
    if (a.type != b.type || ![a.label isEqualToString:b.label] || ![a.hint isEqualToString:b.hint]
        || ![a.identifier isEqualToString:b.identifier]) return NO;
    // Without a name there's nothing but its place to know it by.
    return a.label.length || a.hint.length || a.identifier.length || Distance(a, b) <= 4;
}

// A folding iPhone has two screens, and XCTest calls the cover the main one even when it's open. It aims every
// touch and picture by the screen number on a snapshot. An app's own has none, so they would go to the cover.
@protocol Screen <NSObject>
+ (NSArray<id<Screen>> *)screens;
@property(readonly) CGRect bounds;
@property(readonly) long long displayID;
@end

static long long aimed;
static NSArray<id<Screen>> *screensHere;

// Which screen Morse aimed at and touched, for the folded Duo going dark. Only screen numbers, sizes,
// window counts and timings: never an app, text or place on screen.
static NSMutableArray<NSString *> *screenNotes, *searchNotes;  // Tests only.
static NSMutableDictionary<NSString *, NSString *> *lastAims;
static void NoteScreens(NSString *line) {
    static os_log_t log;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ log = os_log_create("fyi.savi.morse.phone", "screens"); });
    os_log(log, "%{public}@", line);
    [screenNotes addObject:line];
}
static NSString *ScreenLabel(long long screen) {
    return screen ? [NSString stringWithFormat:@"screen %lld", screen] : @"XCTest's screen";
}

// Which of Apple's apps showed what while Morse waited for iOS's search, to learn where "Search or Ask" lives.
// Stays on the phone. Never another app's name, or what's typed in a field.
static void NoteSearch(NSString *line) {
    static os_log_t log;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ log = os_log_create("fyi.savi.morse.phone", "search"); });
    os_log(log, "%{public}@", line);
    [searchNotes addObject:line];
}
static long long (*written)(id, SEL);
static long long ScreenNumber(id snapshot, SEL selector) { return aimed ?: written(snapshot, selector); }

// Bounds are in pixels, at two to four for each of the app's points.
static BOOL Fills(CGSize app, CGSize screen) {
    for (int scale = 1; scale <= 4; scale++) {
        if (fabs(MIN(screen.width, screen.height) / scale - MIN(app.width, app.height)) < 2
            && fabs(MAX(screen.width, screen.height) / scale - MAX(app.width, app.height)) < 2) return YES;
    }
    return NO;
}

// SpringBoard can report the cover's size even when the phone is open. Count full-screen
// windows before trusting the app frame. Reconsider on every read, including folds mid-session.
static void Aim(NSArray<PhoneItem *> *items, NSArray *elements, NSString *app) {
    aimed = 0;
    if (!screensHere) {
        Class<Screen> cls = NSClassFromString(@"XCUIScreen");
        screensHere = ([cls respondsToSelector:@selector(screens)] ? [cls screens] : nil) ?: @[];
    }
    SEL number = @selector(displayID);
    Method method = class_getInstanceMethod([elements[0] class], number);
    if (screensHere.count < 2 || !method || !strchr("qQ", method_getTypeEncoding(method)[0])) return;

    // While aimed is zero the original display IDs are visible, even on subsequent reads.
    long long found = 0;
    NSUInteger most = 0;
    CGRect whole = items[0].frame;
    NSMutableArray<NSString *> *seen = [NSMutableArray new];
    for (id<Screen> screen in screensHere) {
        NSUInteger count = 0;
        CGRect filled = CGRectZero;
        for (PhoneItem *item in items) {
            if (item.parent != 0 || item.type != ElementWindow || !CGPointEqualToPoint(item.frame.origin, CGPointZero)
                || !Fills(item.frame.size, screen.bounds.size)) continue;
            if (count == 0) filled = item.frame;
            count++;
        }
        CGSize size = screen.bounds.size;
        [seen addObject:[NSString stringWithFormat:@"%lld (%.0f×%.0f): %lu", screen.displayID, size.width, size.height,
                                                   (unsigned long)count]];
        if (count > most) {
            most = count;
            found = screen.displayID;
            whole = filled;
        } else if (count == most) {
            found = 0;
        }
    }
    NSString *by = @"the most full-screen windows";
    if (!found) {
        by = @"the app's size";
        whole = items[0].frame;
        for (id<Screen> screen in screensHere) {
            if (Fills(whole.size, screen.bounds.size)) found = screen.displayID;
        }
    }
    if (!found) {
        by = @"a window's own screen";
        for (id<Screen> element in elements) {
            if ([element respondsToSelector:number] && (found = element.displayID)) break;
        }
    }
    NSString *aim = [NSString stringWithFormat:@"%@; full-screen windows on each screen: %@",
        found ? [NSString stringWithFormat:@"aimed at screen %lld by %@", found, by] : @"left the screen to XCTest",
        [seen componentsJoinedByString:@", "]];
    // Morse moves between apps, especially while waiting for search. Note each app's choice when it changes.
    lastAims = lastAims ?: [NSMutableDictionary new];
    if (![aim isEqualToString:lastAims[app ?: @""]]) NoteScreens(aim);
    lastAims[app ?: @""] = aim;
    if (!found) return;
    items[0].frame = whole;

    // The other display's duplicate icons and fields can come first. Preserve indices for hit testing.
    NSMutableIndexSet *elsewhere = [NSMutableIndexSet new];
    for (NSUInteger i = 1; i < items.count; i++) {
        PhoneItem *item = items[i];
        id<Screen> element = elements[i];
        BOOL window = item.parent == 0 && item.type == ElementWindow;
        long long own = window && [element respondsToSelector:number] ? element.displayID : 0;
        if (![elsewhere containsIndex:item.parent] && (!own || own == found)) continue;
        [elsewhere addIndex:i];
        item.frame = CGRectZero;
        item.focused = NO;
    }
    if (!written) written = (long long (*)(id, SEL))method_setImplementation(method, (IMP)ScreenNumber);
    aimed = found;
}

// The same control on a newer screen: same kind and name, nearest to where it was.
static PhoneItem *Find(PhoneItem *wanted, NSArray<PhoneItem *> *items) {
    PhoneItem *best = nil;
    for (PhoneItem *item in items) {
        if (!Same(item, wanted)) continue;
        // A hidden copy on the other display has no frame. Keep it only if there's no visible match.
        if (!best || (CGRectIsEmpty(best.frame) != CGRectIsEmpty(item.frame)
            ? !CGRectIsEmpty(item.frame) : Distance(item, wanted) < Distance(best, wanted))) best = item;
    }
    return best.enabled ? best : nil;
}

static id<HitTester> Interface(void) {
    Class<HitTester> device = NSClassFromString(@"XCUIDevice");
    if (![device respondsToSelector:@selector(sharedDevice)]) return nil;
    id<HitTester> shared = [device sharedDevice];
    return [shared respondsToSelector:@selector(accessibilityInterface)] ? shared.accessibilityInterface : nil;
}

// Apps in front, newest first, without Morse. iOS still lists the last app for a second or two
// after another opens. Empty when it can't say.
static NSArray<NSString *> *InFront(void) {
    id<HitTester> interface = Interface();
    if (![interface respondsToSelector:@selector(activeForegroundApplications)]) return @[];
    NSMutableArray *found = [NSMutableArray new];
    for (id<FrontApp> app in [interface activeForegroundApplications]) {
        NSString *name = [app respondsToSelector:@selector(bundleID)] ? Text(app.bundleID) : @"";
        if (name.length && ![name isEqualToString:NSBundle.mainBundle.bundleIdentifier ?: @""]) [found addObject:name];
    }
    return found;
}

static NSString *const HomeScreen = @"com.apple.springboard", *const Search = @"com.apple.Spotlight";

// Whether a tap here reaches this element and nothing in front of it.
static BOOL Reaches(id<HitTested> element, id<HitTested> root, CGPoint point) {
    id<HitTester> interface = Interface();
    if (![interface respondsToSelector:@selector(hitTestElement:withPoint:error:)]
        || ![element respondsToSelector:@selector(accessibilityElement)] || !element.accessibilityElement) return NO;
    return [element.accessibilityElement isEqual:[interface hitTestElement:root.accessibilityElement withPoint:point error:NULL]];
}

static PhoneItem *Keyboard(NSArray<PhoneItem *> *items) {
    for (PhoneItem *item in items) if (item.type == ElementKeyboard && item.frame.size.height > 1) return item;
    return nil;
}

// iOS's own search box: a focused one in Spotlight, or one that carries Spotlight's name in another of Apple's apps.
// Never just any focused field, which could be another app's.
static NSString *const SearchBoxName = @"SpotlightSearchField";
static PhoneItem *SearchBox(NSArray<PhoneItem *> *items, NSString *host) {
    BOOL apple = [host hasPrefix:@"com.apple."];
    for (PhoneItem *field in items) {
        if (!field.focused || !field.enabled || CGRectIsEmpty(field.frame)
            || (field.type != ElementSearchField && field.type != ElementTextField)) continue;
        if ([host isEqualToString:Search] || (apple && [field.identifier isEqualToString:SearchBoxName])) return field;
    }
    return nil;
}

// Wallet and Passwords, as in PhoneApp.offLimits. Never read, even to look for search.
static BOOL Readable(NSString *host) {
    return [host hasPrefix:@"com.apple."] && ![@[@"com.apple.Passbook", @"com.apple.Passwords"] containsObject:host];
}

// What an Apple app's focused field is, never what's typed in it. Its placeholder only if it's search.
static NSString *Described(NSArray<PhoneItem *> *items, NSString *host) {
    PhoneItem *focused = nil;
    for (PhoneItem *item in items) {
        if (item.focused && (!focused || item.type == ElementSearchField || item.type == ElementTextField)) focused = item;
    }
    if (!focused) return [host stringByAppendingString:@" in front, nothing focused"];
    BOOL search = [host isEqualToString:Search] || focused.type == ElementSearchField
        || [focused.identifier isEqualToString:SearchBoxName];
    return [NSString stringWithFormat:@"%@ in front, focused: type %lu named “%@”%@", host, (unsigned long)focused.type,
            focused.identifier, search ? [NSString stringWithFormat:@", showing “%@”", focused.hint] : @""];
}

@interface PhoneDriver ()
// Half seconds to wait for a prompt to go, and seconds for a slow app to open.
@property (nonatomic) int patience;
@property (atomic) BOOL cancelled;
@end
@implementation PhoneDriver {
    Class<Application> _appClass;
    PhoneSession *_state;
    BOOL (^_shutdown)(void);
    void (^_restore)(void);
    id<Application> _app;
    // What _read last saw, in the same order as its items.
    NSArray *_elements;
    NSArray<PhoneItem *> *_items;
    BOOL _touched;
    NSDate *_lastTap;
    // Another app that stays in front with this one, like the other half of a split screen.
    NSString *_beside;
    // The app showing iOS's search, once its box is ready.
    NSString *_searcher;
    // The latest touch's screen, and when it began.
    long long _touchedScreen;
    NSTimeInterval _touchedAt;
}

- (instancetype)init {
    if ((self = [super init])) _patience = 16;
    return self;
}

+ (BOOL)imageReady {
    // Loading XCTest is only worth it for a command, so look first. If iOS won't say, loading tells.
    return access("/System/Developer/Library/Frameworks/XCUIAutomation.framework/XCUIAutomation", R_OK) == 0 || LoadImage();
}

- (void)cancel { self.cancelled = YES; }

- (BOOL)launch:(NSString *)bundleID { return OpenPhoneApp(bundleID); }

- (void)note:(NSString *)problem { _problem = [problem copy]; }

- (PhoneResult)start {
    @try {
        if (self.cancelled) return PhoneResultLeft;
        if (!_state) {
            if (!LoadImage()) return PhoneResultImageUnavailable;
            Class sessionClass = NSClassFromString(@"XCTRunnerDaemonSession");
            _appClass = NSClassFromString(@"XCUIApplication");
            if (!sessionClass || !_appClass) return PhoneResultUnsupported;
            if (!Configure(NSClassFromString(@"XCTestConfiguration"))) return PhoneResultUnsupported;
            PhoneResult failure;
            _state = Connect(sessionClass, &failure);
            if (!_state) return failure;
            if (_state.reopened) {
                _restore = Replace(sessionClass, NSClassFromString(@"XCUIDevice"), _state);
                if (!_restore) return PhoneResultReopenFailed;
            }
        }
        if (self.cancelled) return [self giveUp:PhoneResultLeft];
        BOOL (^shutdown)(void) = Shutdown(_state);
        if (!shutdown) return [self giveUp:PhoneResultNoCleanup];
        NSError *error = nil;
        if (_state.invalidated) return [self giveUp:PhoneResultSessionUnavailable];
        // Once asked, always turn it off, even if iOS throws part way.
        _shutdown = shutdown;
        if (![_state.session enableAutomationModeWithError:&error]) {
            _shutdown = nil;
            [self note:error.localizedDescription];
            return [self giveUp:PhoneResultDenied];
        }
        _staysAwake = StayAwake(_state.session);
        NoteScreens(_staysAwake ? @"automation on, kept running in the background" : @"automation on");
        OnMain(^{ Hurry(self->_state.session); });
        return PhoneResultDone;
    } @catch (NSException *exception) {
        [self note:exception.reason];
        return [self stop] == PhoneResultCleanupFailed ? PhoneResultCleanupFailed : PhoneResultSessionUnavailable;
    }
}

- (PhoneResult)giveUp:(PhoneResult)result {
    if (_restore) _restore();
    _restore = nil;
    return result;
}

- (PhoneResult)stop {
    BOOL (^shutdown)(void) = _shutdown;
    _shutdown = nil;
    _app = nil;
    OnMain(^{ aimed = 0; screensHere = nil; lastAims = nil; });
    BOOL stopped = !shutdown;
    @try {
        if (shutdown) stopped = shutdown();
    } @catch (NSException *exception) { [self note:exception.reason]; }
    if (!stopped) _state.cleanupFailed = YES;
    if (shutdown) NoteScreens(stopped ? @"automation off" : @"automation still on: turning it off failed");
    return [self giveUp:stopped ? PhoneResultDone : PhoneResultCleanupFailed];
}

// One thing at a time on the main thread. `_touched` says whether an exception could have
// come after a touch landed.
- (PhoneResult)once:(PhoneResult (^)(void))work {
    if (self.cancelled) return PhoneResultLeft;
    if (!_shutdown || _state.invalidated) return PhoneResultSessionUnavailable;
    __block PhoneResult result = PhoneResultUnreadable;
    _problem = nil;
    _touched = NO;
    @try {
        OnMain(^{ @autoreleasepool { result = self.cancelled ? PhoneResultLeft : work(); } });
        if (_touched) _lastTap = nil;
    } @catch (NSException *exception) {
        [self note:exception.reason];
        if (_touched) {
            _lastTap = nil;
            [self noteTouch:YES];
        }
        return _touched ? PhoneResultUncertain : PhoneResultUnreadable;
    }
    if (_touched) [self noteTouch:NO];
    return result;
}

// Main thread only, right before each touch or key press. If XCTest never returns, this is the last line.
- (void)willTouch {
    _touched = YES;
    _touchedScreen = aimed;
    _touchedAt = NSProcessInfo.processInfo.systemUptime;
    NoteScreens([NSString stringWithFormat:@"touching %@ %@", ScreenLabel(aimed), self.where]);
}

- (NSString *)where { return [_bundleID isEqual:HomeScreen] ? @"on the Home Screen" : @"in an app"; }

- (void)noteTouch:(BOOL)failed {
    NoteScreens([NSString stringWithFormat:@"%@ %@ %@ in %.0f ms", failed ? @"failed touching" : @"touched",
                 ScreenLabel(_touchedScreen), self.where, (NSProcessInfo.processInfo.systemUptime - _touchedAt) * 1000]);
}

// A banner goes away by itself, and the user may answer a prompt. Give both a moment.
// Nothing has been touched when work reports a prompt, so it's safe to run again.
- (PhoneResult)act:(PhoneResult (^)(void))work {
    PhoneResult result = [self once:work];
    for (int i = 0; i < self.patience && result == PhoneResultPrompt; i++) {
        [NSThread sleepForTimeInterval:0.5];
        result = [self once:work];
    }
    return result;
}

// XCUIApplicationStateRunningForeground.
- (BOOL)inFront { return _app.state == 4; }

- (BOOL)waitForFront:(NSTimeInterval)seconds {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:seconds];
    __block BOOL front = NO;
    do {
        if ([self act:^PhoneResult { front = self.inFront; return PhoneResultDone; }] != PhoneResultDone) return NO;
        if (front) return YES;
        [NSThread sleepForTimeInterval:0.05];
    } while (limit.timeIntervalSinceNow > 0);
    return NO;
}

// XCTest waits for an app to go quiet around every touch, for minutes if the touch opened another app.
// Morse looks until the screen settles instead. 1 and 2 skip the waits before and after.
- (id<Application>)app:(NSString *)bundleID {
    id<Application> app = [[_appClass alloc] initWithBundleIdentifier:bundleID];
    if ([(id)app respondsToSelector:@selector(setCurrentInteractionOptions:)]) [app setCurrentInteractionOptions:3];
    return app;
}

// Whether iOS is asking something on top of the app. Finding out waits for every app in front to go
// quiet too, and a page that keeps moving never does.
- (BOOL)prompted {
    for (NSString *name in InFront()) if (![name isEqualToString:_bundleID]) [self app:name];
    return _app.hasUIInterruptions;
}

// Main thread only. Doesn't open it.
- (PhoneResult)use:(NSString *)bundleID {
    id<Application> app = [self app:bundleID];
    // Left alone, XCTest taps a button on any permission prompt that's in its way.
    if (![(id)app respondsToSelector:@selector(setDoesNotHandleUIInterruptions:)]
        || ![(id)app respondsToSelector:@selector(hasUIInterruptions)]) return PhoneResultUnsupported;
    [app setDoesNotHandleUIInterruptions:YES];
    _app = app;
    _bundleID = [bundleID copy];
    _lastTap = nil;
    _beside = nil;
    return PhoneResultDone;
}

- (NSArray<NSString *> *)front {
    __block NSArray *apps = @[];
    [self act:^PhoneResult {
        apps = InFront();
        // The list can also take a moment to show the app Morse just opened.
        if (self->_bundleID && self.inFront && ![apps containsObject:self->_bundleID]) {
            apps = [apps arrayByAddingObject:self->_bundleID];
        }
        return PhoneResultDone;
    }];
    return apps;
}

// A recent tap may have opened another app. Ask before reading it, since the user could have switched.
// iOS can take many seconds to answer while an app opens, so count from when this look began.
- (PhoneResult)followSince:(NSDate *)began {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:2.5];
    for (int waits = 0;;) {
        NSArray<NSString *> *apps = self.front;
        NSString *first = apps.firstObject;
        if (!first || [first isEqualToString:_bundleID]) return PhoneResultDone;
        if ([apps containsObject:_bundleID]) {
            if ([first isEqualToString:_beside]) return PhoneResultDone;
            if (limit.timeIntervalSinceNow > 0) {
                [NSThread sleepForTimeInterval:0.1];
                continue;
            }
            _beside = first;
            return PhoneResultDone;
        }
        __block BOOL prompt = NO;
        [self once:^PhoneResult { prompt = self.prompted; return PhoneResultDone; }];
        if (prompt) {
            if (waits++ >= self.patience) return PhoneResultPrompt;
            [NSThread sleepForTimeInterval:0.5];
            continue;
        }
        if (!_lastTap || [began timeIntervalSinceDate:_lastTap] > 8 || [first isEqualToString:HomeScreen]
            || [first isEqualToString:Search]) return PhoneResultLeft;
        PhoneResult result = [self act:^PhoneResult { return [self use:first]; }];
        return result == PhoneResultDone ? PhoneResultChangedApp : result;
    }
}

// SpringBoard taps can miss on a rotated Duo. Use Spotlight's swipe instead of risking a different icon.
- (BOOL)rotatedHome:(PhoneItem *)root {
    if (!aimed || ![_bundleID isEqual:HomeScreen]) return NO;
    if (root.frame.size.width > root.frame.size.height) return YES;
    return [(id)_app respondsToSelector:@selector(interfaceOrientation)] && _app.interfaceOrientation > 1;
}

// Only an icon with exactly this name is the app.
- (PhoneResult)tapIcon:(NSString *)name within:(NSTimeInterval)seconds {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:seconds];
    // Icons slide in, and search results fill in while it types. Looking can take a while too.
    for (int tries = 1;; tries++) {
        PhoneResult result = [self tapIcon:name];
        if (result != PhoneResultMissing) return result;
        if (tries >= 3 && limit.timeIntervalSinceNow < 0) return PhoneResultMissing;
        [NSThread sleepForTimeInterval:0.3];
    }
}

- (PhoneResult)tapIcon:(NSString *)name {
    return [self act:^PhoneResult {
        PhoneResult clear = self.clear;
        if (clear != PhoneResultDone) return clear;
        NSArray<PhoneItem *> *items = [self read];
        if (!items) return PhoneResultUnreadable;
        if ([self rotatedHome:items[0]]) return PhoneResultHidden;
        for (PhoneItem *item in items) {
            // Icons on other pages have no size. XCTest says none of them can be touched, so go by where it is.
            CGPoint at = CGPointMake(CGRectGetMidX(item.frame), CGRectGetMidY(item.frame));
            if (item.type != ElementIcon || !item.enabled || item.frame.size.width <= 1 || item.frame.size.height <= 1
                || !CGRectContainsPoint(items[0].frame, at)
                || CGRectContainsPoint(Keyboard(items).frame, at)
                || [item.label compare:name options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch]) continue;
            [self willTouch];
            [[self point:at in:items[0]] tap];
            return PhoneResultDone;
        }
        return PhoneResultMissing;
    }];
}

- (PhoneResult)find:(NSString *)name {
    _stage = @"going to the Home Screen";
    PhoneResult result = [self open:HomeScreen];
    if (result != PhoneResultDone) return result;
    // Activating SpringBoard doesn't always dismiss an existing search.
    _searcher = nil;
    NSArray<NSString *> *showing = self.front;
    BOOL searching = [showing containsObject:Search];
    // Search may still be open, unlisted or in another of Apple's apps. Don't tap the Home Screen through it.
    if (!searching) {
        NSMutableOrderedSet<NSString *> *others = [NSMutableOrderedSet orderedSetWithArray:showing];
        [others removeObject:HomeScreen];
        [others addObject:Search];
        PhoneResult probe = [self probeSearch:others.array seen:nil];
        if (probe == PhoneResultMissing) probe = [self act:^PhoneResult { return [self use:HomeScreen]; }];
        else searching = probe == PhoneResultDone;
        if (probe != PhoneResultDone) return probe;
    }
    if (!searching) result = [self tapIcon:name within:self.patience / 12.0];
    if (searching || result == PhoneResultMissing || result == PhoneResultHidden) {
        result = [self search:name alreadyOpen:searching];
    }
    if (result != PhoneResultDone) return result;
    _stage = @"waiting after tapping its icon";
    // Some apps stay black for several seconds first.
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:self.patience];
    while (limit.timeIntervalSinceNow > 0) {
        if (self.cancelled) return PhoneResultLeft;
        NSString *opened = self.front.firstObject;
        if (opened && ![@[HomeScreen, Search, _searcher ?: Search] containsObject:opened]) {
            result = [self act:^PhoneResult { return [self use:opened]; }];
            return result != PhoneResultDone ? result : [self waitForFront:self.patience / 2.0] ? PhoneResultDone : PhoneResultLaunchFailed;
        }
        [NSThread sleepForTimeInterval:0.1];
    }
    return PhoneResultLaunchFailed;
}

- (PhoneResult)tapSearch {
    return [self act:^PhoneResult {
        PhoneResult clear = self.clear;
        if (clear != PhoneResultDone) return clear;
        NSArray<PhoneItem *> *items = [self read];
        if (!items) return PhoneResultUnreadable;
        if ([self rotatedHome:items[0]]) return PhoneResultMissing;
        for (PhoneItem *item in items) {
            if (![item.identifier isEqual:@"spotlight-search-button"] && ![item.identifier isEqual:@"spotlight-pill"]) continue;
            CGPoint at = CGPointMake(CGRectGetMidX(item.frame), CGRectGetMidY(item.frame));
            if (!item.enabled || item.frame.size.width <= 1 || item.frame.size.height <= 1
                || !CGRectContainsPoint(items[0].frame, at)) continue;
            [self willTouch];
            [[self point:at in:items[0]] tap];
            return PhoneResultDone;
        }
        return PhoneResultMissing;
    }];
}

// Whether one of these apps shows iOS's search box, ready to type in. Done with _searcher set, or Missing.
// Only Apple's apps are read: another app's screen is never looked at without asking.
- (PhoneResult)probeSearch:(NSArray<NSString *> *)hosts seen:(NSMutableArray<NSString *> *)seen {
    for (NSString *host in hosts) {
        if (self.cancelled) return PhoneResultLeft;
        if (!Readable(host)) {
            [seen addObject:@"another app in front, not read"];
            continue;
        }
        __block BOOL ready = NO;
        PhoneResult result = [self act:^PhoneResult {
            if ([self use:host] != PhoneResultDone) return PhoneResultUnsupported;
            if (!self.inFront) {
                [seen addObject:[host stringByAppendingString:@" not in front"]];
                return PhoneResultDone;
            }
            if (self.prompted) return PhoneResultPrompt;
            NSArray<PhoneItem *> *items = [self read];
            if (!items) return PhoneResultUnreadable;
            [seen addObject:Described(items, host)];
            ready = SearchBox(items, host) != nil;
            return PhoneResultDone;
        }];
        if (result != PhoneResultDone && result != PhoneResultUnreadable) return result;
        if (ready) {
            _searcher = host;
            return PhoneResultDone;
        }
    }
    return PhoneResultMissing;
}

// Spotlight, or on some iPhones another of Apple's apps ("Search or Ask"), never the Home Screen itself.
// iOS may not list it in front, so Spotlight is always asked. Typing before its box has the keyboard can hang XCTest.
- (PhoneResult)waitForSearch:(NSTimeInterval)seconds {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:seconds];
    NSString *lastNote = nil;
    for (;;) {
        // What iOS itself lists, without the app Morse last asked about.
        __block NSArray<NSString *> *showing = @[];
        PhoneResult listed = [self act:^PhoneResult { showing = InFront(); return PhoneResultDone; }];
        if (listed != PhoneResultDone) return listed;
        NSMutableOrderedSet<NSString *> *hosts = [NSMutableOrderedSet orderedSetWithArray:showing];
        [hosts removeObject:HomeScreen];
        [hosts addObject:Search];
        NSMutableArray<NSString *> *names = [NSMutableArray new];
        for (NSString *app in showing) [names addObject:Readable(app) ? app : @"another app"];
        NSMutableArray<NSString *> *seen = [NSMutableArray arrayWithObject:[NSString stringWithFormat:@"iOS lists in front: %@",
            names.count ? [names componentsJoinedByString:@", "] : @"nothing"]];
        PhoneResult result = [self probeSearch:hosts.array seen:seen];
        NSString *note = [seen componentsJoinedByString:@"; "];
        if (![note isEqualToString:lastNote]) NoteSearch(note);
        lastNote = note;
        if (result == PhoneResultDone) NoteSearch([@"typing in " stringByAppendingString:_searcher]);
        if (result != PhoneResultMissing) return result;
        if (limit.timeIntervalSinceNow < 0) {
            NoteSearch([NSString stringWithFormat:@"no search box after %.0f s", seconds]);
            _stage = @"waiting for iOS’s search to be ready";
            [self act:^PhoneResult { return [self use:HomeScreen]; }];
            return PhoneResultLaunchFailed;
        }
        [NSThread sleepForTimeInterval:0.1];
    }
}

// Spotlight appears before its field takes the keyboard. Typing then can hang XCTest.
// A previous query can survive reopening. Delete it once and wait for an empty field.
- (PhoneResult)enterSearch:(NSString *)name {
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:self.patience / 2.0];
    __block BOOL erased = NO;
    for (;;) {
        PhoneResult result = [self act:^PhoneResult {
            PhoneResult clear = self.clear;
            if (clear != PhoneResultDone) return clear;
            NSArray<PhoneItem *> *items = [self read];
            if (!items) return PhoneResultUnreadable;
            PhoneItem *field = SearchBox(items, self->_searcher);
            if (field) {
                if (!field.value.length || [field.value isEqual:field.hint]) {
                    [self willTouch];
                    [self->_app typeText:name];
                    return PhoneResultDone;
                }
                if (!erased) {
                    erased = YES;
                    [self willTouch];
                    [self->_app typeText:[@"" stringByPaddingToLength:MIN(field.value.length, 2000)
                                                           withString:@"\b" startingAtIndex:0]];
                }
            }
            return PhoneResultMissing;
        }];
        if (result != PhoneResultMissing) return result;
        if (limit.timeIntervalSinceNow < 0) return PhoneResultLaunchFailed;
        [NSThread sleepForTimeInterval:0.1];
    }
}

- (PhoneResult)search:(NSString *)name alreadyOpen:(BOOL)searching {
    _stage = @"opening iOS’s search";
    // Already open: wait for its box rather than touch it again.
    PhoneResult result = searching ? [self waitForSearch:self.patience / 2.0] : [self tapSearch];
    if (!searching) {
        if (result == PhoneResultDone) result = [self waitForSearch:self.patience / 4.0];
        if (result == PhoneResultMissing || result == PhoneResultLaunchFailed) {
            // The button can be disabled. On an open Duo only the right half accepts this swipe.
            result = [self drag:CGVectorMake(0.75, 0.4) to:CGVectorMake(0.75, 0.7)];
            if (result == PhoneResultDone) result = [self waitForSearch:self.patience / 2.0];
        }
    }
    if (result != PhoneResultDone) return result;
    _stage = @"waiting for iOS’s search to be ready";
    result = [self act:^PhoneResult { return [self use:self->_searcher]; }];
    if (result == PhoneResultDone) result = [self enterSearch:name];
    if (result != PhoneResultDone) return result;
    _stage = @"looking through iOS’s search";
    return [self tapIcon:name within:self.patience / 4.0];
}

- (PhoneResult)drag:(CGVector)from to:(CGVector)to {
    return [self act:^PhoneResult {
        PhoneResult clear = self.clear;
        if (clear != PhoneResultDone) return clear;
        PhoneItem *root = [self read].firstObject;
        if (!root) return PhoneResultUnreadable;
        CGRect area = root.frame;
        id<Coordinate> (^at)(CGVector) = ^(CGVector part) {
            return [self point:CGPointMake(CGRectGetMinX(area) + part.dx * area.size.width,
                                           CGRectGetMinY(area) + part.dy * area.size.height) in:root];
        };
        id<Coordinate> start = at(from), end = at(to);
        [self willTouch];
        [start pressForDuration:0.02 thenDragToCoordinate:end withVelocity:1200 thenHoldForDuration:0];
        return PhoneResultDone;
    }];
}

- (PhoneResult)open:(NSString *)bundleID {
    __block BOOL requested = NO;
    PhoneResult result = [self act:^PhoneResult {
        // The same launch as a plain "Open Notes". iOS takes it only while Morse is in front.
        requested = [self launch:bundleID];
        return [self use:bundleID];
    }];
    if (result != PhoneResultDone) return result == PhoneResultUnreadable ? PhoneResultLaunchFailed : result;
    if (requested && [self waitForFront:2]) return PhoneResultDone;
    result = [self act:^PhoneResult { [self->_app activate]; return PhoneResultDone; }];
    if (result != PhoneResultDone) return result == PhoneResultUnreadable ? PhoneResultLaunchFailed : result;
    return [self waitForFront:requested ? self.patience / 2.0 : 4] ? PhoneResultDone : PhoneResultLaunchFailed;
}

// Whether Morse may read or touch the app right now.
- (PhoneResult)clear {
    // A prompt can put the app itself behind the Home Screen's process, so ask about that first.
    if (self.prompted) return PhoneResultPrompt;
    return self.inFront ? PhoneResultDone : PhoneResultLeft;
}

// Main thread only.
- (NSArray<PhoneItem *> *)read {
    NSError *error = nil;
    id<Snapshot> root = [_app snapshotWithError:&error];
    if (!root) {
        [self note:error.localizedDescription];
        return nil;
    }
    NSMutableArray *items = [NSMutableArray new], *elements = [NSMutableArray new];
    Flatten(root, -1, items, elements);
    Straighten(items);
    Aim(items, elements, _bundleID);
    _elements = elements;
    _items = items;
    return items;
}

- (NSArray<PhoneItem *> *)look:(PhoneResult *)result {
    __block NSArray *items = nil;
    NSDate *began = NSDate.date;
    for (int tries = 1;; tries++) {
        if (self.cancelled) { *result = PhoneResultLeft; return nil; }
        *result = [self followSince:began];
        if (*result != PhoneResultDone) return nil;
        *result = [self act:^PhoneResult {
            PhoneResult clear = self.clear;
            if (clear != PhoneResultDone) return clear;
            items = [self read];
            return items ? PhoneResultDone : PhoneResultUnreadable;
        }];
        // Gone, but still listed in front. Wait for the list to say what took its place.
        if (*result != PhoneResultLeft || (tries >= 10 && began.timeIntervalSinceNow < -3)) return items;
        [NSThread sleepForTimeInterval:0.1];
    }
}

- (id)picture {
    __block id<Picture> picture = nil;
    PhoneResult result = [self act:^PhoneResult {
        PhoneResult clear = self.clear;
        if (clear != PhoneResultDone) return clear;
        NSString *at = ScreenLabel(aimed);
        NSTimeInterval began = NSProcessInfo.processInfo.systemUptime;
        NSString * (^took)(NSString *) = ^(NSString *what) {
            return [NSString stringWithFormat:@"%@ %@ in %.0f ms", what, at,
                    (NSProcessInfo.processInfo.systemUptime - began) * 1000];
        };
        NoteScreens([@"picturing " stringByAppendingString:at]);
        @try {
            picture = [(id)self->_app respondsToSelector:@selector(screenshot)] ? [self->_app screenshot] : nil;
        } @catch (NSException *exception) {
            NoteScreens(took(@"failed picturing"));
            @throw;
        }
        NoteScreens(took(picture ? @"pictured" : @"no picture from"));
        BOOL turned = aimed && [(id)self->_app respondsToSelector:@selector(interfaceOrientation)];
        self->_facing = turned ? [self->_app interfaceOrientation] : 0;
        return PhoneResultDone;
    }];
    return result == PhoneResultDone && [picture respondsToSelector:@selector(image)] ? picture.image : nil;
}

- (PhoneResult)tapPoint:(CGPoint)point {
    // A prompt can change the layout. Discard this point instead of retrying it when the prompt leaves.
    PhoneResult result = [self once:^PhoneResult {
        PhoneResult clear = self.clear;
        if (clear != PhoneResultDone) return clear;
        id<Coordinate> spot = [[self->_app coordinateWithNormalizedOffset:CGVectorMake(0, 0)]
            coordinateWithOffset:CGVectorMake(point.x, point.y)];
        [self willTouch];
        [spot tap];
        return PhoneResultDone;
    }];
    if (result == PhoneResultPrompt) return PhoneResultHidden;
    if (result == PhoneResultDone) _lastTap = NSDate.date;
    return result;
}

- (id<Coordinate>)point:(CGPoint)point in:(PhoneItem *)root {
    return [[_app coordinateWithNormalizedOffset:CGVectorMake(0, 0)]
        coordinateWithOffset:CGVectorMake(point.x - root.frame.origin.x, point.y - root.frame.origin.y)];
}

// Look again right before touching, so a screen that moved is never tapped blindly.
- (PhoneResult)tap:(PhoneItem *)item {
    PhoneResult result = [self act:^PhoneResult { return [self touch:item]; }];
    if (result == PhoneResultDone) _lastTap = NSDate.date;
    return result;
}

- (PhoneResult)touch:(PhoneItem *)item {
    return [self reach:item then:^(PhoneItem *found, CGPoint at, PhoneItem *root) {
        if (Stretched(found)) at = CGPointMake(CGRectGetMaxX(found.frame) - 34, at.y);
        [[self point:at in:root] tap];
    }];
}

- (PhoneResult)hold:(PhoneItem *)item {
    return [self act:^PhoneResult {
        return [self reach:item then:^(PhoneItem *found, CGPoint at, PhoneItem *root) {
            [[self point:at in:root] pressForDuration:1];
        }];
    }];
}

- (PhoneResult)swipe:(PhoneItem *)item left:(BOOL)left {
    return [self act:^PhoneResult {
        return [self reach:item then:^(PhoneItem *found, CGPoint at, PhoneItem *root) {
            // Enough to turn a page. Going the full width of a row can delete it.
            CGRect area = CGRectInset(root.frame, root.frame.size.width * 0.3, 0);
            id<Coordinate> near = [self point:CGPointMake(CGRectGetMinX(area), at.y) in:root];
            id<Coordinate> far = [self point:CGPointMake(CGRectGetMaxX(area), at.y) in:root];
            [(left ? far : near) pressForDuration:0.05 thenDragToCoordinate:(left ? near : far)
                                     withVelocity:900 thenHoldForDuration:0];
        }];
    }];
}

// A wheel can say "6 o'clock" and take only "6". When it refuses, XCTest's reason lists what it takes.
static void Turn(id<Adjustable> wheel, NSString *value) {
    @try { [wheel adjustToPickerWheelValue:value]; } @catch (NSException *exception) {
        NSCharacterSet *rest = NSCharacterSet.decimalDigitCharacterSet.invertedSet;
        NSString *number = [value componentsSeparatedByCharactersInSet:rest].firstObject;
        if (!number.length || [number isEqualToString:value]
            || ![exception.reason containsString:@"possible values"]) @throw;
        [wheel adjustToPickerWheelValue:number];
    }
}

// Wheels and sliders, which no single tap can set.
- (PhoneResult)set:(PhoneItem *)item to:(NSString *)value {
    return [self act:^PhoneResult {
        return [self reach:item then:^(PhoneItem *found, CGPoint at, PhoneItem *root) {
            NSUInteger index = 0;
            for (PhoneItem *other in self->_items) {
                if (other == found) break;
                if (other.type == found.type) index++;
            }
            id<Adjustable> control = [[self->_app descendantsMatchingType:found.type] elementBoundByIndex:index];
            if (found.type == ElementWheel) Turn(control, value);
            else [control adjustToNormalizedSliderPosition:MAX(0, MIN(1, value.doubleValue / 100))];
        }];
    }];
}

// Finds the item again and makes sure a touch would reach it, then runs the touch.
- (PhoneResult)reach:(PhoneItem *)item then:(void (^)(PhoneItem *found, CGPoint at, PhoneItem *root))touch {
    PhoneResult clear = self.clear;
    if (clear != PhoneResultDone) return clear;
    NSArray<PhoneItem *> *items = [self read];
    if (!items) return PhoneResultUnreadable;
    PhoneItem *found = Find(item, items);
    if (!found) return PhoneResultMissing;
    id<HitTested> element = _elements[[items indexOfObjectIdenticalTo:found]];
    if (![element respondsToSelector:@selector(hitPoint:)]) return PhoneResultUnsupported;
    NSError *error = nil;
    id<HitPoint> hit = [element hitPoint:&error];
    // Placeholders for what's on another page have no size, and iOS still calls them reachable.
    BOOL sized = found.frame.size.width > 1 && found.frame.size.height > 1, reached = hit.hittable;
    CGPoint at = reached ? hit.hitPoint : CGPointMake(CGRectGetMidX(found.frame), CGRectGetMidY(found.frame));
    // XCTest can't find a place to tap on some toolbar buttons that are plainly there.
    if (!reached) reached = Reaches(element, _elements[0], at);
    if (!sized || !reached || !CGRectContainsPoint(items[0].frame, at)
        || CGRectContainsPoint(Keyboard(items).frame, at)) {
        [self note:error.localizedDescription];
        return PhoneResultHidden;
    }
    [self willTouch];
    touch(found, at, items[0]);
    return PhoneResultDone;
}

static PhoneItem *Focused(NSArray<PhoneItem *> *items) {
    for (PhoneItem *item in items) if (item.focused) return item;
    return nil;
}

static PhoneItem *Editing(PhoneItem *item, NSArray<PhoneItem *> *items) {
    PhoneItem *field = Focused(items);
    return field && field.type != ElementSecureField && field == Find(item, items) ? field : nil;
}

static BOOL EmptyField(PhoneItem *field) {
    return !field.value.length || [field.value isEqualToString:field.hint];
}

- (PhoneResult)type:(NSString *)text into:(PhoneItem *)item replacing:(BOOL)replacing {
    if (item.type == ElementSecureField) return PhoneResultMissing;
    if (replacing && item.type != ElementSearchField && item.type != ElementTextField) return PhoneResultUnsupported;
    __block BOOL ready = NO;
    PhoneResult result = [self act:^PhoneResult {
        PhoneResult clear = self.clear;
        if (clear != PhoneResultDone) return clear;
        NSArray<PhoneItem *> *items = [self read];
        if (!items) return PhoneResultUnreadable;
        ready = Editing(item, items) != nil;
        return ready ? PhoneResultDone : [self touch:item];
    }];
    if (result != PhoneResultDone) return result;
    // The keyboard slides up and can move the field.
    for (int i = 0; i < 25 && !ready; i++) {
        [NSThread sleepForTimeInterval:0.1];
        result = [self act:^PhoneResult {
            PhoneResult clear = self.clear;
            if (clear != PhoneResultDone) return clear;
            NSArray<PhoneItem *> *items = [self read];
            if (!items) return PhoneResultUnreadable;
            if (Focused(items).type == ElementSecureField) return PhoneResultMissing;
            ready = Editing(item, items) != nil;
            return PhoneResultDone;
        }];
        if (result != PhoneResultDone) return result;
    }
    if (!ready) return PhoneResultUncertain;
    if (replacing) {
        result = [self clearField:item];
        if (result != PhoneResultDone) return result;
    }
    if (!text.length) return PhoneResultDone;
    return [self write:text into:item afterErasing:replacing && _touched];
}

// Puts the cursor after the last character, then deletes back to the start.
- (PhoneResult)clearField:(PhoneItem *)item {
    return [self act:^PhoneResult {
        PhoneResult clear = self.clear;
        if (clear != PhoneResultDone) return clear;
        NSArray<PhoneItem *> *items = [self read];
        if (!items) return PhoneResultUnreadable;
        PhoneItem *field = Editing(item, items);
        if (!field) return PhoneResultMissing;
        if (EmptyField(field)) return PhoneResultDone;
        CGPoint end = CGPointMake(CGRectGetMaxX(field.frame) - 4, CGRectGetMaxY(field.frame) - 4);
        if (field.value.length > 2000 || !CGRectContainsPoint(field.frame, end)
            || !CGRectContainsPoint(items.firstObject.frame, end) || CGRectContainsPoint(Keyboard(items).frame, end)
            || !Reaches(self->_elements[[items indexOfObjectIdenticalTo:field]], self->_elements[0], end)) {
            return PhoneResultHidden;
        }
        [self willTouch];
        [[self point:end in:items[0]] tap];
        if (self.cancelled || self.clear != PhoneResultDone) return PhoneResultUncertain;
        PhoneItem *cursor = Editing(item, [self read]);
        if (![cursor.value isEqualToString:field.value]) return PhoneResultUncertain;
        [self noteTouch:NO];
        [self willTouch];
        [self->_app typeText:[@"" stringByPaddingToLength:field.value.length withString:@"\b" startingAtIndex:0]];
        if (self.cancelled || self.clear != PhoneResultDone) return PhoneResultUncertain;
        PhoneItem *cleared = Editing(item, [self read]);
        if (!cleared || !EmptyField(cleared)) return PhoneResultUncertain;
        return PhoneResultDone;
    }];
}

- (PhoneResult)write:(NSString *)text into:(PhoneItem *)item afterErasing:(BOOL)erased {
    PhoneResult (^write)(void) = ^PhoneResult {
        PhoneResult clear = self.clear;
        if (clear != PhoneResultDone) return clear;
        NSArray<PhoneItem *> *items = [self read];
        if (!items) return PhoneResultUnreadable;
        PhoneItem *field = Editing(item, items);
        if (!field) return PhoneResultMissing;
        [self willTouch];
        [self->_app typeText:text];
        return PhoneResultDone;
    };
    if (!erased) return [self act:write];
    // Deletion already landed. An interrupted write must never look untouched or be retried.
    return [self once:write] == PhoneResultDone ? PhoneResultDone : PhoneResultUncertain;
}

- (PhoneResult)pressReturnIn:(PhoneItem *)item { return [self write:@"\n" into:item afterErasing:NO]; }

- (PhoneResult)scrollDown:(BOOL)down {
    return [self act:^PhoneResult {
        PhoneResult clear = self.clear;
        if (clear != PhoneResultDone) return clear;
        NSArray<PhoneItem *> *items = [self read];
        if (!items) return PhoneResultUnreadable;
        // Stay off the keyboard.
        CGRect area = items[0].frame;
        PhoneItem *keyboard = Keyboard(items);
        if (keyboard && keyboard.frame.origin.y > area.origin.y) area.size.height = keyboard.frame.origin.y - area.origin.y;
        CGFloat middle = CGRectGetMidX(area), top = area.origin.y, height = area.size.height;
        id<Coordinate> low = [self point:CGPointMake(middle, top + height * 0.75) in:items[0]];
        id<Coordinate> high = [self point:CGPointMake(middle, top + height * 0.35) in:items[0]];
        [self willTouch];
        // Hold at the end so the list doesn't coast past anything.
        [(down ? low : high) pressForDuration:0.05 thenDragToCoordinate:(down ? high : low)
                                 withVelocity:900 thenHoldForDuration:0.1];
        return PhoneResultDone;
    }];
}
@end

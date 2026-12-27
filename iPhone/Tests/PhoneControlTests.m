// Run only in a separate test executable. No device services, UI input or grants.
#ifdef NS_BLOCK_ASSERTIONS
#error These tests require assertions.
#endif
#import "../Sources/PhoneControl.m"

// Throws off the main thread, as XCTest does.
static void RequireMain(void) {
    if (!NSThread.isMainThread) [NSException raise:@"test" format:@"Main thread only"];
}

@interface TestSession : NSObject
@property (nonatomic, copy) void (^invalidate)(void);
@property BOOL allow;
@property NSInteger starts;
@property NSInteger stops;
@property BOOL failStop;
@end
@implementation TestSession
- (BOOL)enableAutomationModeWithError:(NSError **)error { self.starts++; return self.allow; }
- (id)registerInvalidationHandler:(void (^)(void))handler { self.invalidate = handler; return handler; }
@end

@interface WithDirectStop : TestSession
@end
@implementation WithDirectStop
- (BOOL)disableAutomationModeWithError:(NSError **)error { self.stops++; return !self.failStop; }
@end

@interface WithProxy : TestSession
@property NSTimeInterval confirmation;
@end
@implementation WithProxy
- (id)daemonProxy { return self; }
- (void)setImplicitEventConfirmationIntervalForCurrentContext:(NSTimeInterval)seconds {
    RequireMain();
    self.confirmation = seconds;
}
- (void)_XCT_disableAutomationModeWithReply:(void (^)(void))done { self.stops++; done(); }
- (void)_XCT_requestBackgroundAssertionForPID:(int)pid reply:(void (^)(BOOL))reply { reply(pid == getpid()); }
@end

@interface TestLink : NSObject <SessionLink>
@property (nonatomic, copy) void (^notify)(void);
@property NSInteger requests;
@end
@implementation TestLink
- (void)invalidate {
    self.requests++;
    if (self.notify) dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), self.notify);
}
@end

@interface WithLink : TestSession
@property (strong) TestLink *connection;
@end
@implementation WithLink
@end

@interface FakeDevice : NSObject
- (instancetype)initLocalDeviceWithPlatform:(NSInteger)platform;
+ (void)setLocalDevice:(id)value;
@end

@interface TestSessions : NSObject
+ (id)sharedSession;
@end
static TestSession *offered;
static int opens;
static BOOL stall;
@implementation TestSessions
+ (id)sharedSession { return @"closed"; }
+ (id)connectionForInitiatingSharedSession { return self; }
+ (void)sessionWithConnection:(id)connection completion:(void (^)(id, NSError *))completion {
    opens++;
    if (!stall) completion(offered, nil);
}
@end

static id deviceSession;
@implementation FakeDevice
- (instancetype)initLocalDeviceWithPlatform:(NSInteger)platform {
    NSCAssert(platform == 2, @"iOS");
    return [super init];
}
+ (void)setLocalDevice:(id)value { deviceSession = [TestSessions sharedSession]; }
@end

// A pretend app, read and touched the way XCTest does it.

@interface FakeElement : NSObject
@property NSUInteger elementType;
@property (copy) NSString *label, *identifier, *placeholderValue;
@property (strong) id value;
@property CGRect frame;
@property BOOL isEnabled, isSelected, hasKeyboardFocus;
@property (strong) NSArray *children;
// Listed, but not really there.
@property BOOL offscreen;
@property long long displayID;
@property (readonly) BOOL isHittable;
@property (readonly) CGPoint hitPoint;
@end
@implementation FakeElement
- (id)hitPoint:(NSError **)error { return self; }
- (id)accessibilityElement { return self; }
- (BOOL)isHittable { return !self.offscreen; }
- (CGPoint)hitPoint { return CGPointMake(CGRectGetMidX(self.frame), CGRectGetMidY(self.frame)); }
@end
static FakeElement *Make(NSUInteger type, NSString *label, CGRect frame, NSArray *children) {
    FakeElement *element = [FakeElement new];
    element.elementType = type;
    element.label = label;
    element.identifier = @"";
    element.frame = frame;
    element.isEnabled = YES;
    element.children = children ?: @[];
    return element;
}

static FakeElement *shown;
static FakeElement *searchField;
static int focusAfterReads;
static NSInteger orientation = 4;
static CGFloat swipeX;
static NSUInteger front;
static NSInteger prompts, activations;
static BOOL skipsInterruptions, tapThrows, unreadable;
static void (^onTap)(void), (^onPrompted)(void), (^onType)(void);
static NSMutableArray<NSString *> *touches;
// When set, only this app shows the screen; the rest are empty. Which apps were read, and which typed into.
static NSString *searchHost;
static NSMutableArray<NSString *> *readFrom, *typedIn;

// What iOS says is at a point. Stands in for XCTest's own device class, which isn't loaded here.
static id underPoint;
// Apps in front, newest first, and the one Morse is using.
static NSArray<NSString *> *apps;
static NSString *gone;
// Apps Morse told XCTest not to wait for.
static NSMutableSet<NSString *> *quiet;
@interface FakeFront : NSObject
@property (copy) NSString *bundleID;
@end
@implementation FakeFront
@end
@interface XCUIDevice : NSObject
@end
@implementation XCUIDevice
+ (id)sharedDevice { return [self new]; }
- (id)accessibilityInterface { return self; }
- (id)hitTestElement:(id)root withPoint:(CGPoint)point error:(NSError **)error { return underPoint; }
- (NSArray *)activeForegroundApplications {
    RequireMain();
    NSMutableArray *found = [NSMutableArray new];
    for (NSString *name in apps) {
        FakeFront *app = [FakeFront new];
        app.bundleID = name;
        [found addObject:app];
    }
    return found;
}
@end

// A folding iPhone's cover and inner screen. Like XCTest, a touch goes where the app's snapshot says, or to the cover.
static NSArray *screens;
@interface XCUIScreen : NSObject
@property CGRect bounds;
@property long long displayID;
@end
@implementation XCUIScreen
+ (NSArray *)screens { RequireMain(); return screens; }
@end
static XCUIScreen *MakeScreen(long long number, CGFloat width, CGFloat height) {
    XCUIScreen *screen = [XCUIScreen new];
    screen.displayID = number;
    screen.bounds = CGRectMake(0, 0, width, height);
    return screen;
}
static NSMutableArray<NSNumber *> *lit;

@interface FakePoint : NSObject
@property CGPoint at;
@end
@implementation FakePoint
- (id)coordinateWithOffset:(CGVector)offset {
    FakePoint *point = [FakePoint new];
    point.at = CGPointMake(self.at.x + offset.dx, self.at.y + offset.dy);
    return point;
}
- (void)tap {
    RequireMain();
    [touches addObject:[NSString stringWithFormat:@"%g,%g", self.at.x, self.at.y]];
    [lit addObject:@(shown.displayID ?: 1)];
    if (onTap) onTap();
    if (tapThrows) [NSException raise:@"test" format:@"Interrupted tap"];
}
- (void)pressForDuration:(NSTimeInterval)duration { [touches addObject:[NSString stringWithFormat:@"hold %g,%g", self.at.x, self.at.y]]; }
- (void)pressForDuration:(NSTimeInterval)duration thenDragToCoordinate:(FakePoint *)other
            withVelocity:(CGFloat)velocity thenHoldForDuration:(NSTimeInterval)hold {
    swipeX = self.at.x;
    [touches addObject:self.at.y == other.at.y ? [NSString stringWithFormat:@"%g across to %g", self.at.x, other.at.x]
        : [NSString stringWithFormat:@"%g to %g", self.at.y, other.at.y]];
    if (onTap) onTap();
}
@end

@interface FakeApp : NSObject
@property (copy) NSString *name;
@end
@implementation FakeApp
- (id)initWithBundleIdentifier:(NSString *)identifier { RequireMain(); self.name = identifier; return [super init]; }
- (id)descendantsMatchingType:(NSUInteger)type { return [NSMutableString stringWithFormat:@"%lu", (unsigned long)type]; }
- (void)activate { RequireMain(); activations++; front = 4; }
- (NSUInteger)state { RequireMain(); return [gone isEqual:self.name] ? 3 : front; }
- (void)setDoesNotHandleUIInterruptions:(BOOL)value { skipsInterruptions = value; }
- (void)setCurrentInteractionOptions:(unsigned int)options {
    quiet = quiet ?: [NSMutableSet new];
    if (options == 3) [quiet addObject:self.name];
}
- (BOOL)hasUIInterruptions {
    NSCAssert([[NSSet setWithArray:apps ?: @[]] isSubsetOfSet:quiet], @"this waits for every app in front");
    if (onPrompted) onPrompted();
    return prompts > 0 && prompts-- > 0;
}
- (id)snapshotWithError:(NSError **)error {
    RequireMain();
    if (unreadable) [NSException raise:@"test" format:@"Unavailable"];
    if (searchField && [self.name isEqual:Search] && focusAfterReads > 0 && !--focusAfterReads) {
        searchField.hasKeyboardFocus = YES;
    }
    [readFrom addObject:self.name];
    if (searchHost && ![searchHost isEqual:self.name]) return Make(2, @"", shown.frame, nil);
    return shown;
}
- (id)coordinateWithNormalizedOffset:(CGVector)offset {
    FakePoint *point = [FakePoint new];
    point.at = CGPointMake(offset.dx * 400, offset.dy * 800);
    return point;
}
- (id)screenshot { RequireMain(); return self; }
- (NSInteger)interfaceOrientation { return orientation; }
- (id)image { return @"image"; }
- (void)typeText:(NSString *)text {
    RequireMain();
    if (searchField) {
        NSCAssert(searchField.hasKeyboardFocus && searchField.elementType != 50, @"typed without the search field");
        if ([text hasPrefix:@"\b"]) {
            NSCAssert(text.length == [searchField.value length], @"delete only the previous query");
            searchField.value = @"";
        } else {
            NSCAssert(![searchField.value length] || [searchField.value isEqual:searchField.placeholderValue], @"appended to old query");
            searchField.value = text;
        }
    }
    [touches addObject:text];
    [typedIn addObject:self.name];
    if (onType) onType();
}
@end

// What a query gives back for a wheel or a slider.
@interface NSMutableString (Adjustable)
@end
@implementation NSMutableString (Adjustable)
- (id)elementBoundByIndex:(NSUInteger)index { return [NSMutableString stringWithFormat:@"%@[%lu]", self, (unsigned long)index]; }
- (void)adjustToPickerWheelValue:(NSString *)value {
    if ([value hasSuffix:@"clock"]) [NSException raise:@"test" format:@"not one of the possible values 1, 2"];
    [touches addObject:[NSString stringWithFormat:@"%@ = %@", self, value]];
}
- (void)adjustToNormalizedSliderPosition:(CGFloat)position { [touches addObject:[NSString stringWithFormat:@"%@ = %g", self, position]]; }
@end

// An older XCTest that would answer permission prompts by itself.
@interface PushyApp : NSObject
@end
@implementation PushyApp
- (id)initWithBundleIdentifier:(NSString *)identifier { return [super init]; }
- (void)activate { activations++; front = 4; }
- (NSUInteger)state { return front; }
@end

@interface FakeConfiguration : NSObject
@property BOOL initializeForUITesting;
@end
static FakeConfiguration *activeConfiguration;
@implementation FakeConfiguration
+ (id)activeTestConfiguration { return activeConfiguration; }
+ (void)setActiveTestConfiguration:(id)value { activeConfiguration = value; }
@end

// Morse drives other apps from a background thread while its main thread keeps serving the app.
static void InBackground(void (^work)(void)) {
    __block BOOL done = NO;
    __block NSException *failure = nil;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        @try { work(); } @catch (NSException *exception) { failure = exception; }
        dispatch_async(dispatch_get_main_queue(), ^{ done = YES; });
    });
    while (!done) CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.01, false);
    if (failure) @throw failure;
}

@interface TestDriver : PhoneDriver
@end
@implementation TestDriver
- (BOOL)launch:(NSString *)bundleID { return NO; }
@end

static PhoneDriver *Prepared(Class app, PhoneSession *state) {
    PhoneDriver *driver = [TestDriver new];
    [driver setValue:app forKey:@"_appClass"];
    [driver setValue:state forKey:@"_state"];
    driver.patience = 2;
    return driver;
}

static PhoneDriver *Drive(id session, Class app) {
    return Prepared(app, Observe(session));
}

static void CheckScreens(void) {
    WithDirectStop *session = [WithDirectStop new];
    session.allow = YES;
    touches = [NSMutableArray new];
    lit = [NSMutableArray new];
    screenNotes = [NSMutableArray new];
    NSArray<NSString *> *(^aims)(void) = ^{
        NSPredicate *aim = [NSPredicate predicateWithFormat:@"SELF BEGINSWITH 'aimed' OR SELF BEGINSWITH 'left'"];
        return [screenNotes filteredArrayUsingPredicate:aim];
    };
    front = 4;
    // Sizes from an iPhone Duo.
    screens = @[MakeScreen(1, 1398, 2034), MakeScreen(2, 2007, 2853)];
    FakeElement *key = Make(20, @"8", CGRectMake(100, 200, 40, 20), nil);
    FakeElement *window = Make(4, @"", CGRectMake(0, 0, 669, 951), @[key]);
    shown = Make(2, @"Calculator", CGRectMake(0, 0, 669, 951), @[window]);
    PhoneDriver *driver = Drive(session, FakeApp.class);
    PhoneResult result;
    [driver start];
    [driver open:@"test"];
    PhoneItem *item = [driver look:&result][2];
    NSCAssert([driver tap:item] == PhoneResultDone && [lit isEqual:@[@2]], @"open: the inner screen");
    NSCAssert([screenNotes.firstObject isEqual:@"automation on"]
              && [aims() isEqual:@[@"aimed at screen 2 by the most full-screen windows; "
                                    "full-screen windows on each screen: 1 (1398×2034): 0, 2 (2007×2853): 1"]]
              && [screenNotes[screenNotes.count - 2] isEqual:@"touching screen 2 in an app"]
              && [screenNotes.lastObject hasPrefix:@"touched screen 2 in an app in "], @"note the screen, not the app");
    shown.frame = window.frame = CGRectMake(0, 0, 951, 669);
    NSCAssert([driver tap:item] == PhoneResultDone && [lit.lastObject isEqual:@2], @"on its side");
    // As iOS 27 lists it: the app upright, what's in it sideways.
    shown.frame = CGRectMake(0, 0, 669, 951);
    key.frame = CGRectMake(900, 200, 40, 20);
    NSCAssert([driver tap:item] == PhoneResultDone && [touches.lastObject isEqual:@"920,210"], @"on the right");
    NSCAssert([driver look:&result][0].frame.size.width == 951, @"as wide as its window");
    key.frame = CGRectMake(100, 200, 40, 20);
    NSCAssert(driver.picture && driver.facing == 4, @"a picture turned the app's way");
    NSCAssert(aims().count == 1 && [screenNotes.lastObject hasPrefix:@"pictured screen 2 in "], @"turning keeps the screen");
    shown.frame = window.frame = CGRectMake(0, 0, 466, 678);
    NSCAssert([driver tap:item] == PhoneResultDone && [lit.lastObject isEqual:@1], @"folded: the cover");
    NSCAssert([aims().lastObject hasPrefix:@"aimed at screen 1 by the most full-screen windows; "
                                            "full-screen windows on each screen: 1 (1398×2034): 1, 2"]
              && [screenNotes.lastObject hasPrefix:@"touched screen 1 "], @"folded: note the cover");
    // Half of a split screen fills neither. Its window knows.
    shown.frame = window.frame = CGRectMake(0, 0, 470, 669);
    window.displayID = 2;
    NSCAssert([driver tap:item] == PhoneResultDone && [lit.lastObject isEqual:@2], @"split: the window's screen");
    NSCAssert([aims().lastObject hasPrefix:@"aimed at screen 2 by a window's own screen; "], @"split: why");
    NSCAssert([driver stop] == PhoneResultDone && shown.displayID == 0 && window.displayID == 2, @"left as it was");
    NSCAssert([screenNotes.lastObject isEqual:@"automation off"], @"note the end");
    for (NSString *line in screenNotes) NSCAssert(![line containsString:@"Calculator"], @"no app or text");
    screens = @[MakeScreen(1, 1206, 2622)];
    shown.frame = window.frame = CGRectMake(0, 0, 402, 874);
    driver = Drive(session, FakeApp.class);
    [driver start];
    [driver open:@"test"];
    NSCAssert([driver tap:[driver look:&result][2]] == PhoneResultDone && !aimed && driver.picture && !driver.facing, @"one screen: XCTest's own choice");
    NSCAssert([screenNotes.lastObject hasPrefix:@"pictured XCTest's screen"]
              && [screenNotes[screenNotes.count - 2] isEqual:@"picturing XCTest's screen"]
              && [screenNotes[screenNotes.count - 3] hasPrefix:@"touched XCTest's screen in an app"], @"one screen: nothing to aim");
    [driver stop];
    screens = nil;
    screenNotes = nil;
}

// SpringBoard's root stays at cover size. Both displays list their own search button,
// even when the cover's miniature button lies inside the open screen's bounds.
static void CheckSearch(void) {
    WithDirectStop *session = [WithDirectStop new];
    session.allow = YES;
    screens = @[MakeScreen(1, 1398, 2034), MakeScreen(3, 2007, 2853)];
    PhoneDriver *driver = Drive(session, FakeApp.class);
    [driver start];
    FakeElement *small = Make(9, @"Options", CGRectMake(460, 131, 16, 16), nil);
    FakeElement *button = Make(9, @"Options", CGRectMake(580, 800, 48, 48), nil);
    small.identifier = button.identifier = @"spotlight-search-button";
    FakeElement *cover = Make(4, @"", CGRectMake(452, 0, 226, 155), @[small]);
    FakeElement *inner = Make(4, @"", CGRectMake(0, 0, 669, 951), @[button]);
    FakeElement *other = Make(4, @"", inner.frame, nil);
    FakeElement *leftover = Make(4, @"", CGRectMake(0, 0, 678, 466), nil);
    cover.displayID = leftover.displayID = 1;
    inner.displayID = other.displayID = 3;
    shown = Make(2, @"", CGRectMake(0, 0, 466, 678), @[cover, inner, other, leftover]);
    FakeElement *icon = Make(44, @"Pebble", CGRectMake(260, 70, 64, 86), nil);
    searchField = Make(49, @"", CGRectMake(100, 391, 300, 48), nil);
    searchField.identifier = @"SpotlightSearchField";
    searchField.placeholderValue = @"Search";
    searchField.value = @"Nonesuch";
    orientation = 1;
    FakeElement *copy = Make(44, @"Pebble", CGRectMake(540, 129, 21, 21), nil);
    cover.children = @[small, copy];
    inner.children = @[button, icon];
    apps = @[HomeScreen];
    [touches removeAllObjects];
    onTap = ^{ apps = @[@"com.example.pebble"]; };
    NSCAssert([driver find:@"Pebble"] == PhoneResultDone && [lit.lastObject isEqual:@3]
              && [touches isEqual:@[@"292,113"]], @"ignore the duplicate icon on the cover");
    inner.children = @[button];
    apps = @[HomeScreen];
    [touches removeAllObjects];
    onTap = ^{
        if ([apps.firstObject isEqual:Search]) {
            apps = @[@"com.example.pebble"];
        } else {
            apps = @[Search, HomeScreen];
            focusAfterReads = 2;
            searchField.hasKeyboardFocus = NO;
            if (aimed == 3) inner.children = @[searchField, icon];
            else cover.children = @[searchField, icon];
        }
    };
    NSCAssert([driver find:@"Pebble"] == PhoneResultDone && [lit.lastObject isEqual:@3]
              && [touches isEqual:(@[@"604,824", @"\b\b\b\b\b\b\b\b", @"Pebble", @"292,113"])], @"inner display, stale query");

    // When already open, don't tap through Spotlight to the Home Screen or append another name.
    apps = @[Search, HomeScreen];
    [touches removeAllObjects];
    NSCAssert([driver find:@"Pebble"] == PhoneResultDone
              && [touches isEqual:(@[@"\b\b\b\b\b\b", @"Pebble", @"292,113"])], @"replace the last query");

    for (orientation = 2; orientation <= 4; orientation++) {
        apps = @[HomeScreen];
        inner.frame = other.frame = orientation == 2 ? CGRectMake(0, 0, 669, 951) : CGRectMake(0, 0, 951, 669);
        inner.children = @[icon, button];
        searchField.value = @"Search";
        [touches removeAllObjects];
        NSCAssert([driver find:@"Pebble"] == PhoneResultDone && swipeX == inner.frame.size.width * 0.75
                  && touches.count == 3 && [touches[1] isEqual:@"Pebble"] && [lit.lastObject isEqual:@3], @"rotated: swipe on the right");
    }
    // A box on the Home Screen itself isn't iOS's search.
    orientation = 1;
    inner.frame = other.frame = CGRectMake(0, 0, 669, 951);
    gone = Search;
    apps = @[HomeScreen];
    searchField.value = @"";
    searchField.hasKeyboardFocus = YES;
    inner.children = @[searchField, button];
    void (^searching)(void) = onTap;
    onTap = nil;
    [touches removeAllObjects];
    NSCAssert([driver find:@"Pebble"] == PhoneResultLaunchFailed && ![touches containsObject:@"Pebble"],
              @"never type on the Home Screen");
    gone = nil;
    onTap = searching;

    orientation = 1;
    cover.frame = leftover.frame = shown.frame;
    inner.frame = CGRectMake(0, 0, 223, 317);
    small.frame = CGRectMake(394, 606, 48, 48);
    searchField.value = @"";
    apps = @[HomeScreen];
    [touches removeAllObjects];
    NSCAssert([driver find:@"Pebble"] == PhoneResultDone && [lit.lastObject isEqual:@1]
              && [touches isEqual:(@[@"418,630", @"Pebble", @"292,113"])], @"folded: the cover takes over");
    [driver stop];

    // Ordinary iPhone. If the pill tap has no effect, swipe once.
    screens = @[MakeScreen(1, 1206, 2622)];
    FakeElement *pill = Make(1, @"Search", CGRectMake(162, 704, 78, 30), nil);
    pill.identifier = @"spotlight-pill";
    shown.frame = cover.frame = CGRectMake(0, 0, 402, 874);
    shown.children = @[cover];
    cover.children = @[pill];
    searchField.value = @"";
    apps = @[HomeScreen];
    [touches removeAllObjects];
    void (^respond)(void) = onTap;
    onTap = ^{ if (touches.count > 1) respond(); };
    driver = Drive(session, FakeApp.class);
    [driver start];
    NSCAssert([driver find:@"Pebble"] == PhoneResultDone && swipeX == 301.5
              && [touches isEqual:(@[@"201,719", @"349.6 to 611.8", @"Pebble", @"292,113"])], @"pill then swipe");
    [driver stop];
    searchField = nil;
    onTap = nil;
    apps = nil;
    screens = nil;
}

static void CheckDriver(void) {
    WithDirectStop *session = [WithDirectStop new];
    session.allow = YES;
    touches = [NSMutableArray new];
    front = 1;
    FakeElement *send = Make(9, @"Send", CGRectMake(100, 200, 40, 20), nil);
    FakeElement *wide = Make(40, @"Wi-Fi", CGRectMake(0, 300, 400, 40), nil);
    wide.value = @1;
    FakeElement *secret = Make(50, @"Password", CGRectMake(0, 400, 400, 40), nil);
    secret.value = @"hunter2";
    FakeElement *field = Make(49, @"Title", CGRectMake(0, 500, 400, 40), nil);
    FakeElement *covered = Make(9, @"Hidden", CGRectMake(0, 700, 40, 40), nil);
    shown = Make(2, @"App", CGRectMake(0, 0, 400, 800), @[Make(1, @"", CGRectMake(0, 0, 400, 800), @[send, wide]), secret, field, covered]);

    PhoneDriver *driver = Drive(session, FakeApp.class);
    PhoneResult result;
    NSCAssert([driver open:@"test"] == PhoneResultSessionUnavailable && !activations, @"start before anything else");
    NSCAssert([driver start] == PhoneResultDone && session.starts == 1, @"start");
    NSCAssert([driver open:@"test"] == PhoneResultDone && activations == 1 && skipsInterruptions, @"open, hands off prompts");
    NSArray<PhoneItem *> *items = [driver look:&result];
    NSCAssert(result == PhoneResultDone && items.count == 7, @"everything on screen");
    NSCAssert(items[0].parent == -1 && items[2].parent == 1 && items[4].parent == 0, @"parents");
    NSCAssert([items[3].value isEqualToString:@"1"] && !items[4].value.length, @"values, but never a password");

    NSCAssert([driver tap:items[2]] == PhoneResultDone && [touches isEqual:@[@"120,210"]], @"tap the middle");
    NSCAssert([driver tap:items[3]] == PhoneResultDone && [touches.lastObject isEqual:@"366,320"], @"the switch, not its row");
    [touches removeAllObjects];
    // It moved. Another Send further away isn't it.
    send.frame = CGRectMake(100, 240, 40, 20);
    FakeElement *other = Make(9, @"Send", CGRectMake(100, 20, 40, 20), nil);
    shown.children = [@[other] arrayByAddingObjectsFromArray:shown.children];
    NSCAssert([driver tap:items[2]] == PhoneResultDone && [touches isEqual:@[@"120,250"]], @"find it again");
    [touches removeAllObjects];
    send.label = other.label = @"Delete";
    NSCAssert([driver tap:items[2]] == PhoneResultMissing && !touches.count, @"never tap what replaced it");
    send.label = @"Send";
    send.isEnabled = NO;
    NSCAssert([driver tap:items[2]] == PhoneResultMissing && !touches.count, @"turned off");
    send.isEnabled = YES;
    shown.children = [shown.children arrayByAddingObject:Make(19, @"", CGRectMake(0, 600, 400, 200), nil)];
    NSCAssert([driver tap:items[6]] == PhoneResultHidden && !touches.count, @"under the keyboard");
    send.offscreen = YES;
    NSCAssert([driver tap:items[2]] == PhoneResultHidden && !touches.count, @"listed but not drawn yet");
    underPoint = wide;
    NSCAssert([driver tap:items[2]] == PhoneResultHidden && !touches.count, @"something else is there");
    underPoint = send;
    NSCAssert([driver tap:items[2]] == PhoneResultDone && [touches isEqual:@[@"120,250"]], @"there after all");
    [touches removeAllObjects];
    underPoint = nil;
    send.offscreen = NO;

    PhoneDriver *cancelled = Drive([WithDirectStop new], FakeApp.class);
    [cancelled cancel];
    NSCAssert([cancelled start] == PhoneResultLeft, @"cancelled before startup");
    WithDirectStop *waiting = [WithDirectStop new];
    waiting.allow = YES;
    cancelled = Drive(waiting, FakeApp.class);
    NSCAssert([cancelled start] == PhoneResultDone && [cancelled open:@"test"] == PhoneResultDone, @"start before prompt");
    prompts = 1;
    onPrompted = ^{ [cancelled cancel]; onPrompted = nil; };
    NSCAssert([cancelled tap:items[2]] == PhoneResultLeft && !touches.count, @"stop during prompt prevents retry");
    NSCAssert([cancelled find:@"Mail"] == PhoneResultLeft && [cancelled stop] == PhoneResultDone && waiting.stops == 1,
              @"cancel prevents search but keeps cleanup");
    PhoneItem *hiddenCopy = [[PhoneItem alloc] initWithType:9 label:@"Send" hint:@"" identifier:@"" frame:CGRectZero];
    PhoneItem *moved = [[PhoneItem alloc] initWithType:9 label:@"Send" hint:@"" identifier:@"" frame:CGRectMake(0, 600, 50, 30)];
    NSCAssert(Find(hiddenCopy, @[hiddenCopy, moved]) == moved, @"prefer the active display's control");

    // A banner that leaves is waited out. A prompt that stays stops everything.
    prompts = 1;
    NSCAssert([driver tap:items[2]] == PhoneResultDone && touches.count == 1, @"wait for a banner");
    prompts = 100;
    NSCAssert([driver tap:items[2]] == PhoneResultPrompt && ![driver look:&result] && result == PhoneResultPrompt, @"prompt");
    NSCAssert([driver pressReturnIn:items[5]] == PhoneResultPrompt && [driver scrollDown:YES] == PhoneResultPrompt && touches.count == 1,
              @"no input under a prompt");
    NSCAssert(![driver picture] && [driver tapPoint:CGPointMake(5, 6)] == PhoneResultHidden && touches.count == 1,
              @"no picture of a prompt, and no tap");
    prompts = 1;
    NSCAssert([driver tapPoint:CGPointMake(5, 6)] == PhoneResultHidden && touches.count == 1, @"discard a point even for a brief prompt");
    prompts = 0;
    [touches removeAllObjects];
    NSCAssert([[driver picture] isEqual:@"image"], @"picture");
    NSCAssert([driver tapPoint:CGPointMake(5, 6)] == PhoneResultDone && [touches isEqual:@[@"5,6"]], @"a spot in the picture");

    [touches removeAllObjects];
    field.hasKeyboardFocus = YES;
    NSCAssert([driver type:@"milk" into:items[5] replacing:NO] == PhoneResultDone && [touches isEqual:@[@"milk"]], @"type where the cursor is");
    [touches removeAllObjects];
    field.hasKeyboardFocus = NO;
    NSCAssert([driver type:@"milk" into:items[5] replacing:NO] == PhoneResultUncertain && [touches isEqual:@[@"200,520"]],
              @"never type without a cursor");
    // The cursor stays in another field, or moves.
    FakeElement *last = Make(49, @"First name", CGRectMake(0, 550, 400, 40), nil);
    shown.children = [shown.children arrayByAddingObject:last];
    last.hasKeyboardFocus = YES;
    [touches removeAllObjects];
    NSCAssert([driver type:@"milk" into:items[5] replacing:NO] == PhoneResultUncertain && touches.count == 1, @"never type in the last field");
    [touches removeAllObjects];
    onTap = ^{ last.hasKeyboardFocus = NO; field.hasKeyboardFocus = YES; };
    NSCAssert([driver type:@"milk" into:items[5] replacing:NO] == PhoneResultDone && [touches.lastObject isEqual:@"milk"], @"next field");
    onTap = nil;
    field.hasKeyboardFocus = NO;
    secret.hasKeyboardFocus = YES;
    [touches removeAllObjects];
    NSCAssert([driver type:@"milk" into:items[5] replacing:NO] == PhoneResultMissing && touches.count == 1, @"never type in a password field");
    secret.hasKeyboardFocus = NO;
    [touches removeAllObjects];
    NSCAssert([driver scrollDown:YES] == PhoneResultDone && [touches isEqual:@[@"450 to 210"]], @"scroll above the keyboard");

    // Replacing puts the cursor at the end and deletes what's there, but not a placeholder.
    field.hasKeyboardFocus = YES;
    field.value = @"egg";
    [touches removeAllObjects];
    CGRect original = field.frame;
    field.frame = CGRectMake(0, 100, 400, 650);
    field.elementType = 52;
    NSCAssert([driver type:@"milk" into:[driver look:&result][6] replacing:YES] == PhoneResultUnsupported
              && !touches.count, @"never erase a multiline draft");
    field.elementType = 49;
    underPoint = field;
    NSCAssert([driver type:@"milk" into:items[5] replacing:YES] == PhoneResultHidden && !touches.count,
              @"the keyboard covers the end of the field");
    field.frame = original;
    NSCAssert([driver type:@"milk" into:items[5] replacing:YES] == PhoneResultUncertain
              && [touches isEqual:(@[@"396,536", @"\b\b\b"])], @"no new text when the old value remains");
    [touches removeAllObjects];
    onType = ^{ field.value = @""; };
    screenNotes = [NSMutableArray new];
    NSCAssert([driver type:@"milk" into:items[5] replacing:YES] == PhoneResultDone
                  && [touches isEqual:(@[@"396,536", @"\b\b\b", @"milk"])], @"replace");
    NSPredicate *starts = [NSPredicate predicateWithFormat:@"SELF BEGINSWITH 'touching '"];
    NSPredicate *ends = [NSPredicate predicateWithFormat:@"SELF BEGINSWITH 'touched '"];
    NSCAssert([screenNotes filteredArrayUsingPredicate:starts].count == 3
              && [screenNotes filteredArrayUsingPredicate:ends].count == 3, @"each touch and key press starts and ends");
    screenNotes = nil;
    [touches removeAllObjects];
    onType = nil;
    field.value = @"egg";
    onTap = ^{ field.hasKeyboardFocus = NO; last.hasKeyboardFocus = YES; };
    NSCAssert([driver type:@"milk" into:items[5] replacing:YES] == PhoneResultUncertain && touches.count == 1,
              @"never erase or type after the cursor moves to another field");
    NSCAssert([driver pressReturnIn:items[5]] == PhoneResultMissing && touches.count == 1, @"Return needs the original field");
    onTap = nil;
    field.hasKeyboardFocus = YES;
    last.hasKeyboardFocus = NO;
    [touches removeAllObjects];
    FakeElement *originalScreen = shown;
    shown = nil;
    NSCAssert([driver pressReturnIn:items[5]] == PhoneResultUnreadable && !touches.count,
              @"a missing snapshot is not a missing field");
    shown = originalScreen;

    // Interrupt the write after the empty field has been verified. Even a brief prompt
    // must not replay the replacement, and nothing can report the original text untouched.
    for (void (^interrupt)(void) in @[
        ^{ field.hasKeyboardFocus = NO; last.hasKeyboardFocus = YES; },
        ^{ front = 3; },
        ^{ prompts = 1; },
        ^{ shown = nil; }
    ]) {
        [touches removeAllObjects];
        field.value = @"egg";
        onType = ^{
            field.value = @"";
            // The first check precedes the empty-field snapshot, the second precedes writing.
            __block int checks = 0;
            onPrompted = ^{
                if (++checks == 2) {
                    interrupt();
                    onPrompted = nil;
                }
            };
            onType = nil;
        };
        NSCAssert([driver type:@"milk" into:items[5] replacing:YES] == PhoneResultUncertain
                  && !onPrompted && [touches isEqual:(@[@"396,536", @"\b\b\b"])], @"partial replacement");
        shown = originalScreen;
        front = 4;
        prompts = 0;
        field.hasKeyboardFocus = YES;
        last.hasKeyboardFocus = NO;
    }
    field.value = field.placeholderValue = @"Title";
    [touches removeAllObjects];
    NSCAssert([driver type:@"milk" into:[driver look:&result][6] replacing:YES] == PhoneResultDone && [touches isEqual:@[@"milk"]],
              @"a placeholder isn't text");
    field.hasKeyboardFocus = NO;
    field.value = field.placeholderValue = nil;
    underPoint = nil;

    [touches removeAllObjects];
    NSCAssert([driver hold:items[2]] == PhoneResultDone && [driver swipe:items[2] left:YES] == PhoneResultDone
                  && [driver swipe:items[2] left:NO] == PhoneResultDone
                  && [touches isEqual:(@[@"hold 120,250", @"280 across to 120", @"120 across to 280"])], @"hold and swipe");
    FakeElement *hours = Make(39, @"", CGRectMake(0, 100, 100, 60), nil), *minutes = Make(39, @"", CGRectMake(200, 100, 100, 60), nil);
    FakeElement *volume = Make(33, @"Volume", CGRectMake(0, 180, 300, 20), nil), *blank = Make(9, @"Elsewhere", CGRectMake(0, 0, 0, 0), nil);
    NSArray *before = shown.children;
    shown.children = [@[hours, minutes, volume, blank] arrayByAddingObjectsFromArray:before];
    NSArray<PhoneItem *> *dials = [driver look:&result];
    [touches removeAllObjects];
    NSCAssert([driver set:dials[2] to:@"30"] == PhoneResultDone && [driver set:dials[3] to:@"50"] == PhoneResultDone
                  && [touches isEqual:(@[@"39[1] = 30", @"33[0] = 0.5"])], @"the second wheel, and half way");
    [touches removeAllObjects];
    NSCAssert([driver set:dials[1] to:@"6 o'clock"] == PhoneResultDone && [touches isEqual:@[@"39[0] = 6"]], @"only the number");
    NSCAssert([driver set:dials[1] to:@"o'clock"] == PhoneResultUncertain && [driver.problem containsString:@"possible values 1, 2"],
              @"say what it takes");
    NSCAssert([driver tap:dials[4]] == PhoneResultHidden, @"nothing to tap on another page");
    shown.children = before;

    tapThrows = YES;
    [touches removeAllObjects];
    NSCAssert([driver tap:items[2]] == PhoneResultUncertain && touches.count == 1, @"an interrupted tap isn't repeated");
    NSCAssert([driver.problem isEqualToString:@"Interrupted tap"], @"say why");
    tapThrows = NO;
    unreadable = YES;
    NSCAssert([driver tap:items[2]] == PhoneResultUnreadable && touches.count == 1, @"never tap blindly");
    unreadable = NO;
    front = 3;
    NSCAssert([driver tap:items[2]] == PhoneResultLeft && ![driver look:&result] && result == PhoneResultLeft && touches.count == 1,
              @"stop when the user leaves");
    front = 4;

    // Switching to another app after scrolling must not cause a read of that app.
    NSCAssert([driver scrollDown:YES] == PhoneResultDone, @"scroll");
    gone = @"test";
    apps = @[@"mail"];
    NSCAssert(![driver look:&result] && result == PhoneResultLeft && [driver.bundleID isEqual:@"test"], @"user switched");
    gone = nil;
    // Even after a tap, the next app needs approval before a read.
    apps = @[@"test"];
    NSCAssert([driver look:&result] && [driver.bundleID isEqual:@"test"], @"stay");
    [driver tap:items[2]];
    apps = @[@"browser", @"test"];
    onTap = nil;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        [NSThread sleepForTimeInterval:0.2];
        gone = @"test";
        apps = @[@"browser"];
    });
    NSCAssert(![driver look:&result] && result == PhoneResultChangedApp && [driver.bundleID isEqual:@"browser"], @"ask before reading the new app");
    // An app can be gone a moment before the list says what replaced it.
    apps = @[@"test"];
    [driver tap:items[2]];
    NSCAssert([driver open:@"test"] == PhoneResultLaunchFailed, @"still gone");
    [driver setValue:NSDate.date forKey:@"_lastTap"];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        [NSThread sleepForTimeInterval:0.3];
        apps = @[@"browser"];
    });
    NSCAssert(![driver look:&result] && result == PhoneResultChangedApp && [driver.bundleID isEqual:@"browser"], @"wait for the one that opened");
    // iOS can take so long to answer that the touch looks old. That isn't the user leaving.
    gone = nil;
    apps = @[@"test"];
    front = 4;
    NSCAssert([driver open:@"test"] == PhoneResultDone, @"back");
    [driver setValue:[NSDate dateWithTimeIntervalSinceNow:-7] forKey:@"_lastTap"];
    onPrompted = ^{
        onPrompted = nil;
        [NSThread sleepForTimeInterval:1.5];
        gone = @"test";
        apps = @[@"browser"];
    };
    NSCAssert(![driver look:&result] && result == PhoneResultChangedApp && [driver.bundleID isEqual:@"browser"], @"a slow answer");
    // The list still has only the last app when this one has just opened.
    apps = @[@"test"];
    [driver setValue:[NSDate dateWithTimeIntervalSinceNow:-20] forKey:@"_lastTap"];
    NSCAssert([driver look:&result] && [driver.bundleID isEqual:@"browser"], @"not gone, only new");
    gone = @"browser";
    apps = @[@"com.apple.springboard"];
    NSCAssert(![driver look:&result] && result == PhoneResultLeft, @"the user went home");
    prompts = 100;
    NSCAssert(![driver look:&result] && result == PhoneResultPrompt, @"a prompt that puts the app behind it");
    prompts = 0;
    [driver setValue:[NSDate dateWithTimeIntervalSinceNow:-20] forKey:@"_lastTap"];
    apps = @[@"phone call"];
    NSCAssert(![driver look:&result] && result == PhoneResultLeft && [driver.bundleID isEqual:@"browser"], @"not Morse's doing");
    gone = nil;

    // An app Morse doesn't know: its icon, or iOS's search.
    NSArray *screen = shown.children;
    FakeElement *icon = Make(44, @"Bumble", CGRectMake(0, 100, 60, 80), nil);
    shown.children = @[icon];
    apps = @[@"com.apple.springboard"];
    [touches removeAllObjects];
    onTap = ^{ apps = @[@"com.bumble.app"]; };
    NSCAssert([driver find:@"bumble"] == PhoneResultDone && [driver.bundleID isEqual:@"com.bumble.app"]
                  && [touches isEqual:@[@"30,140"]], @"tap its icon");
    icon.frame = CGRectZero;
    searchField = Make(45, @"Search", CGRectMake(0, 600, 300, 40), nil);
    shown.children = @[icon, searchField];
    focusAfterReads = 3;
    apps = @[@"com.apple.springboard"];
    [touches removeAllObjects];
    onTap = ^{
        BOOL searching = [apps.firstObject isEqual:@"com.apple.Spotlight"];
        apps = searching ? @[@"com.bumble.app"] : @[@"com.apple.Spotlight", @"com.apple.springboard"];
        icon.frame = CGRectMake(0, 100, 60, 80);
    };
    NSCAssert([driver find:@"Bumble"] == PhoneResultDone && [driver.bundleID isEqual:@"com.bumble.app"]
                  && [touches isEqual:(@[@"320 to 560", @"Bumble", @"30,140"])], @"search for it");
    onTap = ^{ apps = @[@"com.apple.Spotlight", @"com.apple.springboard"]; };
    apps = @[@"com.apple.springboard"];
    NSCAssert([driver find:@"Bumbl"] == PhoneResultMissing, @"never the closest name");
    [touches removeAllObjects];
    searchField.hasKeyboardFocus = NO;
    focusAfterReads = 0;
    apps = @[@"com.apple.Spotlight", @"com.apple.springboard"];
    NSCAssert([driver find:@"Bumbl"] == PhoneResultLaunchFailed && !touches.count
              && [driver.stage containsString:@"ready"], @"no typing until Spotlight has focus");
    searchField.hasKeyboardFocus = YES;
    searchField.elementType = 50;
    NSCAssert([driver find:@"Bumbl"] == PhoneResultLaunchFailed && !touches.count, @"never type into a password field");

    // iOS 27.3 on a Duo: "Search or Ask". It can belong to another of Apple's apps, or not be listed in front at all.
    // Its box still carries Spotlight's name.
    searchField.elementType = 49;
    searchField.identifier = @"SpotlightSearchField";
    searchField.placeholderValue = @"Search or Ask";
    searchField.value = @"";
    searchNotes = [NSMutableArray new];
    readFrom = [NSMutableArray new];
    typedIn = [NSMutableArray new];
    gone = Search;
    searchHost = @"com.apple.ask";
    icon.frame = CGRectZero;
    apps = @[HomeScreen];
    [touches removeAllObjects];
    onTap = ^{
        BOOL searching = [apps.firstObject isEqual:@"com.apple.ask"];
        apps = searching ? @[@"com.bumble.app"] : @[@"com.apple.ask", HomeScreen];
        icon.frame = CGRectMake(0, 100, 60, 80);
    };
    NSCAssert([driver find:@"Bumble"] == PhoneResultDone && [driver.bundleID isEqual:@"com.bumble.app"]
                  && [touches isEqual:(@[@"320 to 560", @"Bumble", @"30,140"])]
                  && [typedIn isEqual:@[@"com.apple.ask"]], @"search in another of Apple's apps");
    NSCAssert([searchNotes.lastObject isEqual:@"typing in com.apple.ask"]
              && [searchNotes[searchNotes.count - 2] hasPrefix:@"iOS lists in front: com.apple.ask, com.apple.springboard; "
                                                                "com.apple.ask in front, focused: type 49 named “SpotlightSearchField”, "
                                                                "showing “Search or Ask”"], @"note where search was");

    // Still open, with an old query, and the Home Screen's icon underneath. Don't tap through it.
    searchField.value = @"Nonesuch";
    apps = @[@"com.apple.ask", HomeScreen];
    [touches removeAllObjects];
    [typedIn removeAllObjects];
    onTap = ^{ apps = @[@"com.bumble.app"]; };
    NSCAssert([driver find:@"Bumble"] == PhoneResultDone && [driver.bundleID isEqual:@"com.bumble.app"]
                  && [touches isEqual:(@[@"\b\b\b\b\b\b\b\b", @"Bumble", @"30,140"])]
                  && [typedIn isEqual:(@[@"com.apple.ask", @"com.apple.ask"])], @"already open in another of Apple's apps");

    // Spotlight's own box needs no name, and takes a moment to get the keyboard.
    gone = nil;
    focusAfterReads = 3;
    searchField.hasKeyboardFocus = NO;
    searchHost = Search;
    searchField.identifier = @"";
    searchField.value = @"";
    icon.frame = CGRectZero;
    apps = @[HomeScreen];
    [touches removeAllObjects];
    [typedIn removeAllObjects];
    onTap = ^{
        if (touches.count > 1) apps = @[@"com.bumble.app"];
        icon.frame = CGRectMake(0, 100, 60, 80);
    };
    NSCAssert([driver find:@"Bumble"] == PhoneResultDone && [driver.bundleID isEqual:@"com.bumble.app"]
                  && [touches isEqual:(@[@"320 to 560", @"Bumble", @"30,140"])]
                  && [typedIn isEqual:@[Search]], @"search iOS doesn't list in front");
    for (NSString *note in searchNotes) NSCAssert(![note containsString:@"lists in front: com.apple.springboard, com"], @"only what iOS lists");

    // Still open, unlisted, with an old query.
    searchField.value = @"Nonesuch";
    apps = @[HomeScreen];
    [touches removeAllObjects];
    [typedIn removeAllObjects];
    onTap = ^{ apps = @[@"com.bumble.app"]; };
    NSCAssert([driver find:@"Bumble"] == PhoneResultDone && [driver.bundleID isEqual:@"com.bumble.app"]
                  && [touches isEqual:(@[@"\b\b\b\b\b\b\b\b", @"Bumble", @"30,140"])]
                  && [typedIn isEqual:(@[Search, Search])], @"already open, unlisted");

    // Another app's focused field is never taken for search, even one that says Search or carries Spotlight's name.
    // Nor is another app's screen read, and nothing about either goes into the reply.
    gone = Search;
    icon.frame = CGRectZero;
    searchField.value = @"Kate's secret";
    for (NSString *host in @[@"com.example.notes", @"com.apple.Passwords", @"com.apple.mobilenotes"]) {
        BOOL apple = [host isEqual:@"com.apple.mobilenotes"];
        searchHost = host;
        searchField.identifier = apple ? @"" : @"SpotlightSearchField";
        searchField.placeholderValue = apple ? @"Search" : @"Title";
        apps = @[HomeScreen];
        [touches removeAllObjects];
        [readFrom removeAllObjects];
        [typedIn removeAllObjects];
        [searchNotes removeAllObjects];
        onTap = ^{ apps = @[host, HomeScreen]; };
        NSString *notes = nil;
        NSCAssert([driver find:@"Bumble"] == PhoneResultLaunchFailed && [touches isEqual:@[@"320 to 560"]] && !typedIn.count
                      && [driver.stage isEqual:@"waiting for iOS’s search to be ready"], @"an unrelated field");
        notes = [searchNotes componentsJoinedByString:@"\n"];
        NSCAssert(![notes containsString:@"secret"] && ![notes containsString:@"Title"] && ![notes containsString:@"showing"],
                  @"no field's contents, and no placeholder unless it's search");
        NSCAssert([notes containsString:@"com.apple.Spotlight not in front"] && [searchNotes.lastObject hasPrefix:@"no search box after "],
                  @"Spotlight only asked, not listed");
        if (apple) {
            NSCAssert([notes containsString:@"com.apple.mobilenotes in front, focused: type 49 named “”"], @"say what Apple's field was");
        } else {
            NSCAssert(![readFrom containsObject:host] && ![notes containsString:host]
                      && [notes containsString:@"another app in front, not read"], @"never read another app");
        }
    }
    searchHost = nil;
    searchNotes = readFrom = typedIn = nil;
    gone = nil;
    searchField = nil;
    onTap = nil;
    apps = nil;
    shown.children = screen;

    __block PhoneResult threaded = PhoneResultUnreadable;
    InBackground(^{ threaded = [driver tap:items[2]]; });
    NSCAssert(threaded == PhoneResultDone, @"use other apps only from the main thread");
    tapThrows = YES;
    InBackground(^{ threaded = [driver tap:items[2]]; });
    NSCAssert(threaded == PhoneResultUncertain, @"report an interrupted tap across threads");
    tapThrows = NO;
    NSCAssert([driver stop] == PhoneResultDone && session.stops == 1, @"stop");
    NSCAssert([driver stop] == PhoneResultDone && session.stops == 1, @"stop once");
    NSCAssert([driver tap:items[2]] == PhoneResultSessionUnavailable, @"nothing after stopping");

    PhoneDriver *pushy = Drive(session, PushyApp.class);
    activations = 0;
    NSCAssert([pushy start] == PhoneResultDone && [pushy open:@"test"] == PhoneResultUnsupported && !activations,
              @"refuse to run if prompts could be answered for the user");
    [pushy stop];
}

void CheckPhoneControl(void) {
    NSCAssert(!OpenPhoneApp(@"invalid.bundle"), @"unexpected launch");
    TestSession *missing = [TestSession new];
    NSCAssert([Drive(missing, FakeApp.class) start] == PhoneResultNoCleanup && missing.starts == 0, @"no safe stop");
    WithDirectStop *direct = [WithDirectStop new];
    PhoneDriver *denied = Drive(direct, FakeApp.class);
    NSCAssert([denied start] == PhoneResultDenied && [denied stop] == PhoneResultDone && direct.stops == 0, @"denied");
    direct.allow = YES;
    direct.failStop = YES;
    PhoneDriver *unstoppable = Drive(direct, FakeApp.class);
    NSCAssert([unstoppable start] == PhoneResultDone && [unstoppable stop] == PhoneResultCleanupFailed && direct.stops == 1,
              @"cleanup failure");
    WithProxy *proxy = [WithProxy new];
    proxy.allow = YES;
    PhoneDriver *remote = Drive(proxy, FakeApp.class);
    NSCAssert([remote start] == PhoneResultDone && remote.staysAwake && [remote stop] == PhoneResultDone && proxy.stops == 1, @"proxy cleanup");
    NSCAssert(proxy.confirmation > 0 && proxy.confirmation < 0.5, @"no long wait after each touch");

    CheckDriver();
    CheckScreens();
    CheckSearch();

    NSCAssert(!Configure((Class)NSObject.class), @"no configuration support");
    NSCAssert(Configure((Class)FakeConfiguration.class) && activeConfiguration.initializeForUITesting, @"UI testing on");
    FakeConfiguration *kept = activeConfiguration;
    NSCAssert(Configure((Class)FakeConfiguration.class) && activeConfiguration == kept, @"keep an active configuration");

    offered = direct;
    PhoneResult error;
    PhoneSession *first = Connect((Class)[TestSessions class], &error);
    NSCAssert(first && Connect((Class)[TestSessions class], &error) == first && opens == 1, @"reuse");
    direct.invalidate();
    offered = proxy;
    PhoneSession *second = Connect((Class)[TestSessions class], &error);
    NSCAssert(second && second.session == (id)proxy && opens == 2 && !second.invalidated, @"reopen");
    proxy.invalidate();
    for (int round = 1; round <= 2; ++round) {
        WithLink *client = [WithLink new];
        client.connection = [TestLink new];
        client.allow = YES;
        offered = client;
        PhoneSession *reopened = Connect((Class)[TestSessions class], &error);
        NSCAssert(reopened.reopened && !reopened.invalidated, @"fresh connection");
        client.connection.notify = client.invalidate;
        void (^restore)(void) = Replace(TestSessions.class, (Class)FakeDevice.class, reopened);
        NSCAssert(restore && [TestSessions sharedSession] == client && deviceSession == client, @"correct session");
        NSCAssert(!Replace(TestSessions.class, (Class)FakeDevice.class, reopened), @"one replacement at a time");
        PhoneDriver *driver = Prepared(FakeApp.class, reopened);
        NSCAssert([driver start] == PhoneResultDone && [driver stop] == PhoneResultDone, @"run");
        NSCAssert(client.starts == 1 && client.connection.requests == 1 && reopened.invalidated, @"confirmed close");
        restore();
        NSCAssert([[TestSessions sharedSession] isEqual:@"closed"], @"getter restored");
    }

    WithLink *silent = [WithLink new];
    silent.connection = [TestLink new];
    silent.allow = YES;
    offered = silent;
    PhoneSession *timedOut = Connect((Class)[TestSessions class], &error);
    direct.invalidate();
    PhoneDriver *open = Prepared(FakeApp.class, timedOut);
    NSCAssert([open start] == PhoneResultDone && [open stop] == PhoneResultCleanupFailed,
              @"an old callback must not confirm a new close");
    NSCAssert(!Connect((Class)[TestSessions class], &error) && error == PhoneResultCleanupFailed, @"block until closed");
    silent.invalidate();
    stall = YES;
    NSCAssert(!Connect((Class)[TestSessions class], &error) && error == PhoneResultSessionTimeout, @"timeout");
}

#if TARGET_OS_OSX
int main(void) {
    @autoreleasepool {
        CheckPhoneControl();
        puts("Phone session checks passed");
    }
}
#endif

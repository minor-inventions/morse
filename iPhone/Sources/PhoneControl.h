#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, PhoneResult) {
    PhoneResultDone,
    // The control or the app isn't in front any more. Nothing was touched.
    PhoneResultMissing, PhoneResultLeft,
    // It's listed, but scrolled away or behind something. Nothing was touched.
    PhoneResultHidden,
    // iOS is asking the user something on top of the app. Only they may answer it.
    PhoneResultPrompt,
    // A touch may have landed. Never repeat it.
    PhoneResultUncertain,
    PhoneResultLaunchFailed, PhoneResultUnreadable,
    PhoneResultImageUnavailable, PhoneResultSessionUnavailable, PhoneResultSessionTimeout,
    PhoneResultUnsupported, PhoneResultNoCleanup, PhoneResultDenied, PhoneResultReopenFailed,
    PhoneResultCleanupFailed,
    // Another app came forward after a tap. Get consent before reading it.
    PhoneResultChangedApp
};

NS_ASSUME_NONNULL_BEGIN

/// Pass only an identifier from Morse's own list of apps, never a model's text.
BOOL OpenPhoneApp(NSString *bundleID);

/// One element of another app's screen, as XCTest describes it.
NS_SWIFT_SENDABLE
@interface PhoneItem : NSObject
@property (nonatomic, readonly) NSUInteger type;
@property (nonatomic, readonly, copy) NSString *label, *value, *hint, *identifier;
@property (nonatomic, readonly) CGRect frame;
@property (nonatomic, readonly) BOOL enabled, selected, focused;
/// Where the element containing this one is in the same list, or -1.
@property (nonatomic, readonly) NSInteger parent;
- (instancetype)initWithType:(NSUInteger)type label:(NSString *)label hint:(NSString *)hint
                  identifier:(NSString *)identifier frame:(CGRect)frame;
@end

/// Reads and touches one app at a time through iOS's UI testing service. Every call blocks:
/// use one thread, never the main one. Always stop what you start.
NS_SWIFT_SENDABLE
@interface PhoneDriver : NSObject
/// Whether Apple's developer image is there to use. Starts nothing.
+ (BOOL)imageReady;
- (PhoneResult)start;
- (PhoneResult)open:(NSString *)bundleID;
/// Opens any installed app by its exact name, through iOS's own search. Missing if there's none.
- (PhoneResult)find:(NSString *)name;
/// The app being read and touched. Check for PhoneResultChangedApp before continuing in another app.
@property (nonatomic, readonly, nullable, copy) NSString *bundleID;
/// Whether iOS agreed to keep Morse running behind other apps until it stops.
@property (nonatomic, readonly) BOOL staysAwake;
/// Everything on screen, parents first. Nil if it can't be read.
- (nullable NSArray<PhoneItem *> *)look:(PhoneResult *)result;
/// A UIImage of the app, or nil.
- (nullable id)picture;
/// Which way the app in the last picture faces on a folding iPhone, as a UIInterfaceOrientation. The picture
/// itself can say the wrong one. 0 on other iPhones.
@property (nonatomic, readonly) NSInteger facing;
- (PhoneResult)tap:(PhoneItem *)item;
/// Points from the app's top left.
- (PhoneResult)tapPoint:(CGPoint)point;
/// Touch and hold, for a menu.
- (PhoneResult)hold:(PhoneItem *)item;
/// Across the item's row, for the buttons behind it or the next page.
- (PhoneResult)swipe:(PhoneItem *)item left:(BOOL)left;
/// A picker wheel to one of its values, or a slider to a percentage.
- (PhoneResult)set:(PhoneItem *)item to:(NSString *)value;
- (PhoneResult)type:(NSString *)text into:(PhoneItem *)item replacing:(BOOL)replacing;
- (PhoneResult)pressReturnIn:(PhoneItem *)item;
- (PhoneResult)scrollDown:(BOOL)down;
/// May be called from any thread. Prevents new input while the current call unwinds.
/// The driver still needs stop on its queue to close the session.
- (void)cancel;
- (PhoneResult)stop;
/// What iOS said when something last failed. Never include this in the planner, history or Live Activity.
@property (nonatomic, readonly, nullable, copy) NSString *problem;
/// How far the last app search got.
@property (nonatomic, readonly, nullable, copy) NSString *stage;
@end

NS_ASSUME_NONNULL_END

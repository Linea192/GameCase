//
//  SideStoreHooks.m
//  LiveContainer
//
//  Created by s s on 2026/8/6.
//
#include "../LiveContainer/utils.h"
#include "../LiveContainer/LCSharedUtils.h"
#include "XPCServer.h"
#import <sys/sysctl.h>
@import UserNotifications;
@import UIKit;

@interface LCAuthorizedNotificationSettings : UNNotificationSettings
@end

@implementation LCAuthorizedNotificationSettings

- (UNAuthorizationStatus)authorizationStatus {
    return UNAuthorizationStatusAuthorized;
}

@end

static NSMutableDictionary<NSString *, UIWindow *> *SSVersionWindows;
static id SSSceneObserver;

@interface PassthroughWindow : UIWindow
@end

@implementation PassthroughWindow

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event
{
    return nil;
}

@end

#pragma mark - Version footer visibility (My Apps tab only)

// The version footer is only shown while the embedded SideStore's
// "My Apps" tab is selected; it hides on the other four tabs. The tab is
// identified by view-controller class (MyAppsViewController), never by tab
// index, so a tab reorder cannot break the detection.
static void *SSFooterTabObservationContext = &SSFooterTabObservationContext;
static UITabBarController *SSObservedTabBarController;
static NSTimer *SSFooterVisibilityTimer;

static void SSUpdateVersionWindowVisibility(void);

@interface SSVersionFooterObserver : NSObject
@end

@implementation SSVersionFooterObserver

- (void)observeValueForKeyPath:(NSString *)keyPath
                      ofObject:(id)object
                        change:(NSDictionary *)change
                       context:(void *)context
{
    if (context == SSFooterTabObservationContext) {
        SSUpdateVersionWindowVisibility();
    } else {
        [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
    }
}

- (void)ssFooterVisibilityTimerFired:(NSTimer *)timer
{
    SSUpdateVersionWindowVisibility();
}

@end

static SSVersionFooterObserver *SSSharedFooterObserver(void)
{
    static SSVersionFooterObserver *observer;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        observer = [SSVersionFooterObserver new];
    });
    return observer;
}

static BOOL SSSubtreeContainsClass(UIViewController *viewController, Class cls)
{
    if (!viewController || !cls) {
        return NO;
    }
    if ([viewController isKindOfClass:cls]) {
        return YES;
    }
    for (UIViewController *child in viewController.childViewControllers) {
        if (SSSubtreeContainsClass(child, cls)) {
            return YES;
        }
    }
    return SSSubtreeContainsClass(viewController.presentedViewController, cls);
}

static void SSCollectTabBarControllers(UIViewController *viewController,
                                       NSMutableArray<UITabBarController *> *out)
{
    if (!viewController) {
        return;
    }
    if ([viewController isKindOfClass:UITabBarController.class]) {
        [out addObject:(UITabBarController *)viewController];
    }
    for (UIViewController *child in viewController.childViewControllers) {
        SSCollectTabBarControllers(child, out);
    }
    SSCollectTabBarControllers(viewController.presentedViewController, out);
}

// The embedded SideStore's tab bar controller is the one whose tabs contain
// a MyAppsViewController; any other tab bar controller in the scene is not
// SideStore's and is ignored.
static UITabBarController *SSFindSideStoreTabBarController(UIWindowScene *windowScene)
{
    Class myAppsClass = PrivClass(MyAppsViewController);
    if (!myAppsClass) {
        return nil;
    }
    for (UIWindow *window in windowScene.windows) {
        if ([window isKindOfClass:PassthroughWindow.class]) {
            continue;
        }
        NSMutableArray<UITabBarController *> *candidates = [NSMutableArray array];
        SSCollectTabBarControllers(window.rootViewController, candidates);
        for (UITabBarController *tabBarController in candidates) {
            for (UIViewController *tab in tabBarController.viewControllers) {
                if (SSSubtreeContainsClass(tab, myAppsClass)) {
                    return tabBarController;
                }
            }
        }
    }
    return nil;
}

static BOOL SSIsMyAppsTabSelected(UITabBarController *tabBarController)
{
    Class myAppsClass = PrivClass(MyAppsViewController);
    if (!tabBarController || !myAppsClass) {
        return NO;
    }
    UIViewController *selected = tabBarController.selectedViewController;
    if (!selected && tabBarController.selectedIndex < tabBarController.viewControllers.count) {
        selected = tabBarController.viewControllers[tabBarController.selectedIndex];
    }
    return SSSubtreeContainsClass(selected, myAppsClass);
}

static void SSSetObservedTabBarController(UITabBarController *tabBarController)
{
    if (SSObservedTabBarController == tabBarController) {
        return;
    }
    if (SSObservedTabBarController) {
        [SSObservedTabBarController removeObserver:SSSharedFooterObserver()
                                        forKeyPath:@"selectedViewController"
                                           context:SSFooterTabObservationContext];
        [SSObservedTabBarController removeObserver:SSSharedFooterObserver()
                                        forKeyPath:@"selectedIndex"
                                           context:SSFooterTabObservationContext];
        SSObservedTabBarController = nil;
    }
    if (tabBarController) {
        // Held strongly so the KVO registration can never outlive the
        // observed object; the reconciliation pass below drops the reference
        // as soon as the controller is no longer the live one, so this
        // cannot pin SideStore's UI after it goes away.
        SSObservedTabBarController = tabBarController;
        [tabBarController addObserver:SSSharedFooterObserver()
                           forKeyPath:@"selectedViewController"
                              options:0
                              context:SSFooterTabObservationContext];
        [tabBarController addObserver:SSSharedFooterObserver()
                           forKeyPath:@"selectedIndex"
                              options:0
                              context:SSFooterTabObservationContext];
    }
}

static void SSUpdateVersionWindowVisibility(void)
{
    if (SSVersionWindows.count == 0) {
        return;
    }
    UITabBarController *tabBarController = nil;
    for (UIWindow *window in SSVersionWindows.allValues) {
        UIWindowScene *windowScene = window.windowScene;
        if ([windowScene isKindOfClass:UIWindowScene.class]) {
            tabBarController = SSFindSideStoreTabBarController(windowScene);
            if (tabBarController) {
                break;
            }
        }
    }
    // If SideStore rebuilt its view hierarchy (or its UI went away), the
    // previously observed controller is stale: detach from it and attach to
    // the current one instead.
    if (SSObservedTabBarController != tabBarController) {
        SSSetObservedTabBarController(tabBarController);
    }
    BOOL myAppsSelected = SSIsMyAppsTabSelected(tabBarController);
    for (UIWindow *window in SSVersionWindows.allValues) {
        if (window.hidden == myAppsSelected) {
            window.hidden = !myAppsSelected;
        }
    }
}

static void SSEnsureFooterVisibilityTracking(void)
{
    if (SSFooterVisibilityTimer) {
        return;
    }
    // KVO on the tab bar controller gives instant updates on tab switches;
    // this timer is the reconciliation fallback: it picks up the controller
    // when SideStore's UI appears after the footer window was installed,
    // and re-attaches if SideStore rebuilds its view hierarchy.
    SSFooterVisibilityTimer = [NSTimer timerWithTimeInterval:0.5
                                                      target:SSSharedFooterObserver()
                                                    selector:@selector(ssFooterVisibilityTimerFired:)
                                                    userInfo:nil
                                                     repeats:YES];
    [NSRunLoop.mainRunLoop addTimer:SSFooterVisibilityTimer forMode:NSRunLoopCommonModes];
}

@implementation UNUserNotificationCenter(SideStoreHooks)

- (void)lc_addNotificationRequest:(UNNotificationRequest*)request
            withCompletionHandler:(void (^)(NSError* error))completionHandler {
    LiveProcessSideStoreHandler* handler = [PrivClass(LiveProcessSideStoreHandler) shared];
    [handler.server addNotificationRequest:request];
    if (completionHandler) {
        completionHandler(nil);
    }
}

- (void)lc_removePendingNotificationRequestsWithIdentifiers:(NSArray<NSString*>*)identifiers {
    LiveProcessSideStoreHandler* handler = [PrivClass(LiveProcessSideStoreHandler) shared];
    [handler.server removePendingNotificationRequestsWithIdentifiers:identifiers];
}

- (void)lc_getNotificationSettingsWithCompletionHandler:(void (^)(UNNotificationSettings* settings))completionHandler {
    if (!completionHandler) {
        return;
    }

    UNNotificationSettings* settings = class_createInstance(LCAuthorizedNotificationSettings.class, 0);
    completionHandler(settings);
}

@end

@implementation NSBundle(SideStoreHooks)

+ (NSString*)hook_appbundleIdentifier {
    return @"com.tiaoge.gamecase";
}

+ (NSString*)hook_storeAppBundleIdentifier {
    return @"com.tiaoge.gamecase";
}

- (NSString*)hook_altstoreAppGroup {
    return LCSharedUtils.appGroupID;
}

+ (NSString*)hook_baseAltStoreAppGroupID {
    return @"group.com.SideStore.SideStore";
}

+ (NSBundle*)hook_activeBundle {
    if (!NSUserDefaults.isLiveProcess) return NSUserDefaults.lcMainBundle;
    
    static NSBundle* lcAppBundle = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        lcAppBundle = [NSBundle bundleWithURL: NSUserDefaults.lcMainBundle.bundleURL.URLByDeletingLastPathComponent.URLByDeletingLastPathComponent];
    });
    return lcAppBundle;
}

@end

NSURL* SideStoreSource_hook_altStoreSourceURL(id self, SEL cmd) {
    static NSURL* sourceURL = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sourceURL = [NSURL URLWithString:@"https://github.com/Tiaoge-tou/GameCase/releases/latest/download/apps_ss_lc.json"];
    });
    return sourceURL;
}
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wundeclared-selector"
void (*SideStoreMyAppsViewController_orig_viewDidload)(UICollectionViewController* self, SEL cmd) = nil;
void SideStoreMyAppsViewController_hook_viewDidload(UICollectionViewController* self, SEL cmd) {
    if(!SideStoreMyAppsViewController_orig_viewDidload) return;
    SideStoreMyAppsViewController_orig_viewDidload(self, cmd);
    
    UIImage *escapeImage = [UIImage systemImageNamed:@"escape"];
    UIBarButtonItem *escapeItem = [[UIBarButtonItem alloc] initWithImage:escapeImage
                                                                   style:UIBarButtonItemStylePlain
                                                                  target:self
                                                                  action:@selector(escapeButtonTapped:)];
        
    NSMutableArray* oldToolBarItems = [self.navigationItem.leftBarButtonItems mutableCopy];
    [oldToolBarItems addObject:escapeItem];
    self.navigationItem.leftBarButtonItems = oldToolBarItems;
}

void SideStoreMyAppsViewController_hook_escapeButtonTapped(UICollectionViewController* self, SEL cmd, id target) {
    [LCSharedUtils launchToGuestAppWithClassicMode:0];
}





static void SSInstallVersionWindow(UIWindowScene *windowScene)
{
    NSString *identifier = windowScene.session.persistentIdentifier;
    if (identifier.length == 0 || SSVersionWindows[identifier] != nil) {
        return;
    }
    
    
    NSString* LCVersion = [NSString stringWithFormat:@"%@-%@",
                         NSUserDefaults.lcMainBundle.infoDictionary[@"CFBundleShortVersionString"],
                         NSUserDefaults.lcMainBundle.infoDictionary[@"LCVersionInfo"]];
    
    NSString* SSVersion = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    
    NSString *osVersion = [[UIDevice currentDevice] systemVersion];
    size_t size = 32;
    char iosBuild[32];
    sysctlbyname("kern.osversion", iosBuild, &size, NULL, 0);
    bool isPhone = UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone;
    NSString* allVersionString = [NSString stringWithFormat:isPhone ? @"LC %@, SS %@\niOS %@ (%s)" : @"LC %@, SS %@, iOS %@ (%s)", LCVersion, SSVersion, osVersion, iosBuild];

    UILabel* versionLabel = [UILabel new];
    versionLabel.translatesAutoresizingMaskIntoConstraints = NO;
    versionLabel.font = [UIFont systemFontOfSize:9 weight:UIFontWeightRegular];
    versionLabel.textColor = UIColor.labelColor;
    versionLabel.textAlignment = NSTextAlignmentCenter;
    versionLabel.userInteractionEnabled = NO;
    versionLabel.text = allVersionString;
    versionLabel.numberOfLines = 0;
    versionLabel.lineBreakMode = NSLineBreakByWordWrapping;
    
    UIViewController *rootController = [[UIViewController alloc] init];
    rootController.view.backgroundColor = UIColor.clearColor;
    [rootController.view addSubview:versionLabel];
    
    if(windowScene.keyWindow.safeAreaInsets.bottom == 0) {
        // old devices with no bottom safe area
        [NSLayoutConstraint activateConstraints:@[
            [versionLabel.centerXAnchor constraintEqualToAnchor:rootController.view.centerXAnchor],
            [versionLabel.topAnchor constraintEqualToAnchor: rootController.view.safeAreaLayoutGuide.topAnchor]
        ]];
    } else {
        // new devices
        // On phones the embedded SideStore's floating tab bar capsule starts
        // ~50pt above the safe-area bottom, so ending the label inside the
        // safe area (+22) printed its first line across the capsule's lower
        // half. End the label above the capsule instead: the 50pt capsule
        // offset plus 6pt of clearance.
        [NSLayoutConstraint activateConstraints:@[
            [versionLabel.centerXAnchor constraintEqualToAnchor:rootController.view.centerXAnchor],
            [versionLabel.bottomAnchor constraintEqualToAnchor: rootController.view.safeAreaLayoutGuide.bottomAnchor
                                                      constant: isPhone ? -56 : 0]
        ]];
    }
    PassthroughWindow *window = [[PassthroughWindow alloc] initWithWindowScene:windowScene];

    window.rootViewController = rootController;
    window.backgroundColor = UIColor.clearColor;

    window.windowLevel = UIWindowLevelAlert;

    SSVersionWindows[identifier] = window;

    // Start hidden; the visibility pass reveals the footer only while
    // SideStore's My Apps tab is selected (initial state follows whichever
    // tab SideStore opens on), and tracking keeps it following tab switches.
    window.hidden = YES;
    SSEnsureFooterVisibilityTracking();
    SSUpdateVersionWindowVisibility();
}


void installSideStoreHooks(void) {

    swizzleClassMethod(NSBundle.class, @selector(appbundleIdentifier), @selector(hook_appbundleIdentifier));
    swizzleClassMethod(NSBundle.class, @selector(storeAppBundleIdentifier), @selector(hook_storeAppBundleIdentifier));
    swizzle(NSBundle.class, @selector(altstoreAppGroup), @selector(hook_altstoreAppGroup));
    swizzleClassMethod(NSBundle.class, @selector(activeBundle), @selector(hook_activeBundle));
    swizzleClassMethod(NSBundle.class, @selector(baseAltStoreAppGroupID), @selector(hook_baseAltStoreAppGroupID));
    
    // replace altStoreSourceURL
    Method altStoreSourceURLMethod = class_getClassMethod(PrivClass(Source), @selector(altStoreSourceURL));
    method_setImplementation(altStoreSourceURLMethod, (IMP)SideStoreSource_hook_altStoreSourceURL);
    
    if (!NSUserDefaults.isLiveProcess) {
        // add escape button
        Method viewDidLoadMethod = class_getInstanceMethod(PrivClass(MyAppsViewController), @selector(viewDidLoad));
        SideStoreMyAppsViewController_orig_viewDidload = (void (*)(UICollectionViewController *, SEL))method_getImplementation(viewDidLoadMethod);
        method_setImplementation(viewDidLoadMethod, (IMP)SideStoreMyAppsViewController_hook_viewDidload);
        class_addMethod(PrivClass(MyAppsViewController), @selector(escapeButtonTapped:), (IMP)SideStoreMyAppsViewController_hook_escapeButtonTapped, "v@:@");
        
        // add version number
        SSVersionWindows = [NSMutableDictionary dictionary];

        SSSceneObserver =
        [NSNotificationCenter.defaultCenter addObserverForName:UISceneDidActivateNotification
                                                        object:nil
                                                         queue:NSOperationQueue.mainQueue
                                                    usingBlock:^(NSNotification *notification) {
            UIScene *scene = notification.object;
            
            if ([scene isKindOfClass:UIWindowScene.class]) {
                SSInstallVersionWindow((UIWindowScene *)scene);
            }
        }];
        
        
        
    }
    

}
#pragma clang diagnostic pop

void installSideStoreNotificationHooks(void) {
    swizzle(UNUserNotificationCenter.class,
            @selector(addNotificationRequest:withCompletionHandler:),
            @selector(lc_addNotificationRequest:withCompletionHandler:));
    swizzle(UNUserNotificationCenter.class,
            @selector(removePendingNotificationRequestsWithIdentifiers:),
            @selector(lc_removePendingNotificationRequestsWithIdentifiers:));
    swizzle(UNUserNotificationCenter.class,
            @selector(getNotificationSettingsWithCompletionHandler:),
            @selector(lc_getNotificationSettingsWithCompletionHandler:));
}

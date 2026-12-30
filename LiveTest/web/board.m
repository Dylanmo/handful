// Loaded into the test browser only (DYLD_INSERT_LIBRARIES): it gets a clipboard of its own, so a real paste can be tested while your clipboard stays yours.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

static NSString *mine;
@implementation NSPasteboard (HandfulTest)
+ (NSPasteboard *)handful_general { return [NSPasteboard handful_named:mine]; }
+ (NSPasteboard *)handful_named:(NSPasteboardName)n { return [NSPasteboard handful_named:[n isEqualToString:NSPasteboardNameGeneral] ? mine : n]; }      // after the swap this is the system's own
@end

// The test browser opens no window, takes no place in the Dock and can never come to the front: you can go on working.
@implementation NSApplication (HandfulTest)
- (BOOL)handful_policy:(NSApplicationActivationPolicy)p { return [self handful_policy:NSApplicationActivationPolicyProhibited]; }
@end

__attribute__((constructor)) static void swap(void) {
    const char *n = getenv("HANDFUL_BOARD");
    if (!n) return;
    mine = [[NSString alloc] initWithUTF8String:n];
    method_exchangeImplementations(class_getClassMethod(NSPasteboard.class, @selector(generalPasteboard)), class_getClassMethod(NSPasteboard.class, @selector(handful_general)));
    method_exchangeImplementations(class_getClassMethod(NSPasteboard.class, @selector(pasteboardWithName:)), class_getClassMethod(NSPasteboard.class, @selector(handful_named:)));
    method_exchangeImplementations(class_getInstanceMethod(NSApplication.class, @selector(setActivationPolicy:)), class_getInstanceMethod(NSApplication.class, @selector(handful_policy:)));
    [NSNotificationCenter.defaultCenter addObserverForName:NSApplicationWillFinishLaunchingNotification object:nil queue:nil usingBlock:^(NSNotification *note) { [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited]; }];
}

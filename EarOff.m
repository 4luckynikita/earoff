#import <Cocoa/Cocoa.h>
#import <IOBluetooth/IOBluetooth.h>

static id value(AXUIElementRef element, CFStringRef key) {
    CFTypeRef result = NULL;
    AXUIElementCopyAttributeValue(element, key, &result);
    return CFBridgingRelease(result);
}

static BOOL matches(AXUIElementRef element, NSString *text) {
    for (NSString *key in @[@"AXTitle", @"AXDescription", @"AXValue"]) {
        if ([value(element, (__bridge CFStringRef)key) isEqual:text]) return YES;
    }
    return NO;
}

// A sidebar row can have its label on a nested text element.
static id findElement(AXUIElementRef root, NSString *role, NSString *label, int depth) {
    if (!root || depth <= 0) return nil;
    BOOL target = !role || [value(root, kAXRoleAttribute) isEqual:role];
    if (target && matches(root, label)) return (__bridge id)root;
    // System Settings links each switch to a separate text label.
    if (target && [role isEqual:@"AXCheckBox"]) {
        id title = value(root, kAXTitleUIElementAttribute);
        if (title && matches((__bridge AXUIElementRef)title, label)) return (__bridge id)root;
    }
    for (id child in value(root, kAXChildrenAttribute)) {
        id found = findElement((__bridge AXUIElementRef)child, target ? nil : role, label, depth-1);
        if (found) return target ? (__bridge id)root : found;
    }
    return nil;
}

static void disableDetection(NSRunningApplication *app, IOBluetoothDevice *device, NSString *name) {
    AXUIElementRef settings = AXUIElementCreateApplication(app.processIdentifier);
    AXUIElementSetMessagingTimeout(settings, 1);
    NSString *stage = @"window";
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:25];
    NSDate *retry = NSDate.distantPast;
    BOOL pressed = NO;
    while (deadline.timeIntervalSinceNow > 0) {
        [NSThread sleepForTimeInterval:0.35];
        id window = [value(settings, kAXWindowsAttribute) firstObject];
        AXUIElementRef win = (__bridge AXUIElementRef)window;
        if (!win) continue;
        if (!findElement(win, @"AXTextField", name, 12)) {
            if (pressed || retry.timeIntervalSinceNow > 0) continue;
            stage = @"sidebar";
            id row = findElement(win, @"AXRow", name, 12);
            if (!row) continue;
            AXUIElementRef item = (__bridge AXUIElementRef)row;
            AXUIElementSetAttributeValue(item, kAXSelectedAttribute, kCFBooleanTrue);
            retry = [NSDate dateWithTimeIntervalSinceNow:3];
            stage = @"device page";
            continue;
        }
        stage = pressed ? @"verify off" : @"switch";
        id toggle = findElement(win, @"AXCheckBox", @"Automatic Ear Detection", 12);
        if (!toggle) continue;
        AXUIElementRef control = (__bridge AXUIElementRef)toggle;
        id state = value(control, kAXValueAttribute);
        if ([state isEqual:@0]) {
            stage = nil;
            NSLog(@"Ear detection confirmed off, pressed=%d", pressed);
            break;
        }
        if (!pressed && [state isEqual:@1]) {
            __block BOOL connected;
            dispatch_sync(dispatch_get_main_queue(), ^{ connected = device.isConnected; });
            if (!connected) break;
            AXError error = AXUIElementPerformAction(control, kAXPressAction);
            pressed = YES;
            if (error) NSLog(@"Switch press returned %d", error);
        }
    }
    if (stage) NSLog(@"Could not confirm off at %@", stage);
    CFRelease(settings);
}

@interface EarOff : NSObject
@end

@implementation EarOff
+ (void)connected:(IOBluetoothUserNotification *)note device:(IOBluetoothDevice *)device {
    // Wait for the AirPods sidebar entry to appear after Bluetooth connects.
    [self cancelPreviousPerformRequestsWithTarget:self selector:@selector(check:) object:device];
    [self performSelector:@selector(check:) withObject:device afterDelay:2];
}
+ (void)check:(IOBluetoothDevice *)device {
    if (!device.isConnected) return;
    NSString *name = device.name;
    if (![name localizedCaseInsensitiveContainsString:@"AirPods"]) return;
    if (!AXIsProcessTrusted()) { NSLog(@"Accessibility access required"); return; }
    NSWorkspace *workspace = NSWorkspace.sharedWorkspace;
    NSURL *url = [workspace URLForApplicationWithBundleIdentifier:@"com.apple.systempreferences"];
    if (!url) return;
    NSWorkspaceOpenConfiguration *config = NSWorkspaceOpenConfiguration.configuration;
    config.activates = NO;
    config.hides = [NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.apple.systempreferences"].count == 0;
    [workspace openApplicationAtURL:url configuration:config completionHandler:^(NSRunningApplication *app, NSError *error) {
        if (!app) { NSLog(@"Settings launch failed: %@", error); return; }
        static dispatch_queue_t queue;
        static dispatch_once_t once;
        dispatch_once(&once, ^{ queue = dispatch_queue_create("local.EarOff.settings", DISPATCH_QUEUE_SERIAL); });
        dispatch_async(queue, ^{ disableDetection(app, device, name); });
    }];
}
@end

int main(void) {
    @autoreleasepool {
        if (![IOBluetoothDevice registerForConnectNotifications:EarOff.class
                     selector:@selector(connected:device:)]) return 1;
        for (IOBluetoothDevice *device in IOBluetoothDevice.pairedDevices)
            if (device.isConnected) [EarOff connected:nil device:device];
        [NSRunLoop.mainRunLoop run];
    }
}

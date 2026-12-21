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

static id findElement(AXUIElementRef root, NSString *role, int depth, BOOL (^match)(AXUIElementRef)) {
    if (!root || depth <= 0) return nil;
    if ([value(root, kAXRoleAttribute) isEqual:role] && match(root)) return (__bridge id)root;
    for (id child in value(root, kAXChildrenAttribute)) {
        id found = findElement((__bridge AXUIElementRef)child, role, depth - 1, match);
        if (found) return found;
    }
    return nil;
}

static void disableDetection(NSRunningApplication *app, IOBluetoothDevice *device, NSString *identifier) {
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
        // Bluetooth can report a generic name while Settings shows the saved name.
        stage = @"sidebar";
        __block NSString *name = nil;
        id row = findElement(win, @"AXRow", 12, ^BOOL(AXUIElementRef item) {
            id text = findElement(item, @"AXStaticText", 4, ^BOOL(AXUIElementRef label) {
                return [value(label, kAXIdentifierAttribute) isEqual:identifier];
            });
            if (!text) return NO;
            name = value((__bridge AXUIElementRef)text, kAXValueAttribute);
            return name.length > 0;
        });
        if (!row) continue;
        AXUIElementRef item = (__bridge AXUIElementRef)row;
        stage = @"device page";
        if (![value(item, kAXSelectedAttribute) isEqual:@1] ||
            !findElement(win, @"AXTextField", 12, ^BOOL(AXUIElementRef field) {
                return [value(field, kAXValueAttribute) isEqual:name];
            })) {
            if (pressed || retry.timeIntervalSinceNow > 0) continue;
            AXUIElementSetAttributeValue(item, kAXSelectedAttribute, kCFBooleanTrue);
            retry = [NSDate dateWithTimeIntervalSinceNow:3];
            continue;
        }
        stage = pressed ? @"verify off" : @"switch";
        id toggle = findElement(win, @"AXCheckBox", 12, ^BOOL(AXUIElementRef control) {
            NSString *label = @"Automatic Ear Detection";
            id title = value(control, kAXTitleUIElementAttribute);
            return matches(control, label) || (title && matches((__bridge AXUIElementRef)title, label));
        });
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
    if (![device.name localizedCaseInsensitiveContainsString:@"AirPods"]) return;
    NSString *identifier = [NSString stringWithFormat:@"com.apple.HeadphoneSettings*%@",
                            device.addressString.uppercaseString];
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
        dispatch_async(queue, ^{ disableDetection(app, device, identifier); });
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

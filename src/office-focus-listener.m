#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>
#import <IOKit/IOKitLib.h>
#import <IOKit/pwr_mgt/IOPM.h>
#import <Network/Network.h>
#import <Security/Security.h>
#import <os/log.h>

// Device events and delivery state transitions run on the main run loop.
static io_service_t powerRoot;
static NSNumber *lidOpen, *displayAwake, *unlocked;
static BOOL officeOn;
static NSTimer *pendingChange;
static NSString *deviceKey;
static NSURLSession *bark;
static NSNumber *accepted;
static NSURLSessionDataTask *inFlight;
static NSNumber *inFlightTarget;
static uint64_t requestGen;
static BOOL stopping;
static NSUInteger attempts, recoveryRounds;
static NSTimer *retry;
static nw_path_monitor_t pathMonitor;
static nw_path_status_t lastPathStatus = nw_path_status_invalid;
static CFAbsoluteTime lastRecoveryRetry;
static dispatch_source_t interruptSignal, terminateSignal;
static BOOL loginAgent;

static OSStatus keychain(BOOL store) {
    NSMutableDictionary *item = [@{(__bridge id)kSecClass:(__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService:@"local.office-focus-listener.bark",
        (__bridge id)kSecAttrAccount:@"device-key"} mutableCopy];
    if (store) {
        item[(__bridge id)kSecValueData] = [deviceKey dataUsingEncoding:NSUTF8StringEncoding];
        item[(__bridge id)kSecAttrLabel] = @"Office Focus Listener · Bark";
        return SecItemAdd((__bridge CFDictionaryRef)item, NULL);
    }
    item[(__bridge id)kSecReturnData] = @YES;
    CFTypeRef result = NULL;
    OSStatus status = SecItemCopyMatching((__bridge CFDictionaryRef)item, &result);
    if (status == errSecSuccess)
        deviceKey = [[NSString alloc] initWithData:CFBridgingRelease(result) encoding:NSUTF8StringEncoding];
    return status;
}

static void record(NSString *message) {
    if (loginAgent) {
        if ([message hasPrefix:@"ACCEPTED"] || [message hasPrefix:@"FAILED"] || [message hasPrefix:@"READY"] || [message hasPrefix:@"STOP"])
            os_log(OS_LOG_DEFAULT, "OfficeFocus %{public}@", message);
        return;
    }
    static NSISO8601DateFormatter *clock;
    if (!clock) {
        clock = [NSISO8601DateFormatter new];
        clock.formatOptions |= NSISO8601DateFormatWithFractionalSeconds;
        clock.timeZone = NSTimeZone.localTimeZone;
    }
    fprintf(stdout, "%s %s\n", [clock stringFromDate:NSDate.date].UTF8String, message.UTF8String);
    fflush(stdout);
}

static BOOL eligible(void) {
    return lidOpen.boolValue && displayAwake.boolValue && unlocked.boolValue;
}

static void cancelInFlight(void) {
    if (!inFlight) return;
    ++requestGen;
    [inFlight cancel];
    inFlight = nil;
    inFlightTarget = nil;
}

static void deliver(void) {
    NSNumber *target = @(officeOn);
    if (!bark || inFlight || retry) return;
    if ([target isEqual:accepted]) {
        if (stopping) CFRunLoopStop(CFRunLoopGetMain());
        return;
    }
    NSString *body = officeOn ? @"OFFICE_ON" : @"OFFICE_OFF";
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://api.day.app/push"]];
    req.HTTPMethod = @"POST";
    if (stopping) req.timeoutInterval = 3;
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:@{@"device_key":deviceKey, @"body":body, @"level":@"passive"}
                                                  options:0 error:nil];
    uint64_t gen = ++requestGen;
    inFlightTarget = target;
    ++attempts;
    record([@"SEND " stringByAppendingString:body]);
    inFlight = [bark dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [(NSHTTPURLResponse *)response statusCode];
        id payload = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSInteger code = [payload isKindOfClass:NSDictionary.class] ? [payload[@"code"] integerValue] : 0;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (gen != requestGen) return;
            inFlight = nil;
            inFlightTarget = nil;
            BOOL ok = !error && status == 200 && code == 200;
            accepted = ok ? target : nil;
            record([NSString stringWithFormat:@"%@ %@ HTTP=%ld Bark=%ld network=%ld",
                ok ? @"ACCEPTED" : @"FAILED", body, (long)status, (long)code, (long)error.code]);
            static const NSTimeInterval backoff[] = {2, 4, 8, 16, 30};
            static const NSUInteger maxBackoffs = sizeof(backoff) / sizeof(backoff[0]);
            if (ok || officeOn != target.boolValue) {
                deliver();
            } else if (!stopping && attempts > 0 && attempts <= maxBackoffs && (error || status == 429 || status >= 500)) {
                retry = [NSTimer scheduledTimerWithTimeInterval:backoff[attempts - 1] repeats:NO block:^(NSTimer *timer) {
                    retry = nil;
                    deliver();
                }];
            } else if (stopping) {
                CFRunLoopStop(CFRunLoopGetMain());
            }
        });
    }];
    [inFlight resume];
}

static void retryIfNeeded(BOOL fromNetwork, BOOL cameOnline) {
    if (stopping || !bark || inFlight) return;
    if ([@(officeOn) isEqual:accepted]) return;
    if (retry && !cameOnline) return;
    if (fromNetwork) {
        CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
        if (recoveryRounds >= 2 || now - lastRecoveryRetry < 15.0) return;
        ++recoveryRounds;
        lastRecoveryRetry = now;
    }
    [retry invalidate];
    retry = nil;
    attempts = 0;
    deliver();
}

static void setOffice(BOOL on) {
    officeOn = on;
    recoveryRounds = 0;
    [retry invalidate];
    retry = nil;
    if (inFlight) {
        if ([inFlightTarget isEqual:@(on)]) return;
        cancelInFlight();
    }
    attempts = 0;
    if (bark) deliver();
    else record(on ? @"DRY OFFICE_ON" : @"DRY OFFICE_OFF");
}

static dispatch_source_t observeStop(int signo) {
    signal(signo, SIG_IGN);
    dispatch_source_t source = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, signo, 0, dispatch_get_main_queue());
    dispatch_source_set_event_handler(source, ^{
        if (stopping) return;
        stopping = YES;
        [pendingChange invalidate];
        pendingChange = nil;
        if (pathMonitor) {
            nw_path_monitor_cancel(pathMonitor);
            pathMonitor = nil;
        }
        record(@"STOP restoring OFF");
        setOffice(NO);
    });
    dispatch_resume(source);
    return source;
}

static void evaluate(NSString *event) {
    if (stopping) return;
    record([NSString stringWithFormat:@"%@ lidOpen=%@ displayAwake=%@ unlocked=%@",
            event, lidOpen ?: @"?", displayAwake ?: @"?", unlocked ?: @"?"]);
    BOOL target = eligible();
    BOOL immediateOff = [lidOpen isEqual:@NO] || [event isEqual:NSWorkspaceWillSleepNotification];
    if (target == officeOn || immediateOff) {
        if (pendingChange) {
            [pendingChange invalidate];
            pendingChange = nil;
            record(@"CANCEL pending change");
        }
        if (immediateOff) {
            if (officeOn) setOffice(NO);
            else retryIfNeeded(NO, NO);
        } else {
            retryIfNeeded(NO, NO);
        }
        return;
    }
    if (pendingChange) return;  // Lock and display sleep can arrive together.
    NSTimeInterval delay = target ? 20 : 10;
    record([NSString stringWithFormat:@"ARM %@ %.0fs", target ? @"ON" : @"OFF", delay]);
    pendingChange = [NSTimer scheduledTimerWithTimeInterval:delay repeats:NO block:^(NSTimer *timer) {
        pendingChange = nil;
        if (eligible() == target) setOffice(target);
    }];
}

static void snapshot(void) {
    NSNumber *closed = CFBridgingRelease(IORegistryEntryCreateCFProperty(
        powerRoot, CFSTR(kAppleClamshellStateKey), kCFAllocatorDefault, 0));
    lidOpen = closed ? @(!closed.boolValue) : nil;
    CGDirectDisplayID screen = CGMainDisplayID();
    displayAwake = screen && CGDisplayIsOnline(screen) ? @(!CGDisplayIsAsleep(screen)) : nil;
    NSDictionary *session = CFBridgingRelease(CGSessionCopyCurrentDictionary());
    unlocked = nil;
    if (session[(__bridge NSString *)kCGSessionOnConsoleKey] &&
        [session[(__bridge NSString *)kCGSessionLoginDoneKey] boolValue]) {
        unlocked = @([session[(__bridge NSString *)kCGSessionOnConsoleKey] boolValue] &&
                     ![session[@"CGSSessionScreenIsLocked"] boolValue]);
    }
}

static void lidChanged(void *context, io_service_t service, natural_t type, void *argument) {
    if (type != kIOPMMessageClamshellStateChange) return;
    NSNumber *open = @(((uintptr_t)argument & kClamshellStateBit) == 0);
    if ([lidOpen isEqual:open]) return;
    if (open.boolValue) snapshot();
    lidOpen = open;
    evaluate(open.boolValue ? @"LID_OPEN" : @"LID_CLOSED");
}

@interface Observer : NSObject
- (void)changed:(NSNotification *)note;
@end

@implementation Observer
- (void)changed:(NSNotification *)note {
    NSString *name = note.name;
    if ([name isEqual:@"com.apple.screenIsLocked"]) unlocked = @NO;
    else if ([name isEqual:@"com.apple.screenIsUnlocked"]) {
        BOOL wasAwake = displayAwake.boolValue;
        snapshot();
        unlocked = @YES;
        if (wasAwake) displayAwake = @YES;
    }
    else if ([name isEqual:NSWorkspaceScreensDidSleepNotification] ||
             [name isEqual:NSWorkspaceWillSleepNotification]) displayAwake = @NO;
    else if ([name isEqual:NSWorkspaceScreensDidWakeNotification]) {
        BOOL wasUnlocked = unlocked.boolValue;
        snapshot();
        displayAwake = @YES;
        if (wasUnlocked) unlocked = @YES;
    }
    else if ([name isEqual:NSWorkspaceDidWakeNotification]) snapshot();
    evaluate(name);
}
@end

static void startPathMonitor(void) {
    pathMonitor = nw_path_monitor_create();
    nw_path_monitor_set_queue(pathMonitor, dispatch_get_main_queue());
    nw_path_monitor_set_update_handler(pathMonitor, ^(nw_path_t path) {
        nw_path_status_t status = nw_path_get_status(path);
        nw_path_status_t prev = lastPathStatus;
        lastPathStatus = status;
        if (status != nw_path_status_satisfied || prev == nw_path_status_invalid) return;
        retryIfNeeded(YES, prev != nw_path_status_satisfied);
    });
    nw_path_monitor_start(pathMonitor);
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc > 1) {
            if (argc != 2) return 2;
            loginAgent = strcmp(argv[1], "--agent") == 0;
            BOOL storing = strcmp(argv[1], "--store-key") == 0;
            if (loginAgent) {
                OSStatus status = keychain(NO);
                if (status != errSecSuccess) {
                    os_log_error(OS_LOG_DEFAULT, "OfficeFocus keychain read failed: %d", (int)status);
                    return 1;
                }
            } else {
                if ((!storing && strcmp(argv[1], "--live") != 0) || isatty(STDIN_FILENO)) return 2;
                NSData *input = [NSFileHandle.fileHandleWithStandardInput readDataToEndOfFile];
                deviceKey = [[[NSString alloc] initWithData:input encoding:NSUTF8StringEncoding]
                             stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            }
            if (!deviceKey.length || [deviceKey rangeOfCharacterFromSet:NSCharacterSet.alphanumericCharacterSet.invertedSet].location != NSNotFound) return 2;
            if (storing) {
                OSStatus status = keychain(YES);
                fprintf(stderr, "Keychain add status: %d\n", (int)status);
                return status == errSecSuccess ? 0 : 1;
            }
            NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
            config.timeoutIntervalForRequest = 10;
            config.timeoutIntervalForResource = 15;
            bark = [NSURLSession sessionWithConfiguration:config];
            accepted = loginAgent ? nil : @NO;
            startPathMonitor();
            interruptSignal = observeStop(SIGINT);
            terminateSignal = observeStop(SIGTERM);
        }
        powerRoot = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"));
        IONotificationPortRef port = IONotificationPortCreate(kIOMainPortDefault);
        io_object_t subscription = IO_OBJECT_NULL;
        if (!powerRoot || !port || IOServiceAddInterestNotification(port, powerRoot, kIOGeneralInterest,
                lidChanged, NULL, &subscription) != KERN_SUCCESS) {
            fputs("Cannot subscribe to lid events\n", stderr);
            return 1;
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), IONotificationPortGetRunLoopSource(port), kCFRunLoopCommonModes);
        __attribute__((objc_precise_lifetime)) Observer *observer = [Observer new];
        for (NSString *name in @[@"com.apple.screenIsLocked", @"com.apple.screenIsUnlocked"])
            [NSDistributedNotificationCenter.defaultCenter addObserver:observer selector:@selector(changed:) name:name
                object:nil suspensionBehavior:NSNotificationSuspensionBehaviorDeliverImmediately];
        for (NSString *name in @[NSWorkspaceScreensDidSleepNotification, NSWorkspaceScreensDidWakeNotification,
                                  NSWorkspaceWillSleepNotification, NSWorkspaceDidWakeNotification])
            [NSWorkspace.sharedWorkspace.notificationCenter addObserver:observer selector:@selector(changed:) name:name object:nil];
        snapshot();
        evaluate(@"READY");
        CFRunLoopRun();
    }
    return 0;
}

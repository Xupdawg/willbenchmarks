#import "WillbenchmarksPlugin.h"
#import "WBMetrics.h"
#import <UIKit/UIKit.h>
#import <mach/mach.h>
#import <mach/task_info.h>
#import <os/proc.h>
#import <sys/resource.h>
#import <sys/utsname.h>
#import <stdint.h>

static id NumberOrNull(double value) {
    return value >= 0 ? @(value) : [NSNull null];
}
static id BytesOrNull(int64_t value) {
    return value >= 0 ? @(value) : [NSNull null];
}
static id ThermalName(int state) {
    switch (state) {
        case 0: return @"nominal";
        case 1: return @"fair";
        case 2: return @"serious";
        case 3: return @"critical";
        default: return [NSNull null];
    }
}

static WBSample ReadSample(double start) {
    WBSample s = {
        .elapsed = NSProcessInfo.processInfo.systemUptime - start,
        .cpuSeconds = -1, .footprint = -1, .available = -1, .thermal = -1
    };
    task_vm_info_data_t info = {0};
    mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
    if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info,
                  &count) == KERN_SUCCESS && count >= TASK_VM_INFO_REV1_COUNT)
        s.footprint = (int64_t)info.phys_footprint;
    struct rusage usage = {0};
    if (getrusage(RUSAGE_SELF, &usage) == 0) {
        s.cpuSeconds = (double)usage.ru_utime.tv_sec + usage.ru_utime.tv_usec / 1000000.0
                     + (double)usage.ru_stime.tv_sec + usage.ru_stime.tv_usec / 1000000.0;
    }
    if (@available(iOS 13.0, *)) {
        s.available = (int64_t)os_proc_available_memory();
    }
    s.thermal = (int)NSProcessInfo.processInfo.thermalState;
    return s;
}

static NSDictionary *SampleJSON(WBSample s) {
    return @{@"elapsedseconds": @(s.elapsed),
             @"footprintbytes": BytesOrNull(s.footprint),
             @"availablebytes": BytesOrNull(s.available),
             @"processcpuseconds": NumberOrNull(s.cpuSeconds),
             @"thermal": ThermalName(s.thermal)};
}

static NSDictionary *MetricsJSON(WBMetrics *m) {
    id delta = (m->firstFootprint < 0 || m->lastFootprint < 0)
        ? [NSNull null] : @(m->lastFootprint - m->firstFootprint);
    return @{@"durationseconds": @(m->lastTime - m->firstTime),
             @"samples": @(m->count),
             @"memorysamples": @(m->memoryCount),
             @"firstfootprintbytes": BytesOrNull(m->firstFootprint),
             @"lastfootprintbytes": BytesOrNull(m->lastFootprint),
             @"peakfootprintbytes": BytesOrNull(m->peakFootprint),
             @"footprintdeltabytes": delta,
             @"minimumavailablebytes": BytesOrNull(m->minimumAvailable),
             @"availablememorysamples": @(m->availableCount),
             @"cpuaveragesinglecorepercent": NumberOrNull(WBAverageCPU(m)),
             @"cpupeaksinglecorepercent": NumberOrNull(m->peakCpuPercent),
             @"totalprocesscpuseconds": NumberOrNull(WBTotalCPU(m)),
             @"measuredcpuseconds": @(m->measuredCpuSeconds),
             @"measuredwallseconds": @(m->measuredWallSeconds),
             @"cpupeakintervals": @(m->cpuIntervals),
             @"samplinggaps": @(m->gaps),
             @"firstthermal": ThermalName(m->firstThermal),
             @"lastthermal": ThermalName(m->lastThermal),
             @"peakthermal": ThermalName(m->peakThermal),
             @"thermalsamples": @(m->thermalCount)};
}

// All mutable profiling state is confined to the serial native queue.
// The timer does not depend on the Dart or iOS UI thread.
@implementation WillbenchmarksPlugin {
    dispatch_queue_t _queue;
    dispatch_source_t _timer;
    BOOL _running, _paused;
    NSUInteger _generation, _droppedEvents;
    double _start;
    WBMetrics _overall, _phase;
    NSString *_phaseName, *_startedAt, *_model, *_osVersion, *_build;
    NSMutableArray<NSDictionary *> *_phases, *_events;
    NSDictionary *_lastReport;
}

+ (void)registerWithRegistrar:(NSObject<FlutterPluginRegistrar> *)registrar {
    FlutterMethodChannel *channel = [FlutterMethodChannel
        methodChannelWithName:@"willbenchmarks/performance"
              binaryMessenger:[registrar messenger]];
    WillbenchmarksPlugin *plugin = [[WillbenchmarksPlugin alloc] init];
    [registrar addMethodCallDelegate:plugin channel:channel];
}

- (instancetype)init {
    if ((self = [super init])) {
        _queue = dispatch_queue_create("willbenchmarks.sampler", DISPATCH_QUEUE_SERIAL);
        struct utsname device;
        _model = uname(&device) == 0 ? [NSString stringWithUTF8String:device.machine] : @"unknown";
        _osVersion = UIDevice.currentDevice.systemVersion;
        _build = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleVersion"] ?: @"unknown";
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        [center addObserver:self selector:@selector(background:)
                       name:UIApplicationDidEnterBackgroundNotification object:nil];
        [center addObserver:self selector:@selector(foreground:)
                       name:UIApplicationWillEnterForegroundNotification object:nil];
    }
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    if (_timer) dispatch_source_cancel(_timer);
}

- (void)record:(WBSample)s continuous:(BOOL)continuous {
    WBAdd(&_overall, s, continuous);
    WBAdd(&_phase, s, continuous);
}

- (WBSample)takeSampleContinuous:(BOOL)continuous {
    WBSample s = ReadSample(_start);
    // Long scheduling gaps are not valid CPU peak intervals.
    BOOL valid = continuous && (!_overall.count ||
                 s.elapsed - _overall.previous.elapsed <= 2.0);
    [self record:s continuous:valid];
    return s;
}

- (void)addEvent:(NSString *)kind sample:(WBSample)s {
    if (_events.count >= 64) { _droppedEvents++; return; }
    [_events addObject:@{@"event":kind, @"sample":SampleJSON(s)}];
}

- (void)startTimer {
    if (_timer || !_running || _paused) return;
    const NSUInteger generation = ++_generation;
    _timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, _queue);
    dispatch_source_set_timer(_timer, dispatch_time(DISPATCH_TIME_NOW, 500 * NSEC_PER_MSEC),
                              500 * NSEC_PER_MSEC, 50 * NSEC_PER_MSEC);
    __weak WillbenchmarksPlugin *weakSelf = self;
    dispatch_source_set_event_handler(_timer, ^{
        WillbenchmarksPlugin *strongSelf = weakSelf;
        if (strongSelf && strongSelf->_running && !strongSelf->_paused &&
            strongSelf->_generation == generation)
            [strongSelf takeSampleContinuous:YES];
    });
    dispatch_resume(_timer);
}

- (void)stopTimer {
    ++_generation;
    if (_timer) { dispatch_source_cancel(_timer); _timer = nil; }
}

- (void)background:(NSNotification *)note {
    (void)note;
    dispatch_async(_queue, ^{
        if (!self->_running || self->_paused) return;
        WBSample s = [self takeSampleContinuous:YES];
        [self addEvent:@"background" sample:s];
        self->_paused = YES;
        [self stopTimer];
        [self saveCheckpoint:[self report]];
    });
}

- (void)foreground:(NSNotification *)note {
    (void)note;
    dispatch_async(_queue, ^{
        if (!self->_running || !self->_paused) return;
        self->_paused = NO;
        WBSample s = [self takeSampleContinuous:NO];
        [self addEvent:@"foreground" sample:s];
        [self startTimer];
        [self saveCheckpoint:[self report]];
    });
}

- (NSDictionary *)phaseSnapshot {
    return @{@"name":_phaseName ?: @"baseline",
             @"startseconds":@(_phase.firstTime),
             @"metrics":MetricsJSON(&_phase)};
}

- (NSDictionary *)report {
    NSMutableArray *phases = [_phases mutableCopy];
    [phases addObject:[self phaseSnapshot]];
    return @{@"schema":@1,
             @"platform":@"ios",
             @"devicemodel":_model ?: @"unknown",
             @"osversion":_osVersion ?: @"unknown",
             @"appbuild":_build ?: @"unknown",
             @"startedatutc":_startedAt ?: @"unknown",
             @"running":@(_running),
             @"samplerpaused":@(_paused),
             @"intervalmilliseconds":@500,
             @"activeprocessorcount":@(NSProcessInfo.processInfo.activeProcessorCount),
             @"overall":MetricsJSON(&_overall),
             @"phases":phases,
             @"lifecycleevents":[_events copy],
             @"droppedlifecycleevents":@(_droppedEvents),
             @"notes":@"Memory is sampled iOS physical footprint, not exact peak or device-wide RAM. CPU percentages use 100% per logical core; may exceed 100%. Background gaps excluded from interval CPU; total CPU includes them. Available memory is advisory."};
}

// Persist only explicit checkpoints, never every sample. No document content.
- (NSURL *)checkpointURL {
    NSURL *cache = [[NSFileManager defaultManager]
        URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
    return [cache URLByAppendingPathComponent:@"willbenchmarks-report-v1.json"];
}

- (void)saveCheckpoint:(NSDictionary *)report {
    NSURL *url = [self checkpointURL];
    if (!url) return;
    NSData *data = [NSJSONSerialization dataWithJSONObject:report options:0 error:NULL];
    if (data) [data writeToURL:url options:NSDataWritingAtomic error:NULL];
}

- (NSDictionary *)loadCheckpoint {
    NSURL *url = [self checkpointURL];
    if (!url) return nil;
    NSData *data = [NSData dataWithContentsOfURL:url];
    if (!data) return nil;
    id value = [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:NULL];
    if (![value isKindOfClass:NSDictionary.class] || ![value[@"schema"] isEqual:@1]) return nil;
    NSMutableDictionary *report = [value mutableCopy];
    if ([report[@"running"] boolValue]) {
        report[@"interrupted"] = @YES;
        report[@"running"] = @NO;
        report[@"samplerpaused"] = @NO;
    }
    return [report copy];
}

- (id)handle:(NSString *)method arguments:(id)arguments foreground:(BOOL)foreground {
    if ([method isEqualToString:@"status"]) {
        if (!_running && !_lastReport) _lastReport = [self loadCheckpoint];
        return @{@"running":@(_running), @"paused":@(_paused),
                 @"report":_running ? [self report] : (_lastReport ?: [NSNull null])};
    }
    if ([method isEqualToString:@"start"]) {
        if (_running) return [FlutterError errorWithCode:@"running" message:@"Already running." details:nil];
        if (!foreground) return [FlutterError errorWithCode:@"background" message:@"Start in the foreground." details:nil];
        _running = YES; _paused = NO; _droppedEvents = 0;
        _start = NSProcessInfo.processInfo.systemUptime;
        _startedAt = [[[NSISO8601DateFormatter alloc] init] stringFromDate:NSDate.date];
        _phaseName = @"baseline"; _phases = [NSMutableArray array]; _events = [NSMutableArray array];
        _lastReport = nil;
        WBReset(&_overall); WBReset(&_phase);
        [self takeSampleContinuous:YES];
        [self startTimer];
        NSDictionary *report = [self report];
        [self saveCheckpoint:report];
        return report;
    }
    if ([method isEqualToString:@"mark"]) {
        if (!_running || _paused) return @NO;
        if (![arguments isKindOfClass:NSString.class] ||
            [(NSString *)arguments length] < 1 || [(NSString *)arguments length] > 48 ||
            [(NSString *)arguments rangeOfString:@"^[A-Za-z0-9 _-]+$"
                options:NSRegularExpressionSearch].location == NSNotFound ||
            _phases.count >= 79) return @NO;
        WBSample s = [self takeSampleContinuous:YES];
        [_phases addObject:[self phaseSnapshot]];
        _phaseName = [arguments copy];
        WBReset(&_phase);
        WBAdd(&_phase, s, true);
        [self saveCheckpoint:[self report]];
        return @YES;
    }
    if ([method isEqualToString:@"stop"]) {
        if (!_running)
            return _lastReport ?: [FlutterError errorWithCode:@"notrunning" message:@"No performance session." details:nil];
        [self takeSampleContinuous:!_paused];
        [self stopTimer];
        _running = NO; _paused = NO;
        _lastReport = [self report];
        [self saveCheckpoint:_lastReport];
        return _lastReport;
    }
    if ([method isEqualToString:@"discard"]) {
        if (_running) return [FlutterError errorWithCode:@"running" message:@"Stop the session first." details:nil];
        NSURL *url = [self checkpointURL];
        if (url && [[NSFileManager defaultManager] fileExistsAtPath:url.path]) {
            NSError *error = nil;
            if (![[NSFileManager defaultManager] removeItemAtURL:url error:&error])
                return [FlutterError errorWithCode:@"cache" message:@"Could not clear the checkpoint." details:nil];
        }
        _lastReport = nil;
        return nil;
    }
    return FlutterMethodNotImplemented;
}

- (void)handleMethodCall:(FlutterMethodCall *)call result:(FlutterResult)result {
    // UIKit lifecycle is only consulted on the main thread.
    BOOL foreground = UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    dispatch_async(_queue, ^{
        id response = [self handle:call.method arguments:call.arguments foreground:foreground];
        dispatch_async(dispatch_get_main_queue(), ^{ result(response); });
    });
}
@end

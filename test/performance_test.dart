import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:willbenchmarks/willbenchmarks.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('willbenchmarks/performance');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <String>[];
  var running = false;
  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    running = false;
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      switch (call.method) {
        case 'status':
          return {'running': running, 'report': null};
        case 'start':
          running = true;
          return {'running': true};
        case 'mark':
          expect(call.arguments, 'transcription');
          return running;
        case 'stop':
          running = false;
          return {'running': false, 'overall': {'samples': 2}};
        case 'discard':
          return null;
        default:
          throw MissingPluginException();
      }
    });
  });
  tearDown(() async {
    await Willbenchmarks.status();
    messenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  test('mark is inert outside a profiling session', () async {
    await Willbenchmarks.status();
    calls.clear();
    expect(await Willbenchmarks.mark('transcription'), isFalse);
    expect(calls, isEmpty);
  });

  test('start, mark, stop, discard', () async {
    await Willbenchmarks.start();
    expect(Willbenchmarks.active, isTrue);
    expect(await Willbenchmarks.mark('transcription'), isTrue);
    final report = await Willbenchmarks.stop();
    expect(report['overall']['samples'], 2);
    expect(Willbenchmarks.active, isFalse);
    await Willbenchmarks.discardreport();
    expect(calls, ['start', 'mark', 'stop', 'discard']);
  });

  test('Android does not invoke iOS methods', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      expect(Willbenchmarks.supported, isFalse);
      expect(await Willbenchmarks.mark('transcription'), isFalse);
      await expectLater(Willbenchmarks.start(), throwsUnsupportedError);
      expect(calls, isEmpty);
    } finally {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    }
  });
}

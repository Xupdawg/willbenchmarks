import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';


/// Local diagnostic sampler. No collection begins until start() is invoked.
class Willbenchmarks {
  Willbenchmarks._();

  static const _channel = MethodChannel('willbenchmarks/performance');
  static bool _active = false;

  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  static bool get active => _active;

  static Future<Map<String, dynamic>> _map(String method) async {
    if (!supported) {
      throw UnsupportedError('Performance profiling requires a native iOS build.');
    }
    final value = await _channel.invokeMapMethod<String, dynamic>(method);
    if (value == null) throw StateError('No performance response.');
    return value;
  }

  static Future<Map<String, dynamic>> status() async {
    final result = await _map('status');
    _active = result['running'] == true;
    return result;
  }

  static Future<Map<String, dynamic>> start() async {
    final result = await _map('start');
    _active = result['running'] == true;
    return result;
  }

  static Future<Map<String, dynamic>> stop() async {
    final result = await _map('stop');
    _active = false;
    return result;
  }

  static Future<void> discardreport() async {
    if (!supported) return;
    await _channel.invokeMethod<void>('discard');
  }

  /// Optional checkpoint for production code, called on the root isolate.
  /// Only use fixed, non-sensitive phase names. When off, no native call.
  /// A profiling failure must never prevent the underlying operation.
  static Future<bool> mark(String phase) async {
    if (!supported || !_active) return false;
    try {
      return await _channel.invokeMethod<bool>('mark', phase) == true;
    } catch (_) {
      return false;
    }
  }
}

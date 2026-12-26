import 'dart:async';
import 'package:flutter/services.dart';
import 'package:nexclip_core/nexclip_core.dart';

/// Native Android `ClipboardManager` bridge via MethodChannel (`com.nexclip/clipboard`),
/// falling back cleanly to Flutter's `Clipboard` in widget tests.
class AndroidClipboardService implements PlatformClipboardAdapter {
  static const MethodChannel _channel = MethodChannel('com.nexclip/clipboard');

  final StreamController<String> _changesController =
      StreamController<String>.broadcast();
  bool _initialized = false;

  Stream<String> get clipboardChanges => _changesController.stream;

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    _channel.setMethodCallHandler((MethodCall call) async {
      if (call.method == 'onClipboardChanged' && call.arguments is String) {
        final text = call.arguments as String;
        if (text.isNotEmpty && !_changesController.isClosed) {
          _changesController.add(text);
        }
      }
    });
  }

  Future<void> startListening() async {
    await initialize();
    try {
      await _channel.invokeMethod<bool>('startListening');
    } on MissingPluginException {
      // Running inside unit/widget tests without Android platform view.
    }
  }

  Future<void> stopListening() async {
    try {
      await _channel.invokeMethod<bool>('stopListening');
    } on MissingPluginException {
      // Ignored in non-Android unit/widget test environments.
    }
  }

  @override
  Future<String?> readText() async {
    try {
      final result = await _channel.invokeMethod<String>('readText');
      if (result != null) return result;
    } on MissingPluginException {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      return data?.text;
    } catch (_) {}

    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      return data?.text;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> writeText(String text) async {
    try {
      final ok = await _channel.invokeMethod<bool>(
        'writeText',
        <String, dynamic>{'text': text},
      );
      if (ok == true) return;
    } on MissingPluginException {
      await Clipboard.setData(ClipboardData(text: text));
      return;
    } catch (_) {}

    await Clipboard.setData(ClipboardData(text: text));
  }

  Future<void> dispose() async {
    await stopListening();
    await _changesController.close();
  }
}

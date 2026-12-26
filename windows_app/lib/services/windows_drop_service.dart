import 'dart:async';
import 'package:flutter/services.dart';

/// Receives OLE file drag-hover and drop events from `flutter_window.cpp`
/// over the `com.nexclip/drag_drop` MethodChannel.
class WindowsDropService {
  static const MethodChannel _channel = MethodChannel('com.nexclip/drag_drop');

  final StreamController<bool> _dragStateController =
      StreamController<bool>.broadcast();
  final StreamController<List<String>> _droppedFilesController =
      StreamController<List<String>>.broadcast();
  bool _initialized = false;

  Stream<bool> get dragStateStream => _dragStateController.stream;
  Stream<List<String>> get droppedFilesStream => _droppedFilesController.stream;

  void initialize() {
    if (_initialized) return;
    _initialized = true;
    _channel.setMethodCallHandler((MethodCall call) async {
      if (call.method == 'onDragState' && call.arguments is bool) {
        if (!_dragStateController.isClosed) {
          _dragStateController.add(call.arguments as bool);
        }
      } else if (call.method == 'onFilesDropped' && call.arguments is List) {
        final paths = (call.arguments as List)
            .map((e) => e.toString())
            .where((s) => s.isNotEmpty)
            .toList(growable: false);
        if (paths.isNotEmpty && !_droppedFilesController.isClosed) {
          _droppedFilesController.add(paths);
        }
      }
    });
  }

  Future<void> dispose() async {
    await _dragStateController.close();
    await _droppedFilesController.close();
  }
}

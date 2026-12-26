import 'package:flutter/services.dart';

/// Bridge to the native Win32 system tray and window controller in `flutter_window.cpp`.
class WindowsTrayService {
  static const MethodChannel _channel =
      MethodChannel('com.nexclip/window_tray');

  Future<void> setMinimizeToTray(bool enabled) async {
    try {
      await _channel.invokeMethod<bool>('setMinimizeToTray', enabled);
    } on MissingPluginException {
      // Ignored in flutter_test environment.
    }
  }

  Future<void> hideToTray() async {
    try {
      await _channel.invokeMethod<bool>('hideToTray');
    } on MissingPluginException {
      // Ignored in flutter_test environment.
    }
  }

  Future<void> showWindow() async {
    try {
      await _channel.invokeMethod<bool>('showWindow');
    } on MissingPluginException {
      // Ignored in flutter_test environment.
    }
  }

  Future<void> showNotification(String title, String body) async {
    try {
      await _channel.invokeMethod<bool>('showBalloon', <String, String>{
        'title': title,
        'body': body,
      });
    } on MissingPluginException {
      // Ignored in flutter_test environment.
    }
  }

  Future<void> exitApp() async {
    try {
      await _channel.invokeMethod<bool>('exitApp');
    } on MissingPluginException {
      // Ignored in flutter_test environment.
    }
  }
}

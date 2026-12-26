import 'dart:io';

import 'package:nexclip_core/nexclip_core.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:win32_registry/win32_registry.dart';

/// Persists NEXCLIP Windows host settings and manages Windows startup registry entry.
class WindowsSettingsService {
  static const _keyDeviceId = 'nexclip_win_device_id';
  static const _keyDeviceName = 'nexclip_win_device_name';
  static const _keyPairingToken = 'nexclip_win_pairing_token';
  static const _keyServerPort = 'nexclip_win_server_port';
  static const _keyAutoSync = 'nexclip_win_auto_sync';
  static const _keyManualSyncOnly = 'nexclip_win_manual_sync_only';
  static const _keyEnableHistory = 'nexclip_win_enable_history';
  static const _keyMaxHistory = 'nexclip_win_max_history';
  static const _keyNotifications = 'nexclip_win_notifications';
  static const _keyMaskSensitive = 'nexclip_win_mask_sensitive';
  static const _keySkipSensitiveAuto = 'nexclip_win_skip_sensitive_auto';
  static const _keyUseTls = 'nexclip_win_use_tls';
  static const _keyTlsCertPath = 'nexclip_win_tls_cert_path';
  static const _keyTlsKeyPath = 'nexclip_win_tls_key_path';
  static const _keyMinimizeToTray = 'nexclip_win_minimize_to_tray';
  static const _keyStartWithWindows = 'nexclip_win_start_with_windows';

  static const _runKeyPath =
      r'Software\Microsoft\Windows\CurrentVersion\Run';
  static const _runValueName = 'NEXCLIP';

  Future<(AppSettings settings, String pairingToken, String? certPath, String? keyPath)>
      loadSettings() async {
    final prefs = await SharedPreferences.getInstance();

    var deviceId = prefs.getString(_keyDeviceId);
    if (deviceId == null || deviceId.isEmpty) {
      deviceId = SecurityService.generateDeviceId('win');
      await prefs.setString(_keyDeviceId, deviceId);
    }

    var deviceName = prefs.getString(_keyDeviceName);
    if (deviceName == null || deviceName.isEmpty) {
      deviceName = Platform.localHostname.isNotEmpty
          ? Platform.localHostname
          : 'Windows Laptop';
      await prefs.setString(_keyDeviceName, deviceName);
    }

    var pairingToken = prefs.getString(_keyPairingToken);
    if (pairingToken == null || pairingToken.isEmpty) {
      pairingToken = SecurityService.generatePairingToken();
      await prefs.setString(_keyPairingToken, pairingToken);
    }

    final settings = AppSettings(
      deviceId: deviceId,
      deviceName: deviceName,
      serverPort: prefs.getInt(_keyServerPort) ?? AppSettings.defaultPort,
      autoSync: prefs.getBool(_keyAutoSync) ?? true,
      manualSyncOnly: prefs.getBool(_keyManualSyncOnly) ?? false,
      enableHistory: prefs.getBool(_keyEnableHistory) ?? true,
      maxHistoryItems: prefs.getInt(_keyMaxHistory) ?? 200,
      enableNotifications: prefs.getBool(_keyNotifications) ?? true,
      maskSensitiveContent: prefs.getBool(_keyMaskSensitive) ?? true,
      skipSensitiveAutoSync: prefs.getBool(_keySkipSensitiveAuto) ?? true,
      useTls: prefs.getBool(_keyUseTls) ?? false,
      minimizeToTray: prefs.getBool(_keyMinimizeToTray) ?? true,
      startWithWindows: prefs.getBool(_keyStartWithWindows) ?? false,
    );

    return (
      settings,
      pairingToken,
      prefs.getString(_keyTlsCertPath),
      prefs.getString(_keyTlsKeyPath),
    );
  }

  Future<void> saveSettings(
    AppSettings settings, {
    String? pairingToken,
    String? tlsCertPath,
    String? tlsKeyPath,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyDeviceId, settings.deviceId);
    await prefs.setString(_keyDeviceName, settings.deviceName);
    await prefs.setInt(_keyServerPort, settings.serverPort);
    await prefs.setBool(_keyAutoSync, settings.autoSync);
    await prefs.setBool(_keyManualSyncOnly, settings.manualSyncOnly);
    await prefs.setBool(_keyEnableHistory, settings.enableHistory);
    await prefs.setInt(_keyMaxHistory, settings.maxHistoryItems);
    await prefs.setBool(_keyNotifications, settings.enableNotifications);
    await prefs.setBool(_keyMaskSensitive, settings.maskSensitiveContent);
    await prefs.setBool(
      _keySkipSensitiveAuto,
      settings.skipSensitiveAutoSync,
    );
    await prefs.setBool(_keyUseTls, settings.useTls);
    await prefs.setBool(_keyMinimizeToTray, settings.minimizeToTray);
    await prefs.setBool(_keyStartWithWindows, settings.startWithWindows);

    if (pairingToken != null && pairingToken.isNotEmpty) {
      await prefs.setString(_keyPairingToken, pairingToken);
    }
    if (tlsCertPath != null) {
      await prefs.setString(_keyTlsCertPath, tlsCertPath);
    }
    if (tlsKeyPath != null) {
      await prefs.setString(_keyTlsKeyPath, tlsKeyPath);
    }
  }

  /// Registers or removes the current executable in HKCU Run for Windows startup.
  Future<bool> setStartWithWindows(bool enabled) async {
    if (!Platform.isWindows) return false;
    try {
      final key = Registry.openPath(
        RegistryHive.currentUser,
        path: _runKeyPath,
        desiredAccessRights: AccessRights.allAccess,
      );
      try {
        if (enabled) {
          final exePath = Platform.resolvedExecutable;
          key.createValue(
            RegistryValue.string(_runValueName, '"$exePath"'),
          );
        } else {
          if (key.getValue(_runValueName) != null) {
            key.deleteValue(_runValueName);
          }
        }
        return true;
      } finally {
        key.close();
      }
    } catch (_) {
      return false;
    }
  }
}

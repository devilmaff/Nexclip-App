import 'package:device_info_plus/device_info_plus.dart';
import 'package:nexclip_core/nexclip_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persists NEXCLIP Android preferences in SharedPreferences.
class AndroidSettingsService {
  static const _keyDeviceId = 'nexclip_device_id';
  static const _keyDeviceName = 'nexclip_device_name';
  static const _keyServerPort = 'nexclip_server_port';
  static const _keyAutoSync = 'nexclip_auto_sync';
  static const _keyManualSyncOnly = 'nexclip_manual_sync_only';
  static const _keyAutoReconnect = 'nexclip_auto_reconnect';
  static const _keyEnableHistory = 'nexclip_enable_history';
  static const _keyMaxHistory = 'nexclip_max_history';
  static const _keyNotifications = 'nexclip_enable_notifications';
  static const _keyMaskSensitive = 'nexclip_mask_sensitive';
  static const _keySkipSensitiveAutoSync = 'nexclip_skip_sensitive_auto';
  static const _keyUseTls = 'nexclip_use_tls';
  static const _keyLastDeviceId = 'nexclip_last_device_id';

  Future<AppSettings> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    var deviceId = prefs.getString(_keyDeviceId);
    if (deviceId == null || deviceId.isEmpty) {
      deviceId = SecurityService.generateDeviceId('android');
      await prefs.setString(_keyDeviceId, deviceId);
    }

    var deviceName = prefs.getString(_keyDeviceName);
    if (deviceName == null || deviceName.isEmpty) {
      deviceName = await _resolveDefaultDeviceName();
      await prefs.setString(_keyDeviceName, deviceName);
    }

    return AppSettings(
      deviceId: deviceId,
      deviceName: deviceName,
      serverPort: prefs.getInt(_keyServerPort) ?? AppSettings.defaultPort,
      autoSync: prefs.getBool(_keyAutoSync) ?? true,
      manualSyncOnly: prefs.getBool(_keyManualSyncOnly) ?? false,
      autoReconnect: prefs.getBool(_keyAutoReconnect) ?? true,
      enableHistory: prefs.getBool(_keyEnableHistory) ?? true,
      maxHistoryItems: prefs.getInt(_keyMaxHistory) ?? 200,
      enableNotifications: prefs.getBool(_keyNotifications) ?? true,
      maskSensitiveContent: prefs.getBool(_keyMaskSensitive) ?? true,
      skipSensitiveAutoSync: prefs.getBool(_keySkipSensitiveAutoSync) ?? true,
      useTls: prefs.getBool(_keyUseTls) ?? false,
    );
  }

  Future<void> saveSettings(AppSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyDeviceId, settings.deviceId);
    await prefs.setString(_keyDeviceName, settings.deviceName);
    await prefs.setInt(_keyServerPort, settings.serverPort);
    await prefs.setBool(_keyAutoSync, settings.autoSync);
    await prefs.setBool(_keyManualSyncOnly, settings.manualSyncOnly);
    await prefs.setBool(_keyAutoReconnect, settings.autoReconnect);
    await prefs.setBool(_keyEnableHistory, settings.enableHistory);
    await prefs.setInt(_keyMaxHistory, settings.maxHistoryItems);
    await prefs.setBool(_keyNotifications, settings.enableNotifications);
    await prefs.setBool(_keyMaskSensitive, settings.maskSensitiveContent);
    await prefs.setBool(
      _keySkipSensitiveAutoSync,
      settings.skipSensitiveAutoSync,
    );
    await prefs.setBool(_keyUseTls, settings.useTls);
  }

  Future<String?> getLastConnectedDeviceId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyLastDeviceId);
  }

  Future<void> setLastConnectedDeviceId(String? deviceId) async {
    final prefs = await SharedPreferences.getInstance();
    if (deviceId == null) {
      await prefs.remove(_keyLastDeviceId);
    } else {
      await prefs.setString(_keyLastDeviceId, deviceId);
    }
  }

  Future<String> _resolveDefaultDeviceName() async {
    try {
      final info = await DeviceInfoPlugin().androidInfo;
      final brand = info.brand.trim();
      final model = info.model.trim();
      if (model.isNotEmpty) {
        return brand.isNotEmpty &&
                !model.toLowerCase().startsWith(brand.toLowerCase())
            ? '$brand $model'
            : model;
      }
    } catch (_) {}
    return 'Android Device';
  }
}

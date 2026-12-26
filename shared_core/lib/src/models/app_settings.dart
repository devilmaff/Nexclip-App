/// User-configurable settings for NEXCLIP on Android and Windows.
class AppSettings {
  static const int defaultPort = 48755;
  static const int defaultDiscoveryPort = 48756;

  final String deviceId;
  final String deviceName;
  final int serverPort;
  final int discoveryPort;
  final bool autoSync;
  final bool manualSyncOnly;
  final bool autoReconnect;
  final int reconnectIntervalSeconds;
  final bool enableHistory;
  final int maxHistoryItems;
  final bool enableNotifications;
  final bool maskSensitiveContent;
  final bool skipSensitiveAutoSync;
  final bool useTls;
  final bool minimizeToTray;
  final bool startWithWindows;

  const AppSettings({
    required this.deviceId,
    required this.deviceName,
    this.serverPort = defaultPort,
    this.discoveryPort = defaultDiscoveryPort,
    this.autoSync = true,
    this.manualSyncOnly = false,
    this.autoReconnect = true,
    this.reconnectIntervalSeconds = 3,
    this.enableHistory = true,
    this.maxHistoryItems = 200,
    this.enableNotifications = true,
    this.maskSensitiveContent = true,
    this.skipSensitiveAutoSync = true,
    this.useTls = false,
    this.minimizeToTray = true,
    this.startWithWindows = false,
  });

  AppSettings copyWith({
    String? deviceId,
    String? deviceName,
    int? serverPort,
    int? discoveryPort,
    bool? autoSync,
    bool? manualSyncOnly,
    bool? autoReconnect,
    int? reconnectIntervalSeconds,
    bool? enableHistory,
    int? maxHistoryItems,
    bool? enableNotifications,
    bool? maskSensitiveContent,
    bool? skipSensitiveAutoSync,
    bool? useTls,
    bool? minimizeToTray,
    bool? startWithWindows,
  }) {
    return AppSettings(
      deviceId: deviceId ?? this.deviceId,
      deviceName: deviceName ?? this.deviceName,
      serverPort: serverPort ?? this.serverPort,
      discoveryPort: discoveryPort ?? this.discoveryPort,
      autoSync: autoSync ?? this.autoSync,
      manualSyncOnly: manualSyncOnly ?? this.manualSyncOnly,
      autoReconnect: autoReconnect ?? this.autoReconnect,
      reconnectIntervalSeconds:
          reconnectIntervalSeconds ?? this.reconnectIntervalSeconds,
      enableHistory: enableHistory ?? this.enableHistory,
      maxHistoryItems: maxHistoryItems ?? this.maxHistoryItems,
      enableNotifications: enableNotifications ?? this.enableNotifications,
      maskSensitiveContent: maskSensitiveContent ?? this.maskSensitiveContent,
      skipSensitiveAutoSync:
          skipSensitiveAutoSync ?? this.skipSensitiveAutoSync,
      useTls: useTls ?? this.useTls,
      minimizeToTray: minimizeToTray ?? this.minimizeToTray,
      startWithWindows: startWithWindows ?? this.startWithWindows,
    );
  }
}

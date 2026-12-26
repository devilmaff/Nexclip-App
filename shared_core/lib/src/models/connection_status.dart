/// Connection lifecycle state for NEXCLIP WebSocket transport.
enum NexclipConnectionState {
  disconnected,
  connecting,
  authenticating,
  connected,
  reconnecting,
  error,
}

/// Direction of a clipboard entry relative to the local device.
enum ClipboardDirection {
  incoming,
  outgoing,
  local,
}

/// Supported device platforms in NEXCLIP.
enum DevicePlatform {
  android,
  windows,
  unknown;

  static DevicePlatform fromString(String? value) {
    switch (value?.toLowerCase()) {
      case 'android':
        return DevicePlatform.android;
      case 'windows':
        return DevicePlatform.windows;
      default:
        return DevicePlatform.unknown;
    }
  }
}

/// Summary of the server runtime state.
class ServerRuntimeStatus {
  final bool isRunning;
  final int port;
  final List<String> localIps;
  final bool tlsEnabled;
  final int connectedClients;
  final String? lastError;

  const ServerRuntimeStatus({
    required this.isRunning,
    required this.port,
    required this.localIps,
    this.tlsEnabled = false,
    this.connectedClients = 0,
    this.lastError,
  });

  ServerRuntimeStatus copyWith({
    bool? isRunning,
    int? port,
    List<String>? localIps,
    bool? tlsEnabled,
    int? connectedClients,
    String? lastError,
    bool clearError = false,
  }) {
    return ServerRuntimeStatus(
      isRunning: isRunning ?? this.isRunning,
      port: port ?? this.port,
      localIps: localIps ?? this.localIps,
      tlsEnabled: tlsEnabled ?? this.tlsEnabled,
      connectedClients: connectedClients ?? this.connectedClients,
      lastError: clearError ? null : (lastError ?? this.lastError),
    );
  }
}

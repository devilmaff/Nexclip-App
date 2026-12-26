/// Represents a NEXCLIP Windows host discovered over the local Wi-Fi UDP beacon.
class DiscoveredDevice {
  final String serverId;
  final String serverName;
  final String host;
  final int port;
  final bool tls;
  final DateTime discoveredAt;

  const DiscoveredDevice({
    required this.serverId,
    required this.serverName,
    required this.host,
    required this.port,
    required this.tls,
    required this.discoveredAt,
  });

  factory DiscoveredDevice.fromBeacon(Map<String, dynamic> json, String senderIp) {
    return DiscoveredDevice(
      serverId: json['serverId']?.toString() ?? senderIp,
      serverName: json['serverName']?.toString() ?? 'NEXCLIP Desktop',
      host: senderIp,
      port: json['port'] is int
          ? json['port'] as int
          : int.tryParse(json['port']?.toString() ?? '') ?? 48755,
      tls: json['tls'] == true,
      discoveredAt: DateTime.now().toUtc(),
    );
  }
}

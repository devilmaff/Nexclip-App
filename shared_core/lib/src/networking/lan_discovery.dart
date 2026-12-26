import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/discovered_device.dart';

/// Broadcasts non-secret NEXCLIP Windows host presence on the local Wi-Fi subnet.
class LanDiscoveryBroadcaster {
  final String serverId;
  final String serverName;
  final int serverPort;
  final int discoveryPort;
  final bool tlsEnabled;

  RawDatagramSocket? _socket;
  Timer? _timer;

  LanDiscoveryBroadcaster({
    required this.serverId,
    required this.serverName,
    required this.serverPort,
    this.discoveryPort = 48756,
    this.tlsEnabled = false,
  });

  Future<void> start({Duration interval = const Duration(seconds: 3)}) async {
    await stop();
    try {
      _socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      _socket!.broadcastEnabled = true;
      _sendBeacon();
      _timer = Timer.periodic(interval, (_) => _sendBeacon());
    } catch (_) {
      // LAN UDP broadcast is best-effort; manual IP & QR pairing always remain available.
    }
  }

  void _sendBeacon() {
    final socket = _socket;
    if (socket == null) return;
    final payload = jsonEncode(<String, dynamic>{
      'app': 'NEXCLIP',
      'serverId': serverId,
      'serverName': serverName,
      'port': serverPort,
      'tls': tlsEnabled,
    });
    final bytes = utf8.encode(payload);
    try {
      socket.send(bytes, InternetAddress('255.255.255.255'), discoveryPort);
    } catch (_) {}
  }

  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
    _socket?.close();
    _socket = null;
  }
}

/// Listens for local Wi-Fi UDP discovery beacons from NEXCLIP Windows hosts.
class LanDiscoveryListener {
  final int discoveryPort;
  RawDatagramSocket? _socket;
  final Map<String, DiscoveredDevice> _devices = <String, DiscoveredDevice>{};
  final StreamController<List<DiscoveredDevice>> _controller =
      StreamController<List<DiscoveredDevice>>.broadcast();

  LanDiscoveryListener({this.discoveryPort = 48756});

  Stream<List<DiscoveredDevice>> get devicesStream => _controller.stream;
  List<DiscoveredDevice> get currentDevices =>
      List<DiscoveredDevice>.unmodifiable(_devices.values);

  Future<void> start() async {
    await stop();
    try {
      _socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        discoveryPort,
        reuseAddress: true,
      );
      _socket!.listen((RawSocketEvent event) {
        if (event != RawSocketEvent.read) return;
        final datagram = _socket?.receive();
        if (datagram == null) return;
        try {
          final decoded = jsonDecode(utf8.decode(datagram.data));
          if (decoded is Map<String, dynamic> && decoded['app'] == 'NEXCLIP') {
            final device = DiscoveredDevice.fromBeacon(
              decoded,
              datagram.address.address,
            );
            _devices[device.serverId] = device;
            if (!_controller.isClosed) {
              _controller.add(currentDevices);
            }
          }
        } catch (_) {}
      });
    } catch (_) {
      // Best-effort discovery; manual IP and QR remain functional if UDP port is busy.
    }
  }

  void clear() {
    _devices.clear();
    if (!_controller.isClosed) {
      _controller.add(const <DiscoveredDevice>[]);
    }
  }

  Future<void> stop() async {
    _socket?.close();
    _socket = null;
  }

  Future<void> dispose() async {
    await stop();
    await _controller.close();
  }
}

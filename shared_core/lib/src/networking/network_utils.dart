import 'dart:io';

/// Helpers for discovering local Wi-Fi / LAN IPv4 addresses on Windows and Android.
class NetworkUtils {
  /// Returns local private IPv4 addresses sorted by LAN likelihood
  /// (`192.168.x.x`, `10.x.x.x`, `172.16-31.x.x` first).
  static Future<List<String>> getLocalIpv4Addresses() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLinkLocal: false,
        includeLoopback: false,
      );

      final ranked = <_RankedIp>[];
      for (final iface in interfaces) {
        final ifaceLower = iface.name.toLowerCase();
        final isVirtual = ifaceLower.contains('vmware') ||
            ifaceLower.contains('virtualbox') ||
            ifaceLower.contains('vethernet') ||
            ifaceLower.contains('hyper-v') ||
            ifaceLower.contains('loopback') ||
            ifaceLower.contains('docker') ||
            ifaceLower.contains('wsl');
        final isWifi = ifaceLower.contains('wi-fi') ||
            ifaceLower.contains('wifi') ||
            ifaceLower.contains('wlan') ||
            ifaceLower.contains('wireless');

        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (ip.startsWith('127.') || ip.startsWith('169.254.')) continue;

          var score = 0;
          if (ip.startsWith('192.168.')) {
            score += 30;
          } else if (ip.startsWith('10.')) {
            score += 20;
          } else if (_isPrivate172(ip)) {
            score += 15;
          }
          if (isWifi) score += 25;
          if (isVirtual) score -= 40;

          ranked.add(_RankedIp(ip, score));
        }
      }

      ranked.sort((a, b) => b.score.compareTo(a.score));
      final seen = <String>{};
      final result = <String>[];
      for (final item in ranked) {
        if (seen.add(item.ip)) {
          result.add(item.ip);
        }
      }
      return result;
    } catch (_) {
      return const <String>[];
    }
  }

  static bool _isPrivate172(String ip) {
    final parts = ip.split('.');
    if (parts.length != 4) return false;
    if (parts[0] != '172') return false;
    final second = int.tryParse(parts[1]) ?? -1;
    return second >= 16 && second <= 31;
  }
}

class _RankedIp {
  final String ip;
  final int score;
  const _RankedIp(this.ip, this.score);
}

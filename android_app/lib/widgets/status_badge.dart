import 'package:flutter/material.dart';
import 'package:nexclip_core/nexclip_core.dart';
import '../theme/nexclip_theme.dart';

/// Animated connection status pill displayed on Android dashboard and device cards.
class StatusBadge extends StatelessWidget {
  final NexclipConnectionState state;

  const StatusBadge({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (state) {
      NexclipConnectionState.connected => ('Connected', NexclipTheme.emerald),
      NexclipConnectionState.connecting => ('Connecting...', NexclipTheme.cyanAccent),
      NexclipConnectionState.authenticating =>
        ('Authenticating...', NexclipTheme.cyanAccent),
      NexclipConnectionState.reconnecting =>
        ('Reconnecting...', NexclipTheme.amber),
      NexclipConnectionState.error => ('Auth / Link Error', NexclipTheme.coralRed),
      NexclipConnectionState.disconnected =>
        ('Disconnected', NexclipTheme.textSecondary),
    };

    return AnimatedContainer(
      duration: const Duration(milliseconds: 240),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(color: color.withValues(alpha: 0.6), blurRadius: 6),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

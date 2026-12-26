import 'package:flutter/material.dart';
import '../theme/nexclip_theme.dart';

/// NEXCLIP brand mark displaying the generated obsidian-cyan connected-devices logo.
class NexclipLogo extends StatelessWidget {
  final double size;

  const NexclipLogo({super.key, this.size = 44});

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(size * 0.26);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(
          color: NexclipTheme.cyanAccent.withValues(alpha: 0.45),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: NexclipTheme.cyanAccent.withValues(alpha: 0.20),
            blurRadius: 14,
            spreadRadius: 1,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Image.asset(
          'assets/nexclip_logo.png',
          fit: BoxFit.cover,
          filterQuality: FilterQuality.high,
        ),
      ),
    );
  }
}

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';

/// Security utilities for pairing tokens, content hashing, sensitive clipboard
/// filtering, and TLS configuration.
class SecurityService {
  static final Random _secureRandom = Random.secure();

  static const String _tokenAlphabet =
      'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789';

  /// Generates a high-entropy pairing token suitable for QR codes and manual entry.
  static String generatePairingToken({int length = 32}) {
    final buffer = StringBuffer();
    for (var i = 0; i < length; i++) {
      buffer.write(_tokenAlphabet[_secureRandom.nextInt(_tokenAlphabet.length)]);
    }
    return buffer.toString();
  }

  /// Generates a short human-readable pairing code (e.g. `NXC-4821-9034`) for manual pairing.
  static String generateShortPairingCode() {
    String digits(int count) {
      final sb = StringBuffer();
      for (var i = 0; i < count; i++) {
        sb.write(_secureRandom.nextInt(10));
      }
      return sb.toString();
    }

    return 'NXC-${digits(4)}-${digits(4)}';
  }

  /// Generates a persistent device ID prefixed with platform tag.
  static String generateDeviceId(String prefix) {
    final bytes = List<int>.generate(12, (_) => _secureRandom.nextInt(256));
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '$prefix-$hex';
  }

  /// Computes a SHA-256 hex digest of clipboard text for deduplication and loop guards.
  static String hashContent(String content) {
    return sha256.convert(utf8.encode(content)).toString();
  }

  /// Constant-time comparison to avoid timing side-channels on auth tokens.
  static bool constantTimeEquals(String a, String b) {
    final aBytes = utf8.encode(a);
    final bBytes = utf8.encode(b);
    if (aBytes.length != bBytes.length) {
      return false;
    }
    var diff = 0;
    for (var i = 0; i < aBytes.length; i++) {
      diff |= aBytes[i] ^ bBytes[i];
    }
    return diff == 0;
  }

  /// Masks sensitive strings when displayed in UI history lists.
  static String maskText(String text) {
    final trimmed = text.trim();
    if (trimmed.length <= 4) {
      return '••••';
    }
    return '${trimmed.substring(0, 2)}${'•' * 8}${trimmed.substring(trimmed.length - 2)}';
  }

  /// Heuristic safeguard that flags probable passwords, secrets, private keys,
  /// bearer/JWT tokens, and payment card numbers so auto-sync can skip them.
  static bool isLikelySensitive(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return false;

    // Private key blocks
    if (trimmed.contains('-----BEGIN') && trimmed.contains('PRIVATE KEY-----')) {
      return true;
    }

    // Explicit secret/password assignment patterns
    final secretKeyPattern = RegExp(
      r'(password|passwd|pwd|secret|api[_-]?key|access[_-]?token|bearer|private[_-]?key)\s*[:=]\s*\S+',
      caseSensitive: false,
    );
    if (secretKeyPattern.hasMatch(trimmed)) {
      return true;
    }

    // Common cloud/service token prefixes
    final knownTokenPrefix = RegExp(
      r'^(ghp_[A-Za-z0-9]{20,}|gho_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|sk-[A-Za-z0-9_-]{20,}|AKIA[0-9A-Z]{16}|xox[baprs]-[A-Za-z0-9-]{10,})$',
    );
    if (knownTokenPrefix.hasMatch(trimmed)) {
      return true;
    }

    // JWT format: header.payload.signature
    final jwtPattern = RegExp(
      r'^eyJ[A-Za-z0-9_-]{8,}\.eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}$',
    );
    if (jwtPattern.hasMatch(trimmed)) {
      return true;
    }

    // Payment card pattern (13-19 digits with optional spaces/dashes + Luhn check)
    final digitsOnly = trimmed.replaceAll(RegExp(r'[\s-]'), '');
    if (RegExp(r'^\d{13,19}$').hasMatch(digitsOnly) && _passesLuhn(digitsOnly)) {
      return true;
    }

    // Single-line high-complexity password heuristic (no whitespace, mixed char classes, >= 10 chars, not a URL/path)
    if (!trimmed.contains(RegExp(r'\s')) &&
        trimmed.length >= 10 &&
        trimmed.length <= 64 &&
        !trimmed.startsWith('http://') &&
        !trimmed.startsWith('https://') &&
        !trimmed.contains('\\') &&
        !trimmed.startsWith('/')) {
      final hasUpper = trimmed.contains(RegExp(r'[A-Z]'));
      final hasLower = trimmed.contains(RegExp(r'[a-z]'));
      final hasDigit = trimmed.contains(RegExp(r'[0-9]'));
      final hasSpecial = trimmed.contains(RegExp(r'[!@#$%^&*()_+\-=\[\]{};:,.<>?/~`]'));
      final classCount =
          (hasUpper ? 1 : 0) + (hasLower ? 1 : 0) + (hasDigit ? 1 : 0) + (hasSpecial ? 1 : 0);
      if (classCount >= 4) {
        return true;
      }
    }

    return false;
  }

  static bool _passesLuhn(String digits) {
    var sum = 0;
    var alternate = false;
    for (var i = digits.length - 1; i >= 0; i--) {
      var n = int.parse(digits[i]);
      if (alternate) {
        n *= 2;
        if (n > 9) n -= 9;
      }
      sum += n;
      alternate = !alternate;
    }
    return sum % 10 == 0;
  }
}

/// Optional TLS certificate/key configuration for `wss://` local server mode.
class TlsConfig {
  final String certificatePemPath;
  final String privateKeyPemPath;
  final String? privateKeyPassword;
  final String? expectedFingerprintSha256;

  const TlsConfig({
    required this.certificatePemPath,
    required this.privateKeyPemPath,
    this.privateKeyPassword,
    this.expectedFingerprintSha256,
  });

  SecurityContext toServerSecurityContext() {
    final context = SecurityContext();
    context.useCertificateChain(certificatePemPath);
    context.usePrivateKey(privateKeyPemPath, password: privateKeyPassword);
    return context;
  }

  /// Computes SHA-256 fingerprint of an [X509Certificate] DER encoding.
  static String certificateFingerprint(X509Certificate cert) {
    return sha256.convert(cert.der).toString();
  }
}

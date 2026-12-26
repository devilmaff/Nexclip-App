import 'dart:async';

import '../clipboard/clipboard_sync_guard.dart';
import '../models/app_settings.dart';
import '../models/clipboard_item.dart';
import '../models/connection_status.dart';
import '../models/sync_message.dart';
import '../security/security_service.dart';
import '../storage/clipboard_repository.dart';

/// Platform-agnostic clipboard read/write adapter.
abstract class PlatformClipboardAdapter {
  Future<String?> readText();
  Future<void> writeText(String text);
}

/// Coordinates clipboard capture, loop prevention, deduplication, sensitive-data
/// filtering, history persistence, and network message dispatch.
class NexclipSyncController {
  final PlatformClipboardAdapter clipboardAdapter;
  final ClipboardRepository historyRepository;
  final ClipboardSyncGuard syncGuard;
  final Future<bool> Function(SyncMessage message) sendOutboundMessage;
  final void Function(ClipboardItem item)? onIncomingApplied;
  final void Function(String reason)? onSyncSkipped;

  AppSettings _settings;
  DateTime? _lastSyncTime;

  NexclipSyncController({
    required this.clipboardAdapter,
    required this.historyRepository,
    required this.sendOutboundMessage,
    required AppSettings initialSettings,
    ClipboardSyncGuard? syncGuard,
    this.onIncomingApplied,
    this.onSyncSkipped,
  })  : _settings = initialSettings,
        syncGuard = syncGuard ?? ClipboardSyncGuard();

  AppSettings get settings => _settings;
  DateTime? get lastSyncTime => _lastSyncTime;

  void updateSettings(AppSettings next) {
    _settings = next;
  }

  /// Handles an incoming [SyncMessage] from a paired peer.
  /// Returns true if applied to local clipboard, false if ignored as duplicate/invalid.
  Future<bool> handleIncomingMessage(SyncMessage message) async {
    if (message.type != SyncMessageType.clipboard) return false;
    if (message.deviceId == _settings.deviceId) return false;
    if (message.content.isEmpty) return false;

    if (!syncGuard.markMessageIfNew(message.id)) {
      return false;
    }

    syncGuard.recordRemoteWrite(message.content);
    await clipboardAdapter.writeText(message.content);

    final now = DateTime.tryParse(message.timestamp)?.toUtc() ??
        DateTime.now().toUtc();
    _lastSyncTime = now;

    final item = ClipboardItem(
      id: message.id,
      content: message.content,
      contentHash:
          message.contentHash ?? SecurityService.hashContent(message.content),
      sourceDeviceId: message.deviceId,
      sourceDeviceName: message.deviceName ?? 'Remote Device',
      direction: ClipboardDirection.incoming,
      timestamp: now,
      isSensitive: SecurityService.isLikelySensitive(message.content),
    );

    if (_settings.enableHistory) {
      await historyRepository.insertItem(
        item,
        maxItems: _settings.maxHistoryItems,
      );
    }

    onIncomingApplied?.call(item);
    return true;
  }

  /// Sends [text] (or reads the local OS clipboard when [text] is null).
  ///
  /// When [isManual] is false (automatic clipboard monitoring):
  /// - Respects `autoSync` / `manualSyncOnly` settings
  /// - Applies [ClipboardSyncGuard] loop suppression & dedup
  /// - Skips likely sensitive credentials if `skipSensitiveAutoSync` is enabled
  Future<ClipboardItem?> sendClipboardText({
    String? text,
    required String platformName,
    bool isManual = false,
  }) async {
    if (!isManual && (!_settings.autoSync || _settings.manualSyncOnly)) {
      return null;
    }

    final resolvedText = text ?? await clipboardAdapter.readText();
    if (resolvedText == null || resolvedText.isEmpty) {
      return null;
    }

    if (!isManual) {
      if (!syncGuard.shouldBroadcastLocalChange(resolvedText)) {
        return null;
      }
      if (_settings.skipSensitiveAutoSync &&
          SecurityService.isLikelySensitive(resolvedText)) {
        onSyncSkipped?.call(
          'Auto-sync paused for sensitive clipboard item (password/token detected).',
        );
        return null;
      }
    } else {
      syncGuard.primeLocalClipboard(resolvedText);
    }

    final hash = SecurityService.hashContent(resolvedText);
    final message = SyncMessage.create(
      type: SyncMessageType.clipboard,
      deviceId: _settings.deviceId,
      deviceName: _settings.deviceName,
      platform: platformName,
      content: resolvedText,
      contentHash: hash,
    );

    syncGuard.markMessageIfNew(message.id);
    final sent = await sendOutboundMessage(message);
    if (!sent) {
      return null;
    }

    final now = DateTime.now().toUtc();
    _lastSyncTime = now;

    final item = ClipboardItem(
      id: message.id,
      content: resolvedText,
      contentHash: hash,
      sourceDeviceId: _settings.deviceId,
      sourceDeviceName: _settings.deviceName,
      direction: ClipboardDirection.outgoing,
      timestamp: now,
      isSensitive: SecurityService.isLikelySensitive(resolvedText),
    );

    if (_settings.enableHistory) {
      await historyRepository.insertItem(
        item,
        maxItems: _settings.maxHistoryItems,
      );
    }

    return item;
  }
}

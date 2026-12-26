import 'dart:collection';
import '../security/security_service.dart';

/// Prevents duplicate message processing and bidirectional clipboard echo loops.
class ClipboardSyncGuard {
  final Duration remoteSuppressionWindow;
  final int maxTrackedMessageIds;

  final Queue<String> _seenMessageQueue = Queue<String>();
  final Set<String> _seenMessageIds = <String>{};

  String? _lastRemoteAppliedHash;
  DateTime? _lastRemoteAppliedAt;
  String? _lastLocalCapturedHash;

  ClipboardSyncGuard({
    this.remoteSuppressionWindow = const Duration(seconds: 3),
    this.maxTrackedMessageIds = 500,
  });

  /// Returns true if [messageId] has not been seen before and records it.
  /// Returns false when a duplicate frame arrives.
  bool markMessageIfNew(String messageId) {
    if (_seenMessageIds.contains(messageId)) {
      return false;
    }
    _seenMessageIds.add(messageId);
    _seenMessageQueue.addLast(messageId);
    while (_seenMessageQueue.length > maxTrackedMessageIds) {
      final oldest = _seenMessageQueue.removeFirst();
      _seenMessageIds.remove(oldest);
    }
    return true;
  }

  /// Records that [content] was just written to the local OS clipboard due to
  /// a remote sync event, suppressing immediate echo back over the network.
  void recordRemoteWrite(String content, {DateTime? now}) {
    final hash = SecurityService.hashContent(content);
    _lastRemoteAppliedHash = hash;
    _lastRemoteAppliedAt = (now ?? DateTime.now().toUtc());
    _lastLocalCapturedHash = hash;
  }

  /// Checks whether a local clipboard observation for [content] should be
  /// broadcast to peers.
  ///
  /// Returns false when:
  /// - [content] is empty
  /// - [content] matches a recent remote clipboard write within [remoteSuppressionWindow]
  /// - [dedupSameLocal] is true and [content] is identical to the last captured local hash
  bool shouldBroadcastLocalChange(
    String content, {
    bool dedupSameLocal = true,
    DateTime? now,
  }) {
    if (content.isEmpty) {
      return false;
    }
    final currentTime = now ?? DateTime.now().toUtc();
    final hash = SecurityService.hashContent(content);

    if (_lastRemoteAppliedHash == hash && _lastRemoteAppliedAt != null) {
      final elapsed = currentTime.difference(_lastRemoteAppliedAt!);
      if (elapsed <= remoteSuppressionWindow) {
        return false;
      }
    }

    if (dedupSameLocal && _lastLocalCapturedHash == hash) {
      return false;
    }

    _lastLocalCapturedHash = hash;
    return true;
  }

  /// Explicitly updates the last local hash without broadcasting (e.g., on app startup
  /// so the pre-existing OS clipboard isn't unexpectedly sent until copied anew).
  void primeLocalClipboard(String content) {
    if (content.isEmpty) return;
    _lastLocalCapturedHash = SecurityService.hashContent(content);
  }

  /// Clears tracked suppression and dedup state.
  void reset() {
    _seenMessageIds.clear();
    _seenMessageQueue.clear();
    _lastRemoteAppliedHash = null;
    _lastRemoteAppliedAt = null;
    _lastLocalCapturedHash = null;
  }
}

import 'dart:ui';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:nexclip_core/nexclip_core.dart';
import 'package:permission_handler/permission_handler.dart';

/// Manages local Android notifications for clipboard sync and file downloads,
/// displaying the NEXCLIP status icon (`ic_stat_nexclip`) and full-color app logo
/// (`nexclip_notif_logo`).
class AndroidNotificationService {
  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  Future<void> Function(String filePath)? _onOpenFile;

  static const String _smallIcon = 'ic_stat_nexclip';
  static const DrawableResourceAndroidBitmap _appLogoBitmap =
      DrawableResourceAndroidBitmap('nexclip_notif_logo');
  static const Color _accentColor = Color(0xFF00E5FF);

  Future<void> initialize({
    Future<void> Function(String filePath)? onOpenFile,
  }) async {
    _onOpenFile = onOpenFile ?? _onOpenFile;
    if (_initialized) return;
    const androidInit = AndroidInitializationSettings(_smallIcon);
    const settings = InitializationSettings(android: androidInit);
    try {
      await _plugin.initialize(
        settings,
        onDidReceiveNotificationResponse: (NotificationResponse response) {
          final payload = response.payload;
          if (payload != null && payload.isNotEmpty && _onOpenFile != null) {
            _onOpenFile!(payload);
          }
        },
      );
      _initialized = true;
    } catch (_) {}
  }

  Future<bool> requestPermissionIfNeeded() async {
    try {
      final status = await Permission.notification.status;
      if (status.isGranted) return true;
      final result = await Permission.notification.request();
      return result.isGranted;
    } catch (_) {
      return false;
    }
  }

  Future<void> showIncomingSyncNotification({
    required String sourceDeviceName,
    required String preview,
    required bool maskContent,
  }) async {
    if (!_initialized) await initialize();
    final safeBody = maskContent
        ? 'Protected clipboard text received from $sourceDeviceName'
        : (preview.length > 80 ? '${preview.substring(0, 80)}...' : preview);
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        'nexclip_sync',
        'Clipboard Sync',
        channelDescription: 'Alerts when clipboard text arrives from your PC.',
        icon: _smallIcon,
        largeIcon: _appLogoBitmap,
        color: _accentColor,
        importance: Importance.low,
        priority: Priority.low,
      ),
    );
    try {
      await _plugin.show(
        1001,
        'NEXCLIP • Synced from $sourceDeviceName',
        safeBody,
        details,
      );
    } catch (_) {}
  }

  /// Displays or updates an ongoing download progress bar notification with the NEXCLIP logo.
  Future<void> showDownloadProgressNotification({
    required String transferId,
    required String fileName,
    required String sourceDeviceName,
    required int bytesReceived,
    required int totalBytes,
  }) async {
    if (!_initialized) await initialize();
    final notifId = _notificationIdFor(transferId);
    final hasKnownTotal = totalBytes > 0;
    final pct = hasKnownTotal
        ? ((bytesReceived / totalBytes) * 100).clamp(0, 100).round()
        : 0;
    final sizeLabel = hasKnownTotal
        ? '${FileTransferRecord.formatBytes(bytesReceived)} / ${FileTransferRecord.formatBytes(totalBytes)} • $pct%'
        : FileTransferRecord.formatBytes(bytesReceived);

    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        'nexclip_downloads',
        'File Downloads',
        channelDescription:
            'Shows live progress while downloading files from your PC.',
        icon: _smallIcon,
        largeIcon: _appLogoBitmap,
        color: _accentColor,
        importance: Importance.low,
        priority: Priority.low,
        onlyAlertOnce: true,
        ongoing: true,
        autoCancel: false,
        showProgress: true,
        maxProgress: 100,
        progress: pct,
        indeterminate: !hasKnownTotal,
        subText: sourceDeviceName,
      ),
    );

    try {
      await _plugin.show(
        notifId,
        'Downloading $fileName',
        sizeLabel,
        details,
      );
    } catch (_) {}
  }

  /// Replaces the progress notification with a completed download alert carrying the app logo.
  Future<void> showDownloadCompleteNotification({
    required String transferId,
    required String fileName,
    required String sourceDeviceName,
    required int totalBytes,
    required String savedLocation,
    String? openFilePath,
  }) async {
    if (!_initialized) await initialize();
    final notifId = _notificationIdFor(transferId);
    final sizeStr = FileTransferRecord.formatBytes(totalBytes);

    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        'nexclip_downloads_complete',
        'Completed Downloads',
        channelDescription:
            'Alerts when a file download from your PC completes.',
        icon: _smallIcon,
        largeIcon: _appLogoBitmap,
        color: _accentColor,
        importance: Importance.defaultImportance,
        priority: Priority.defaultPriority,
        ongoing: false,
        autoCancel: true,
        subText: sourceDeviceName,
        styleInformation: BigTextStyleInformation(
          '$fileName ($sizeStr)\nSaved to $savedLocation',
        ),
      ),
    );

    try {
      await _plugin.show(
        notifId,
        'Download Complete • $fileName',
        '$sizeStr saved to $savedLocation',
        details,
        payload: openFilePath,
      );
    } catch (_) {}
  }

  /// Shows a failed download notification with the NEXCLIP app logo.
  Future<void> showDownloadFailedNotification({
    required String transferId,
    required String fileName,
    required String reason,
  }) async {
    if (!_initialized) await initialize();
    final notifId = _notificationIdFor(transferId);

    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        'nexclip_downloads_complete',
        'Completed Downloads',
        channelDescription:
            'Alerts when a file download from your PC completes or fails.',
        icon: _smallIcon,
        largeIcon: _appLogoBitmap,
        color: _accentColor,
        importance: Importance.defaultImportance,
        priority: Priority.defaultPriority,
        autoCancel: true,
      ),
    );

    try {
      await _plugin.show(
        notifId,
        'Download Failed • $fileName',
        reason,
        details,
      );
    } catch (_) {}
  }

  int _notificationIdFor(String transferId) {
    return 2000 + (transferId.hashCode.abs() % 100000);
  }
}

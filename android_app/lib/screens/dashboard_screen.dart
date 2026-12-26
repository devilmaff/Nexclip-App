import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:nexclip_core/nexclip_core.dart';
import 'package:provider/provider.dart';

import '../state/android_app_state.dart';
import '../theme/nexclip_theme.dart';
import '../widgets/file_preview_dialog.dart';
import '../widgets/nexclip_logo.dart';
import '../widgets/status_badge.dart';

/// Primary Android dashboard with status, quick-send, Android OS notice,
/// and recent clipboard activity.
class DashboardScreen extends StatefulWidget {
  final VoidCallback onOpenDevices;
  final VoidCallback onOpenHistory;

  const DashboardScreen({
    super.key,
    required this.onOpenDevices,
    required this.onOpenHistory,
  });

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final TextEditingController _quickTextController = TextEditingController();

  @override
  void dispose() {
    _quickTextController.dispose();
    super.dispose();
  }

  String _formatLastSync(DateTime? dt) {
    if (dt == null) return 'Not synced yet';
    final local = dt.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    final ss = local.second.toString().padLeft(2, '0');
    return '$hh:$mm:$ss';
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AndroidAppState>();
    final active = state.activeDevice;
    final recent = state.history.take(4).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        // Brand Header
        Row(
          children: [
            const NexclipLogo(size: 46),
            const SizedBox(width: 14),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'NEXCLIP',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.4,
                      color: NexclipTheme.textPrimary,
                    ),
                  ),
                  Text(
                    'Your Clipboard. Everywhere.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: NexclipTheme.cyanAccent,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            StatusBadge(state: state.connectionState),
          ],
        ),
        const SizedBox(height: 18),

        if (state.statusBanner != null) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: NexclipTheme.cyanAccent.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: NexclipTheme.cyanAccent.withValues(alpha: 0.35),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.info_outline,
                  color: NexclipTheme.cyanAccent,
                  size: 18,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    state.statusBanner!,
                    style: const TextStyle(
                      color: NexclipTheme.textPrimary,
                      fontSize: 13,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: state.clearBanner,
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],

        // Connection Status Hero Card
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: NexclipTheme.cardGradient,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: state.connectionState == NexclipConnectionState.connected
                  ? NexclipTheme.emerald.withValues(alpha: 0.45)
                  : NexclipTheme.borderGlow,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: NexclipTheme.electricBlue.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.laptop_windows_rounded,
                      color: NexclipTheme.cyanAccent,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          active?.deviceName ?? 'No Laptop Paired',
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: NexclipTheme.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          active != null
                              ? '${active.host}:${active.port ?? state.settings.serverPort}'
                              : 'Scan QR or add your Windows IP on Devices',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: NexclipTheme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.schedule_rounded,
                        size: 16,
                        color: NexclipTheme.textSecondary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Last sync: ${_formatLastSync(state.lastSyncTime)}',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: NexclipTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  if (active != null &&
                      state.connectionState == NexclipConnectionState.connected)
                    TextButton(
                      onPressed: state.disconnect,
                      child: const Text('Disconnect'),
                    )
                  else
                    FilledButton.tonal(
                      onPressed: widget.onOpenDevices,
                      child: Text(active == null ? 'Pair Host' : 'Manage Link'),
                    ),
                ],
              ),
              if (state.lastConnectionError != null &&
                  state.connectionState == NexclipConnectionState.error) ...[
                const SizedBox(height: 8),
                Text(
                  state.lastConnectionError!,
                  style: const TextStyle(
                    color: NexclipTheme.coralRed,
                    fontSize: 12,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Quick Clipboard Actions Card
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Quick Clipboard Sync',
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: NexclipTheme.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Send your current Android clipboard or type text below to push directly to Windows.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: NexclipTheme.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () async {
                      await state.sendCurrentClipboardManually();
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: NexclipTheme.cyanAccent,
                      foregroundColor: NexclipTheme.bgDeep,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    icon: const Icon(Icons.content_paste_go_rounded),
                    label: const Text(
                      'Copy & Send Current Clipboard',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _quickTextController,
                  minLines: 4,
                  maxLines: 8,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'Type or paste multi-line text, links, or notes to send...',
                    alignLabelWithHint: true,
                    contentPadding: const EdgeInsets.all(14),
                    suffixIcon: _quickTextController.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear_rounded),
                            tooltip: 'Clear text',
                            onPressed: () {
                              _quickTextController.clear();
                              setState(() {});
                            },
                          )
                        : null,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '${_quickTextController.text.length} chars',
                      style: const TextStyle(
                        fontSize: 12,
                        color: NexclipTheme.textSecondary,
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: () async {
                        final text = _quickTextController.text.trim();
                        if (text.isEmpty) return;
                        final sent = await state.sendCustomText(text);
                        if (sent && mounted) {
                          _quickTextController.clear();
                          setState(() {});
                        }
                      },
                      style: FilledButton.styleFrom(
                        backgroundColor: NexclipTheme.electricBlue,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 12,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: const Icon(Icons.send_rounded, size: 18),
                      label: const Text(
                        'Send Text',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        // File Sharing Card (Up to 2 GB)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.drive_folder_upload_rounded,
                      color: NexclipTheme.cyanAccent,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Share Files (Up to 2 GB)',
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: NexclipTheme.textPrimary,
                        ),
                      ),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () async {
                        final picked = await FilePicker.platform.pickFiles(
                          allowMultiple: false,
                        );
                        final path = picked?.files.single.path;
                        if (path != null && path.isNotEmpty) {
                          await state.sendFile(File(path));
                        }
                      },
                      icon: const Icon(Icons.attach_file_rounded, size: 18),
                      label: const Text('Send File'),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  'Streams documents, videos, APKs, or archives up to 2 GB over local Wi-Fi.',
                  style: TextStyle(
                    fontSize: 12,
                    color: NexclipTheme.textSecondary,
                  ),
                ),
                if (state.fileTransfers.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  ...state.fileTransfers.take(4).map((xfer) {
                    final pct = (xfer.progress * 100).toStringAsFixed(0);
                    final isDone = xfer.status == FileTransferStatus.completed;
                    final isFailed = xfer.status == FileTransferStatus.failed;
                    final isIncoming =
                        xfer.direction == ClipboardDirection.incoming;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: NexclipTheme.bgElevated,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: NexclipTheme.borderGlow),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  isIncoming
                                      ? Icons.download_rounded
                                      : Icons.upload_rounded,
                                  size: 16,
                                  color: isFailed
                                      ? NexclipTheme.coralRed
                                      : isDone
                                          ? NexclipTheme.emerald
                                          : NexclipTheme.cyanAccent,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    xfer.fileName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                                Text(
                                  isDone
                                      ? FileTransferRecord.formatBytes(
                                          xfer.byteLength,
                                        )
                                      : isFailed
                                          ? 'Failed'
                                          : '$pct%',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: isFailed
                                        ? NexclipTheme.coralRed
                                        : isDone
                                            ? NexclipTheme.emerald
                                            : NexclipTheme.cyanAccent,
                                  ),
                                ),
                                if (isDone && xfer.localPath != null) ...[
                                  IconButton(
                                    icon: const Icon(
                                      Icons.preview_rounded,
                                      size: 17,
                                    ),
                                    tooltip: 'Preview file',
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () {
                                      showDialog<void>(
                                        context: context,
                                        builder: (_) => FilePreviewDialog(
                                          record: xfer,
                                          onSaveToInternalStorage: () => state
                                              .saveFileToInternalStorage(xfer),
                                          onSaveToSystemFolder: () => state
                                              .saveFileToPickedFolder(xfer),
                                          onOpenExternal: () => state
                                              .openTransferFile(xfer.localPath!),
                                        ),
                                      );
                                    },
                                  ),
                                  IconButton(
                                    icon: const Icon(
                                      Icons.save_alt_rounded,
                                      size: 17,
                                    ),
                                    tooltip: 'Save to Internal Storage',
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () =>
                                        state.saveFileToInternalStorage(xfer),
                                  ),
                                  IconButton(
                                    icon: const Icon(
                                      Icons.open_in_new_rounded,
                                      size: 17,
                                    ),
                                    tooltip: 'Open file',
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () => state
                                        .openTransferFile(xfer.localPath!),
                                  ),
                                ],
                              ],
                            ),
                            if (!isDone && !isFailed) ...[
                              const SizedBox(height: 6),
                              LinearProgressIndicator(value: xfer.progress),
                            ],
                          ],
                        ),
                      ),
                    );
                  }),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        // Android Background & Clipboard OS Notice
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: NexclipTheme.bgSurface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: NexclipTheme.electricBlue.withValues(alpha: 0.3),
            ),
          ),
          child: const Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.shield_outlined,
                color: NexclipTheme.cyanAccent,
                size: 20,
              ),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Android 10+ privacy policy restricts clipboard reading while apps are in the background. NEXCLIP syncs automatically while open & focused, or anytime you tap Send.',
                  style: TextStyle(
                    fontSize: 12,
                    color: NexclipTheme.textSecondary,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        // Recent Clipboard History
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Recent Clipboard Activity',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: NexclipTheme.textPrimary,
              ),
            ),
            TextButton(
              onPressed: widget.onOpenHistory,
              child: const Text('View All'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (recent.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Icon(
                    Icons.history_toggle_off_rounded,
                    size: 36,
                    color: NexclipTheme.textSecondary.withValues(alpha: 0.7),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'No synced clipboard entries yet.',
                    style: TextStyle(color: NexclipTheme.textSecondary),
                  ),
                ],
              ),
            ),
          )
        else
          ...recent.map((item) {
            final isIncoming = item.direction == ClipboardDirection.incoming;
            final display = (item.isSensitive && state.settings.maskSensitiveContent)
                ? SecurityService.maskText(item.content)
                : item.content;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: (isIncoming
                            ? NexclipTheme.cyanAccent
                            : NexclipTheme.electricBlue)
                        .withValues(alpha: 0.16),
                    child: Icon(
                      isIncoming
                          ? Icons.south_west_rounded
                          : Icons.north_east_rounded,
                      color: isIncoming
                          ? NexclipTheme.cyanAccent
                          : NexclipTheme.electricBlue,
                      size: 18,
                    ),
                  ),
                  title: Text(
                    display,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: NexclipTheme.textPrimary,
                      fontSize: 14,
                    ),
                  ),
                  subtitle: Text(
                    '${item.sourceDeviceName} • ${_formatLastSync(item.timestamp)}',
                    style: const TextStyle(
                      color: NexclipTheme.textSecondary,
                      fontSize: 11.5,
                    ),
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.copy_rounded, size: 19),
                    tooltip: 'Copy to Android clipboard',
                    onPressed: () => state.copyHistoryItemToLocal(item),
                  ),
                ),
              ),
            );
          }),
      ],
    );
  }
}

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nexclip_core/nexclip_core.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../state/windows_app_state.dart';
import '../theme/nexclip_theme.dart';
import '../widgets/file_preview_dialog.dart';

/// Windows desktop dashboard showing server status, LAN IP, QR pairing,
/// connected mobile devices, copy/paste self-test, and live clipboard feed.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final TextEditingController _sendController = TextEditingController();
  String? _selfTestResult;

  @override
  void dispose() {
    _sendController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<WindowsAppState>();
    final status = state.serverStatus;
    final payload = state.buildPairingPayload();
    final recent = state.history.take(5).toList();
    final primaryIp =
        status.localIps.isNotEmpty ? status.localIps.first : 'No LAN IP';

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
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
                  Expanded(child: Text(state.statusBanner!)),
                  IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: state.clearBanner,
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],

          // Top Responsive Grid: Server Status + QR Pairing
          LayoutBuilder(
            builder: (ctx, constraints) {
              final isWide = constraints.maxWidth >= 820;
              final serverCard = _buildServerCard(context, state, status, primaryIp);
              final qrCard = _buildQrCard(context, state, payload, primaryIp, status.port);

              if (isWide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 6, child: serverCard),
                    const SizedBox(width: 18),
                    Expanded(flex: 4, child: qrCard),
                  ],
                );
              }
              return Column(
                children: [
                  serverCard,
                  const SizedBox(height: 16),
                  qrCard,
                ],
              );
            },
          ),
          const SizedBox(height: 18),

          // Manual Send + Copy/Paste Self Test Row
          LayoutBuilder(
            builder: (ctx, constraints) {
              final isWide = constraints.maxWidth >= 820;
              final sendCard = _buildQuickSendCard(state);
              final clientsCard = _buildConnectedDevicesCard(state);

              if (isWide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 6, child: sendCard),
                    const SizedBox(width: 18),
                    Expanded(flex: 4, child: clientsCard),
                  ],
                );
              }
              return Column(
                children: [
                  sendCard,
                  const SizedBox(height: 16),
                  clientsCard,
                ],
              );
            },
          ),
          const SizedBox(height: 22),

          const Text(
            'Recent Synchronized Clipboard',
            style: TextStyle(
              fontSize: 16.5,
              fontWeight: FontWeight.w700,
              color: NexclipTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 10),
          if (recent.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Center(
                  child: Text(
                    'Copy text anywhere on Windows (Ctrl + C) or send from Android to see live history here.',
                    style: TextStyle(color: NexclipTheme.textSecondary),
                  ),
                ),
              ),
            )
          else
            ...recent.map((item) {
              final isMasked =
                  item.isSensitive && state.settings.maskSensitiveContent;
              final preview = isMasked
                  ? SecurityService.maskText(item.content)
                  : item.content;
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Card(
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: (item.direction ==
                                  ClipboardDirection.incoming
                              ? NexclipTheme.cyanAccent
                              : NexclipTheme.electricBlue)
                          .withValues(alpha: 0.16),
                      child: Icon(
                        item.direction == ClipboardDirection.incoming
                            ? Icons.south_west_rounded
                            : Icons.north_east_rounded,
                        color: item.direction == ClipboardDirection.incoming
                            ? NexclipTheme.cyanAccent
                            : NexclipTheme.electricBlue,
                        size: 18,
                      ),
                    ),
                    title: Text(
                      preview,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '${item.sourceDeviceName} • ${item.timestamp.toLocal().toString().substring(0, 19)}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: NexclipTheme.textSecondary,
                      ),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.copy_rounded, size: 19),
                          tooltip: 'Copy to Windows clipboard (Ctrl+V)',
                          onPressed: () =>
                              state.copyToWindowsClipboard(item.content),
                        ),
                        IconButton(
                          icon: const Icon(Icons.send_rounded, size: 19),
                          tooltip: 'Push to connected Android devices',
                          onPressed: () =>
                              state.sendTextToClients(item.content),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildServerCard(
    BuildContext context,
    WindowsAppState state,
    ServerRuntimeStatus status,
    String primaryIp,
  ) {
    final runningColor =
        status.isRunning ? NexclipTheme.emerald : NexclipTheme.coralRed;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: NexclipTheme.cardGradient,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: status.isRunning
              ? NexclipTheme.emerald.withValues(alpha: 0.4)
              : NexclipTheme.borderGlow,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 10,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: runningColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                  border:
                      Border.all(color: runningColor.withValues(alpha: 0.45)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: runningColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      status.isRunning
                          ? 'Server Listening (${status.tlsEnabled ? 'WSS' : 'WS'})'
                          : 'Server Stopped',
                      style: TextStyle(
                        color: runningColor,
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
              if (status.isRunning)
                OutlinedButton.icon(
                  onPressed: state.stopServer,
                  icon: const Icon(Icons.stop_rounded),
                  label: const Text('Stop Server'),
                )
              else
                FilledButton.icon(
                  onPressed: () => state.startServer(),
                  style: FilledButton.styleFrom(
                    backgroundColor: NexclipTheme.cyanAccent,
                    foregroundColor: NexclipTheme.bgDeep,
                  ),
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('Start Server'),
                ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: _infoTile(
                  'Local Wi-Fi IP',
                  primaryIp,
                  trailing: IconButton(
                    icon: const Icon(Icons.copy_rounded, size: 17),
                    tooltip: 'Copy IP',
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: primaryIp));
                    },
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _infoTile(
                  'Port',
                  status.port.toString(),
                  trailing: IconButton(
                    icon: const Icon(Icons.refresh_rounded, size: 17),
                    tooltip: 'Refresh LAN IPs',
                    onPressed: state.refreshIps,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _infoTile(
            'Pairing Token',
            state.pairingToken,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.copy_rounded, size: 17),
                  tooltip: 'Copy Pairing Token',
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: state.pairingToken));
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.autorenew_rounded, size: 17),
                  tooltip: 'Rotate Pairing Token',
                  onPressed: state.rotatePairingToken,
                ),
              ],
            ),
          ),
          if (status.lastError != null) ...[
            const SizedBox(height: 10),
            Text(
              status.lastError!,
              style: const TextStyle(color: NexclipTheme.coralRed, fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }

  Widget _infoTile(String label, String value, {Widget? trailing}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: NexclipTheme.bgElevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: NexclipTheme.borderGlow),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: NexclipTheme.textSecondary,
                  ),
                ),
                const SizedBox(height: 3),
                SelectableText(
                  value,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: NexclipTheme.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          if (trailing != null) trailing,
        ],
      ),
    );
  }

  Widget _buildQrCard(
    BuildContext context,
    WindowsAppState state,
    PairingPayload? payload,
    String ip,
    int port,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          children: [
            const Text(
              'Instant QR Pairing',
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              payload != null
                  ? 'Scan from NEXCLIP Android ($ip:$port)'
                  : 'Connect to Wi-Fi to generate LAN QR code',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12,
                color: NexclipTheme.textSecondary,
              ),
            ),
            const SizedBox(height: 14),
            if (payload != null)
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: QrImageView(
                  data: payload.toQrString(),
                  version: QrVersions.auto,
                  size: 164,
                  backgroundColor: Colors.white,
                ),
              )
            else
              Container(
                width: 164,
                height: 164,
                decoration: BoxDecoration(
                  color: NexclipTheme.bgElevated,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: NexclipTheme.borderGlow),
                ),
                child: const Icon(
                  Icons.wifi_off_rounded,
                  size: 42,
                  color: NexclipTheme.textSecondary,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickSendCard(WindowsAppState state) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Send Text, Share Files (Up to 2 GB) & Self-Test',
              style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _sendController,
              minLines: 5,
              maxLines: 10,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText:
                    'Type or paste multi-line text, snippets, or links to send to Android...',
                alignLabelWithHint: true,
                contentPadding: const EdgeInsets.all(14),
                suffixIcon: _sendController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded),
                        tooltip: 'Clear text',
                        onPressed: () {
                          _sendController.clear();
                          setState(() {});
                        },
                      )
                    : null,
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                '${_sendController.text.length} chars',
                style: const TextStyle(
                  fontSize: 12,
                  color: NexclipTheme.textSecondary,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                FilledButton.icon(
                  onPressed: () async {
                    final txt = _sendController.text.trim();
                    if (txt.isEmpty) return;
                    final ok = await state.sendTextToClients(txt);
                    if (ok && mounted) {
                      _sendController.clear();
                      setState(() {});
                    }
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: NexclipTheme.cyanAccent,
                    foregroundColor: NexclipTheme.bgDeep,
                  ),
                  icon: const Icon(Icons.send_rounded),
                  label: const Text('Send Text to Android'),
                ),
                FilledButton.tonalIcon(
                  onPressed: state.sendCurrentClipboard,
                  icon: const Icon(Icons.content_paste_go_rounded),
                  label: const Text('Push Windows Clipboard'),
                ),
                FilledButton.tonalIcon(
                  onPressed: () async {
                    final picked = await FilePicker.platform.pickFiles(
                      allowMultiple: false,
                    );
                    final path = picked?.files.single.path;
                    if (path != null && path.isNotEmpty) {
                      await state.shareFile(File(path));
                    }
                  },
                  icon: const Icon(Icons.attach_file_rounded),
                  label: const Text('Share File (Up to 2 GB)'),
                ),
                OutlinedButton.icon(
                  onPressed: () async {
                    final probe =
                        'NEXCLIP_TEST_${DateTime.now().millisecondsSinceEpoch}';
                    final readBack = await state.runCopyPasteSelfTest(probe);
                    if (!mounted) return;
                    setState(() {
                      _selfTestResult = readBack == probe
                          ? 'Clipboard Read/Write OK (Ctrl+V ready)'
                          : 'Clipboard test mismatch';
                    });
                  },
                  icon: const Icon(Icons.verified_outlined),
                  label: const Text('Run Copy/Paste Test'),
                ),
              ],
            ),
            const SizedBox(height: 14),
            InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () async {
                final picked = await FilePicker.platform.pickFiles(
                  allowMultiple: true,
                );
                if (picked != null && picked.files.isNotEmpty) {
                  final paths = picked.files
                      .map((f) => f.path)
                      .whereType<String>()
                      .toList();
                  if (paths.isNotEmpty) {
                    await state.handleDroppedPaths(paths);
                  }
                }
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: state.isDraggingFiles
                      ? NexclipTheme.cyanAccent.withValues(alpha: 0.14)
                      : NexclipTheme.bgElevated,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: state.isDraggingFiles
                        ? NexclipTheme.cyanAccent
                        : NexclipTheme.borderGlow,
                    width: state.isDraggingFiles ? 1.8 : 1.0,
                  ),
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.drive_folder_upload_rounded,
                      color: NexclipTheme.cyanAccent,
                      size: 22,
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Drag & Drop Files Anywhere Here',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13.5,
                              color: NexclipTheme.textPrimary,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Drop one or more files from Explorer (up to 2 GB each) or click to browse',
                            style: TextStyle(
                              fontSize: 12,
                              color: NexclipTheme.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (state.fileTransfers.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Text(
                'Shared Files (Up to 2 GB)',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              ...state.fileTransfers.take(4).map((xfer) {
                final isDone = xfer.status == FileTransferStatus.completed;
                final isFailed = xfer.status == FileTransferStatus.failed;
                final pct = (xfer.progress * 100).toStringAsFixed(0);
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
                              xfer.direction == ClipboardDirection.incoming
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
                                '${xfer.fileName} (${FileTransferRecord.formatBytes(xfer.byteLength)})',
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
                                  ? 'Completed'
                                  : isFailed
                                      ? 'Failed'
                                      : '$pct%',
                              style: TextStyle(
                                fontSize: 12,
                                color: isFailed
                                    ? NexclipTheme.coralRed
                                    : isDone
                                        ? NexclipTheme.emerald
                                        : NexclipTheme.cyanAccent,
                              ),
                            ),
                            if (xfer.localPath != null) ...[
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
                                      onSaveToSystemFolder: () =>
                                          state.saveFileToSystemFolder(xfer),
                                      onOpenExternal: () =>
                                          state.openSharedFile(xfer.localPath!),
                                      onRevealInExplorer: () => state
                                          .revealInExplorer(xfer.localPath!),
                                    ),
                                  );
                                },
                              ),
                              IconButton(
                                icon: const Icon(
                                  Icons.save_alt_rounded,
                                  size: 17,
                                ),
                                tooltip: 'Save to System Folder...',
                                visualDensity: VisualDensity.compact,
                                onPressed: () =>
                                    state.saveFileToSystemFolder(xfer),
                              ),
                            ],
                            if (isDone && xfer.localPath != null) ...[
                              IconButton(
                                icon: const Icon(
                                  Icons.open_in_new_rounded,
                                  size: 17,
                                ),
                                tooltip: 'Open file',
                                visualDensity: VisualDensity.compact,
                                onPressed: () =>
                                    state.openSharedFile(xfer.localPath!),
                              ),
                              IconButton(
                                icon: const Icon(
                                  Icons.folder_open_rounded,
                                  size: 17,
                                ),
                                tooltip: 'Show in Explorer',
                                visualDensity: VisualDensity.compact,
                                onPressed: () =>
                                    state.revealInExplorer(xfer.localPath!),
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
            if (_selfTestResult != null) ...[
              const SizedBox(height: 10),
              Text(
                _selfTestResult!,
                style: const TextStyle(
                  color: NexclipTheme.emerald,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildConnectedDevicesCard(WindowsAppState state) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Expanded(
                  child: Text(
                    'Connected Mobile Devices',
                    style:
                        TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Chip(label: Text('${state.connectedClients.length}')),
              ],
            ),
            const SizedBox(height: 10),
            if (state.connectedClients.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'No Android devices currently connected.',
                  style: TextStyle(color: NexclipTheme.textSecondary),
                ),
              )
            else
              ...state.connectedClients.map(
                (c) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(
                    Icons.phone_android_rounded,
                    color: NexclipTheme.emerald,
                  ),
                  title: Text(c.deviceName),
                  subtitle: Text('${c.remoteAddress} • ${c.platform.name}'),
                  trailing: IconButton(
                    icon: const Icon(Icons.link_off_rounded),
                    tooltip: 'Disconnect',
                    onPressed: () => state.disconnectClient(c.deviceId),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

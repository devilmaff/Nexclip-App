import 'package:flutter/material.dart';
import 'package:nexclip_core/nexclip_core.dart';
import 'package:provider/provider.dart';

import '../state/windows_app_state.dart';
import '../theme/nexclip_theme.dart';
import '../widgets/file_preview_dialog.dart';

/// Desktop history viewer showing both clipboard entries and sent/received files
/// with search, filters, in-app preview, Save to System Folder, and Explorer links.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  final TextEditingController _searchController = TextEditingController();
  final Set<String> _revealedIds = <String>{};
  String _filter = 'all';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<WindowsAppState>();

    final clipItems = (_filter == 'files')
        ? const <ClipboardItem>[]
        : state.history.where((item) {
            return switch (_filter) {
              'incoming' => item.direction == ClipboardDirection.incoming,
              'outgoing' => item.direction == ClipboardDirection.outgoing,
              'pinned' => item.pinned,
              _ => true,
            };
          }).toList();

    final fileItems = (_filter == 'clipboard' || _filter == 'pinned')
        ? const <FileTransferRecord>[]
        : state.fileTransfers.where((xfer) {
            return switch (_filter) {
              'incoming' => xfer.direction == ClipboardDirection.incoming,
              'outgoing' => xfer.direction == ClipboardDirection.outgoing,
              _ => true,
            };
          }).toList();

    final entries = <_DesktopHistoryEntry>[
      for (final c in clipItems)
        _DesktopHistoryEntry(timestamp: c.timestamp, clipboard: c),
      for (final f in fileItems)
        _DesktopHistoryEntry(timestamp: f.createdAt, file: f),
    ]..sort((a, b) => b.timestamp.compareTo(a.timestamp));

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchController,
                      onChanged: state.setSearchQuery,
                      decoration: InputDecoration(
                        hintText:
                            'Search Windows clipboard & file transfer history...',
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: _searchController.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear_rounded),
                                onPressed: () {
                                  _searchController.clear();
                                  state.setSearchQuery('');
                                },
                              )
                            : null,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  OutlinedButton.icon(
                    onPressed:
                        (state.history.isEmpty && state.fileTransfers.isEmpty)
                            ? null
                            : state.clearHistory,
                    icon: const Icon(Icons.delete_sweep_rounded),
                    label: const Text('Clear All'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final entry in const [
                    ('all', 'All'),
                    ('files', 'Files'),
                    ('clipboard', 'Clipboard'),
                    ('incoming', 'From Android'),
                    ('outgoing', 'Sent'),
                    ('pinned', 'Pinned'),
                  ])
                    ChoiceChip(
                      label: Text(entry.$2),
                      selected: _filter == entry.$1,
                      onSelected: (_) => setState(() => _filter = entry.$1),
                    ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: entries.isEmpty
              ? const Center(
                  child: Text(
                    'No clipboard or file history items match your filter.',
                    style: TextStyle(color: NexclipTheme.textSecondary),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                  itemCount: entries.length,
                  itemBuilder: (ctx, idx) {
                    final entry = entries[idx];
                    if (entry.file != null) {
                      return _buildFileCard(context, state, entry.file!);
                    }
                    return _buildClipboardCard(state, entry.clipboard!);
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildFileCard(
    BuildContext context,
    WindowsAppState state,
    FileTransferRecord xfer,
  ) {
    final isIncoming = xfer.direction == ClipboardDirection.incoming;
    final hasFile = xfer.localPath != null && xfer.localPath!.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                isIncoming
                    ? Icons.file_download_rounded
                    : Icons.file_upload_rounded,
                color: NexclipTheme.cyanAccent,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${isIncoming ? 'Received from' : 'Sent to'} ${xfer.peerDeviceName} • ${xfer.createdAt.toLocal().toString().substring(0, 19)}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: NexclipTheme.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '${xfer.fileName} (${FileTransferRecord.formatBytes(xfer.byteLength)}) • ${xfer.status.name.toUpperCase()}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14.5,
                      ),
                    ),
                    if (xfer.exportedPath != null || xfer.localPath != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        xfer.exportedPath ?? xfer.localPath!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: NexclipTheme.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (hasFile) ...[
                IconButton(
                  icon: const Icon(Icons.preview_rounded, size: 19),
                  tooltip: 'Preview file',
                  onPressed: () {
                    showDialog<void>(
                      context: context,
                      builder: (_) => FilePreviewDialog(
                        record: xfer,
                        onSaveToSystemFolder: () =>
                            state.saveFileToSystemFolder(xfer),
                        onOpenExternal: () =>
                            state.openSharedFile(xfer.localPath!),
                        onRevealInExplorer: () =>
                            state.revealInExplorer(xfer.localPath!),
                      ),
                    );
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.save_alt_rounded, size: 19),
                  tooltip: 'Save to System Folder...',
                  onPressed: () => state.saveFileToSystemFolder(xfer),
                ),
                IconButton(
                  icon: const Icon(Icons.open_in_new_rounded, size: 19),
                  tooltip: 'Open file',
                  onPressed: () => state.openSharedFile(xfer.localPath!),
                ),
                IconButton(
                  icon: const Icon(Icons.folder_open_rounded, size: 19),
                  tooltip: 'Show in Explorer',
                  onPressed: () => state.revealInExplorer(xfer.localPath!),
                ),
              ],
              IconButton(
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  size: 19,
                  color: NexclipTheme.coralRed,
                ),
                tooltip: 'Delete entry',
                onPressed: () => state.deleteFileTransfer(xfer.transferId),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildClipboardCard(WindowsAppState state, ClipboardItem item) {
    final isMasked = item.isSensitive &&
        state.settings.maskSensitiveContent &&
        !_revealedIds.contains(item.id);
    final display =
        isMasked ? SecurityService.maskText(item.content) : item.content;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                item.direction == ClipboardDirection.incoming
                    ? Icons.south_west_rounded
                    : Icons.north_east_rounded,
                color: NexclipTheme.cyanAccent,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${item.sourceDeviceName} • ${item.timestamp.toLocal().toString().substring(0, 19)}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: NexclipTheme.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    SelectableText(display),
                  ],
                ),
              ),
              if (item.isSensitive && state.settings.maskSensitiveContent)
                IconButton(
                  icon: Icon(
                    isMasked
                        ? Icons.visibility_rounded
                        : Icons.visibility_off_rounded,
                    size: 19,
                  ),
                  onPressed: () {
                    setState(() {
                      if (isMasked) {
                        _revealedIds.add(item.id);
                      } else {
                        _revealedIds.remove(item.id);
                      }
                    });
                  },
                ),
              IconButton(
                icon: Icon(
                  item.pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                  size: 19,
                  color: item.pinned ? NexclipTheme.cyanAccent : null,
                ),
                onPressed: () => state.togglePinHistoryItem(item),
              ),
              IconButton(
                icon: const Icon(Icons.copy_rounded, size: 19),
                tooltip: 'Copy to Windows clipboard',
                onPressed: () => state.copyToWindowsClipboard(item.content),
              ),
              IconButton(
                icon: const Icon(Icons.send_rounded, size: 19),
                tooltip: 'Send to Android',
                onPressed: () => state.sendTextToClients(item.content),
              ),
              IconButton(
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  size: 19,
                  color: NexclipTheme.coralRed,
                ),
                onPressed: () => state.deleteHistoryItem(item.id),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DesktopHistoryEntry {
  final DateTime timestamp;
  final ClipboardItem? clipboard;
  final FileTransferRecord? file;

  const _DesktopHistoryEntry({
    required this.timestamp,
    this.clipboard,
    this.file,
  });
}

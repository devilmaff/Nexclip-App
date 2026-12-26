import 'package:flutter/material.dart';
import 'package:nexclip_core/nexclip_core.dart';
import 'package:provider/provider.dart';

import '../state/android_app_state.dart';
import '../theme/nexclip_theme.dart';
import '../widgets/file_preview_dialog.dart';

/// Searchable, filterable Android history screen showing both clipboard entries
/// and sent/received files with preview and internal-storage export actions.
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

  Future<void> _confirmClearAll(
    BuildContext context,
    AndroidAppState state,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: NexclipTheme.bgSurface,
        title: const Text('Clear All History?'),
        content: const Text(
          'This removes all locally saved clipboard and file transfer entries on this Android device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: NexclipTheme.coralRed,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Clear All'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await state.clearHistory();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AndroidAppState>();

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

    final entries = <_HistoryEntry>[
      for (final c in clipItems)
        _HistoryEntry(timestamp: c.timestamp, clipboard: c),
      for (final f in fileItems)
        _HistoryEntry(timestamp: f.createdAt, file: f),
    ]..sort((a, b) => b.timestamp.compareTo(a.timestamp));

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  onChanged: state.setSearchQuery,
                  decoration: InputDecoration(
                    hintText: 'Search clipboard & file history...',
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
              const SizedBox(width: 8),
              IconButton.outlined(
                onPressed: (state.history.isEmpty && state.fileTransfers.isEmpty)
                    ? null
                    : () => _confirmClearAll(context, state),
                icon: const Icon(Icons.delete_sweep_rounded),
                tooltip: 'Clear all history',
              ),
            ],
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(
            children: [
              for (final entry in const [
                ('all', 'All'),
                ('files', 'Files'),
                ('clipboard', 'Clipboard'),
                ('incoming', 'From Windows'),
                ('outgoing', 'Sent'),
                ('pinned', 'Pinned'),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(entry.$2),
                    selected: _filter == entry.$1,
                    onSelected: (_) => setState(() => _filter = entry.$1),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: entries.isEmpty
              ? const Center(
                  child: Text(
                    'No matching clipboard or file history items.',
                    style: TextStyle(color: NexclipTheme.textSecondary),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  itemCount: entries.length,
                  itemBuilder: (ctx, index) {
                    final entry = entries[index];
                    if (entry.file != null) {
                      return _buildFileHistoryCard(
                        context,
                        state,
                        entry.file!,
                      );
                    }
                    return _buildClipboardHistoryCard(
                      state,
                      entry.clipboard!,
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildFileHistoryCard(
    BuildContext context,
    AndroidAppState state,
    FileTransferRecord xfer,
  ) {
    final isIncoming = xfer.direction == ClipboardDirection.incoming;
    final hasFile = xfer.localPath != null && xfer.localPath!.isNotEmpty;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    isIncoming
                        ? Icons.file_download_rounded
                        : Icons.file_upload_rounded,
                    size: 18,
                    color: NexclipTheme.cyanAccent,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${isIncoming ? 'Received from' : 'Sent to'} ${xfer.peerDeviceName}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: NexclipTheme.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    xfer.createdAt.toLocal().toString().substring(0, 19),
                    style: const TextStyle(
                      fontSize: 11,
                      color: NexclipTheme.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                xfer.fileName,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: NexclipTheme.textPrimary,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '${FileTransferRecord.formatBytes(xfer.byteLength)} • ${xfer.status.name.toUpperCase()}'
                '${xfer.exportedPath != null ? '\nSaved: ${xfer.exportedPath}' : ''}',
                style: const TextStyle(
                  fontSize: 12,
                  color: NexclipTheme.textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 4,
                alignment: WrapAlignment.end,
                children: [
                  if (hasFile) ...[
                    IconButton(
                      icon: const Icon(Icons.preview_rounded, size: 19),
                      tooltip: 'Preview',
                      onPressed: () {
                        showDialog<void>(
                          context: context,
                          builder: (_) => FilePreviewDialog(
                            record: xfer,
                            onSaveToInternalStorage: () =>
                                state.saveFileToInternalStorage(xfer),
                            onSaveToSystemFolder: () =>
                                state.saveFileToPickedFolder(xfer),
                            onOpenExternal: () =>
                                state.openTransferFile(xfer.localPath!),
                          ),
                        );
                      },
                    ),
                    IconButton(
                      icon: const Icon(Icons.save_alt_rounded, size: 19),
                      tooltip: 'Save to Internal Storage',
                      onPressed: () => state.saveFileToInternalStorage(xfer),
                    ),
                    IconButton(
                      icon: const Icon(Icons.folder_copy_rounded, size: 19),
                      tooltip: 'Save to Folder',
                      onPressed: () => state.saveFileToPickedFolder(xfer),
                    ),
                    IconButton(
                      icon: const Icon(Icons.open_in_new_rounded, size: 19),
                      tooltip: 'Open',
                      onPressed: () => state.openTransferFile(xfer.localPath!),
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
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildClipboardHistoryCard(
    AndroidAppState state,
    ClipboardItem item,
  ) {
    final isMasked = item.isSensitive &&
        state.settings.maskSensitiveContent &&
        !_revealedIds.contains(item.id);
    final shownText =
        isMasked ? SecurityService.maskText(item.content) : item.content;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    item.direction == ClipboardDirection.incoming
                        ? Icons.south_west_rounded
                        : Icons.north_east_rounded,
                    size: 16,
                    color: NexclipTheme.cyanAccent,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      item.sourceDeviceName,
                      style: const TextStyle(
                        fontSize: 12,
                        color: NexclipTheme.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (item.isSensitive)
                    const Padding(
                      padding: EdgeInsets.only(right: 6),
                      child: Icon(
                        Icons.lock_outline_rounded,
                        size: 15,
                        color: NexclipTheme.amber,
                      ),
                    ),
                  Text(
                    item.timestamp.toLocal().toString().substring(0, 19),
                    style: const TextStyle(
                      fontSize: 11,
                      color: NexclipTheme.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SelectableText(
                shownText,
                style: const TextStyle(
                  fontSize: 14,
                  color: NexclipTheme.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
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
                      item.pinned
                          ? Icons.push_pin_rounded
                          : Icons.push_pin_outlined,
                      size: 19,
                      color: item.pinned ? NexclipTheme.cyanAccent : null,
                    ),
                    onPressed: () => state.togglePinHistoryItem(item),
                  ),
                  IconButton(
                    icon: const Icon(Icons.send_rounded, size: 19),
                    tooltip: 'Resend to Windows',
                    onPressed: () => state.sendCustomText(item.content),
                  ),
                  IconButton(
                    icon: const Icon(Icons.copy_rounded, size: 19),
                    tooltip: 'Copy to Android clipboard',
                    onPressed: () => state.copyHistoryItemToLocal(item),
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
            ],
          ),
        ),
      ),
    );
  }
}

class _HistoryEntry {
  final DateTime timestamp;
  final ClipboardItem? clipboard;
  final FileTransferRecord? file;

  const _HistoryEntry({
    required this.timestamp,
    this.clipboard,
    this.file,
  });
}

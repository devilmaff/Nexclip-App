import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:nexclip_core/nexclip_core.dart';
import 'package:path/path.dart' as p;

import '../theme/nexclip_theme.dart';

/// Desktop preview modal for images, text/code snippets (first 64 KB),
/// and binary file details with Save-to-System and Explorer actions.
class FilePreviewDialog extends StatelessWidget {
  final FileTransferRecord record;
  final Future<void> Function()? onSaveToSystemFolder;
  final Future<void> Function()? onOpenExternal;
  final Future<void> Function()? onRevealInExplorer;

  const FilePreviewDialog({
    super.key,
    required this.record,
    this.onSaveToSystemFolder,
    this.onOpenExternal,
    this.onRevealInExplorer,
  });

  static const Set<String> _imageExts = {
    '.png',
    '.jpg',
    '.jpeg',
    '.webp',
    '.gif',
    '.bmp',
  };

  static const Set<String> _textExts = {
    '.txt',
    '.md',
    '.json',
    '.csv',
    '.log',
    '.xml',
    '.yaml',
    '.yml',
    '.dart',
    '.py',
    '.js',
    '.ts',
    '.html',
    '.css',
    '.ini',
    '.conf',
    '.sh',
    '.ps1',
  };

  Future<String> _loadTextPreview(File file) async {
    const maxBytes = 65536;
    final chunks = <int>[];
    await for (final chunk in file.openRead(0, maxBytes)) {
      chunks.addAll(chunk);
      if (chunks.length >= maxBytes) break;
    }
    final decoded = utf8.decode(chunks, allowMalformed: true);
    if (record.byteLength > maxBytes) {
      return '$decoded\n\n--- Preview truncated at 64 KB (${FileTransferRecord.formatBytes(record.byteLength)} total) ---';
    }
    return decoded;
  }

  @override
  Widget build(BuildContext context) {
    final path = record.localPath;
    final file = (path != null && path.isNotEmpty) ? File(path) : null;
    final exists = file != null && file.existsSync();
    final ext = p.extension(record.fileName).toLowerCase();

    return Dialog(
      backgroundColor: NexclipTheme.bgSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: NexclipTheme.borderGlow),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720, maxHeight: 640),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.preview_rounded,
                    color: NexclipTheme.cyanAccent,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          record.fileName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '${FileTransferRecord.formatBytes(record.byteLength)} • ${record.direction == ClipboardDirection.incoming ? 'Received from' : 'Sent to'} ${record.peerDeviceName}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: NexclipTheme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Flexible(
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: NexclipTheme.bgDeep,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: NexclipTheme.borderGlow),
                  ),
                  child: !exists
                      ? const Center(
                          child: Text(
                            'Local file is not available on disk for preview.',
                            style: TextStyle(color: NexclipTheme.textSecondary),
                          ),
                        )
                      : _imageExts.contains(ext)
                          ? InteractiveViewer(
                              child: Center(
                                child: Image.file(file, fit: BoxFit.contain),
                              ),
                            )
                          : _textExts.contains(ext)
                              ? FutureBuilder<String>(
                                  future: _loadTextPreview(file),
                                  builder: (ctx, snap) {
                                    if (!snap.hasData) {
                                      return const Center(
                                        child: CircularProgressIndicator(),
                                      );
                                    }
                                    return SingleChildScrollView(
                                      child: SelectableText(
                                        snap.data!,
                                        style: const TextStyle(
                                          fontFamily: 'monospace',
                                          fontSize: 13,
                                          height: 1.45,
                                        ),
                                      ),
                                    );
                                  },
                                )
                              : Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Icon(
                                      Icons.insert_drive_file_rounded,
                                      size: 48,
                                      color: NexclipTheme.cyanAccent,
                                    ),
                                    const SizedBox(height: 10),
                                    Text(
                                      'Type: ${ext.isEmpty ? 'Binary file' : ext.toUpperCase()}',
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Size: ${FileTransferRecord.formatBytes(record.byteLength)}',
                                    ),
                                    const SizedBox(height: 4),
                                    SelectableText(
                                      'Path: ${record.exportedPath ?? record.localPath}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: NexclipTheme.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.end,
                children: [
                  if (exists && onSaveToSystemFolder != null)
                    FilledButton.tonalIcon(
                      onPressed: () async {
                        await onSaveToSystemFolder!();
                      },
                      icon: const Icon(Icons.save_alt_rounded, size: 18),
                      label: const Text('Save to System Folder...'),
                    ),
                  if (exists && onRevealInExplorer != null)
                    OutlinedButton.icon(
                      onPressed: () async {
                        await onRevealInExplorer!();
                      },
                      icon: const Icon(Icons.folder_open_rounded, size: 18),
                      label: const Text('Show in Explorer'),
                    ),
                  if (exists && onOpenExternal != null)
                    FilledButton.icon(
                      onPressed: () async {
                        await onOpenExternal!();
                      },
                      style: FilledButton.styleFrom(
                        backgroundColor: NexclipTheme.cyanAccent,
                        foregroundColor: NexclipTheme.bgDeep,
                      ),
                      icon: const Icon(Icons.open_in_new_rounded, size: 18),
                      label: const Text('Open File'),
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

import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';
import 'package:nexclip_core/nexclip_core.dart';
import 'package:win32/win32.dart';

/// Native Win32 clipboard monitor and UTF-16 (`CF_UNICODETEXT`) reader/writer.
///
/// Uses `GetClipboardSequenceNumber()` to detect OS clipboard mutations without
/// holding the clipboard open, avoiding contention with Ctrl+C / Ctrl+V in other apps.
class WindowsClipboardService implements PlatformClipboardAdapter {
  final StreamController<String> _changesController =
      StreamController<String>.broadcast();
  Timer? _pollTimer;
  int _lastSequenceNumber = -1;

  Stream<String> get clipboardChanges => _changesController.stream;

  void startMonitoring({Duration interval = const Duration(milliseconds: 300)}) {
    if (!Platform.isWindows) return;
    _pollTimer?.cancel();
    _lastSequenceNumber = GetClipboardSequenceNumber();
    _pollTimer = Timer.periodic(interval, (_) {
      final currentSeq = GetClipboardSequenceNumber();
      if (currentSeq != 0 && currentSeq != _lastSequenceNumber) {
        _lastSequenceNumber = currentSeq;
        unawaited(_emitCurrentIfText());
      }
    });
  }

  void stopMonitoring() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  Future<void> _emitCurrentIfText() async {
    final text = await readText();
    if (text != null && text.isNotEmpty && !_changesController.isClosed) {
      _changesController.add(text);
    }
  }

  @override
  Future<String?> readText() async {
    if (!Platform.isWindows) {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      return data?.text;
    }

    if (OpenClipboard(NULL) == 0) {
      // Fallback to Flutter clipboard channel if another app briefly holds lock.
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      return data?.text;
    }

    try {
      if (IsClipboardFormatAvailable(CF_UNICODETEXT) == 0) {
        return null;
      }
      final handle = GetClipboardData(CF_UNICODETEXT);
      if (handle == 0) return null;
      final hMem = Pointer<Void>.fromAddress(handle);
      final ptr = GlobalLock(hMem);
      if (ptr == nullptr) return null;
      try {
        return ptr.cast<Utf16>().toDartString();
      } finally {
        GlobalUnlock(hMem);
      }
    } finally {
      CloseClipboard();
    }
  }

  @override
  Future<void> writeText(String text) async {
    if (!Platform.isWindows) {
      await Clipboard.setData(ClipboardData(text: text));
      return;
    }

    if (OpenClipboard(NULL) == 0) {
      await Clipboard.setData(ClipboardData(text: text));
      _lastSequenceNumber = GetClipboardSequenceNumber();
      return;
    }

    try {
      EmptyClipboard();
      final units = text.toNativeUtf16();
      final byteLength = (text.length + 1) * 2;
      final hMem = GlobalAlloc(GMEM_MOVEABLE, byteLength);
      if (hMem == nullptr) {
        calloc.free(units);
        await Clipboard.setData(ClipboardData(text: text));
        return;
      }
      final dst = GlobalLock(hMem).cast<Uint16>();
      if (dst == nullptr) {
        GlobalFree(hMem);
        calloc.free(units);
        await Clipboard.setData(ClipboardData(text: text));
        return;
      }
      final src = units.cast<Uint16>();
      for (var i = 0; i <= text.length; i++) {
        dst[i] = src[i];
      }
      GlobalUnlock(hMem);
      calloc.free(units);

      if (SetClipboardData(CF_UNICODETEXT, hMem.address) == 0) {
        GlobalFree(hMem);
      }
    } finally {
      CloseClipboard();
      _lastSequenceNumber = GetClipboardSequenceNumber();
    }
  }

  Future<void> dispose() async {
    stopMonitoring();
    await _changesController.close();
  }
}

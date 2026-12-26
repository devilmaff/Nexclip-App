import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/file_transfer_record.dart';
import '../security/security_service.dart';

/// Streaming HTTP/HTTPS client for transferring files up to 2 GiB without
/// buffering the file in memory.
class NexclipFileTransferClient {
  static HttpClient _buildHttpClient({
    required bool useTls,
    String? expectedTlsFingerprint,
  }) {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 15);
    if (useTls) {
      client.badCertificateCallback =
          (X509Certificate cert, String host, int port) {
        if (expectedTlsFingerprint != null &&
            expectedTlsFingerprint.isNotEmpty) {
          final actual = TlsConfig.certificateFingerprint(cert);
          return SecurityService.constantTimeEquals(
            actual.toLowerCase(),
            expectedTlsFingerprint.toLowerCase(),
          );
        }
        return false;
      };
    }
    return client;
  }

  /// Streams [file] up to [nexclipMaxFileSizeBytes] directly to the Windows host.
  static Future<void> uploadFile({
    required String host,
    required int port,
    required String token,
    required String deviceId,
    required String deviceName,
    required String transferId,
    required File file,
    bool useTls = false,
    String? expectedTlsFingerprint,
    void Function(int bytesSent, int totalBytes)? onProgress,
  }) async {
    final totalBytes = await file.length();
    if (totalBytes > nexclipMaxFileSizeBytes) {
      throw const FormatException(
        'File exceeds the 2 GB (2 GiB) transfer limit.',
      );
    }

    final scheme = useTls ? 'https' : 'http';
    final uri = Uri.parse('$scheme://$host:$port/files/upload');
    final client = _buildHttpClient(
      useTls: useTls,
      expectedTlsFingerprint: expectedTlsFingerprint,
    );

    try {
      final request = await client.postUrl(uri);
      request.bufferOutput = false;
      request.contentLength = totalBytes;
      request.headers.set('X-Nexclip-Token', token);
      request.headers.set('X-Nexclip-Device-Id', deviceId);
      request.headers.set(
        'X-Nexclip-Device-Name',
        Uri.encodeComponent(deviceName),
      );
      request.headers.set('X-Nexclip-Transfer-Id', transferId);
      request.headers.set(
        'X-Nexclip-File-Name',
        Uri.encodeComponent(p.basename(file.path)),
      );
      request.headers.contentType = ContentType.binary;

      var sent = 0;
      var lastEmit = DateTime.fromMillisecondsSinceEpoch(0);
      final stream = file.openRead().map((chunk) {
        sent += chunk.length;
        final now = DateTime.now();
        if (sent == totalBytes ||
            now.difference(lastEmit).inMilliseconds >= 120) {
          lastEmit = now;
          onProgress?.call(sent, totalBytes);
        }
        return chunk;
      });

      await request.addStream(stream);
      final response = await request.close();
      final body = await utf8.decoder.bind(response).join();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          'Upload rejected (${response.statusCode}): $body',
          uri: uri,
        );
      }
      onProgress?.call(totalBytes, totalBytes);
    } finally {
      client.close(force: true);
    }
  }

  /// Streams a hosted file from the Windows host directly to [destinationPath].
  static Future<File> downloadFile({
    required String host,
    required int port,
    required String token,
    required String transferId,
    required String destinationPath,
    required int expectedBytes,
    bool useTls = false,
    String? expectedTlsFingerprint,
    void Function(int bytesReceived, int totalBytes)? onProgress,
  }) async {
    if (expectedBytes > nexclipMaxFileSizeBytes) {
      throw const FormatException(
        'File exceeds the 2 GB (2 GiB) transfer limit.',
      );
    }

    final scheme = useTls ? 'https' : 'http';
    final uri = Uri.parse('$scheme://$host:$port/files/download/$transferId');
    final client = _buildHttpClient(
      useTls: useTls,
      expectedTlsFingerprint: expectedTlsFingerprint,
    );

    final partFile = File('$destinationPath.part');
    await partFile.parent.create(recursive: true);

    try {
      final request = await client.getUrl(uri);
      request.headers.set('X-Nexclip-Token', token);
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        final msg = await utf8.decoder.bind(response).join();
        throw HttpException(
          'Download failed (${response.statusCode}): $msg',
          uri: uri,
        );
      }

      final total = response.contentLength > 0
          ? response.contentLength
          : expectedBytes;
      final sink = partFile.openWrite();
      var received = 0;
      var lastEmit = DateTime.fromMillisecondsSinceEpoch(0);

      try {
        await for (final chunk in response) {
          sink.add(chunk);
          received += chunk.length;
          if (received > nexclipMaxFileSizeBytes) {
            throw const FormatException('Incoming stream exceeded 2 GB limit.');
          }
          final now = DateTime.now();
          if (received == total ||
              now.difference(lastEmit).inMilliseconds >= 120) {
            lastEmit = now;
            onProgress?.call(received, total);
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }

      final finalFile = File(destinationPath);
      if (await finalFile.exists()) {
        await finalFile.delete();
      }
      await partFile.rename(finalFile.path);
      onProgress?.call(received, total);
      return finalFile;
    } catch (_) {
      if (await partFile.exists()) {
        await partFile.delete();
      }
      rethrow;
    } finally {
      client.close(force: true);
    }
  }
}

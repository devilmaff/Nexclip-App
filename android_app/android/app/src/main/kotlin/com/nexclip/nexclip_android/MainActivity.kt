package com.nexclip.nexclip_android

import android.content.ClipData
import android.content.ClipboardManager
import android.content.ContentValues
import android.content.Context
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.webkit.MimeTypeMap
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream

class MainActivity : FlutterActivity() {
    private val clipboardChannelName = "com.nexclip/clipboard"
    private val filesChannelName = "com.nexclip/files"
    private var clipboardMethodChannel: MethodChannel? = null
    private var clipboardManager: ClipboardManager? = null
    private var isListening = false
    private val mainHandler = Handler(Looper.getMainLooper())

    private val clipListener = ClipboardManager.OnPrimaryClipChangedListener {
        mainHandler.post {
            if (!hasWindowFocus()) return@post
            val text = readPrimaryClipText()
            if (!text.isNullOrEmpty()) {
                clipboardMethodChannel?.invokeMethod("onClipboardChanged", text)
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        clipboardManager = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
        clipboardMethodChannel =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, clipboardChannelName)

        clipboardMethodChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "readText" -> {
                    result.success(readPrimaryClipText())
                }
                "writeText" -> {
                    val text = call.argument<String>("text") ?: ""
                    val ok = writePrimaryClipText(text)
                    result.success(ok)
                }
                "hasWindowFocus" -> {
                    result.success(hasWindowFocus())
                }
                "startListening" -> {
                    if (!isListening) {
                        clipboardManager?.addPrimaryClipChangedListener(clipListener)
                        isListening = true
                    }
                    result.success(true)
                }
                "stopListening" -> {
                    if (isListening) {
                        clipboardManager?.removePrimaryClipChangedListener(clipListener)
                        isListening = false
                    }
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, filesChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "saveToDownloads" -> {
                        val sourcePath = call.argument<String>("sourcePath")
                        val fileName = call.argument<String>("fileName") ?: "nexclip_file"
                        if (sourcePath.isNullOrEmpty()) {
                            result.error("ARG_ERROR", "sourcePath is required", null)
                            return@setMethodCallHandler
                        }
                        Thread {
                            try {
                                val savedLocation = copyToPublicDownloads(sourcePath, fileName)
                                mainHandler.post { result.success(savedLocation) }
                            } catch (e: Exception) {
                                mainHandler.post {
                                    result.error("SAVE_ERROR", e.message ?: "Failed to save", null)
                                }
                            }
                        }.start()
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun copyToPublicDownloads(sourcePath: String, fileName: String): String {
        val sourceFile = File(sourcePath)
        if (!sourceFile.exists()) {
            throw IllegalStateException("Source file not found")
        }

        val ext = fileName.substringAfterLast('.', "").lowercase()
        val mimeType = MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext)
            ?: "application/octet-stream"

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, fileName)
                put(MediaStore.Downloads.MIME_TYPE, mimeType)
                put(
                    MediaStore.Downloads.RELATIVE_PATH,
                    "${Environment.DIRECTORY_DOWNLOADS}/NEXCLIP"
                )
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val resolver = contentResolver
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("Unable to create entry in Downloads")

            try {
                resolver.openOutputStream(uri)?.use { out ->
                    FileInputStream(sourceFile).use { input ->
                        input.copyTo(out, 65536)
                    }
                } ?: throw IllegalStateException("Unable to open Downloads output stream")

                values.clear()
                values.put(MediaStore.Downloads.IS_PENDING, 0)
                resolver.update(uri, values, null, null)
            } catch (e: Exception) {
                resolver.delete(uri, null, null)
                throw e
            }
            return "Internal storage/Download/NEXCLIP/$fileName"
        } else {
            @Suppress("DEPRECATION")
            val downloadsDir = Environment.getExternalStoragePublicDirectory(
                Environment.DIRECTORY_DOWNLOADS
            )
            val targetDir = File(downloadsDir, "NEXCLIP")
            if (!targetDir.exists()) targetDir.mkdirs()
            val outFile = File(targetDir, fileName)
            FileInputStream(sourceFile).use { input ->
                FileOutputStream(outFile).use { out ->
                    input.copyTo(out, 65536)
                }
            }
            return outFile.absolutePath
        }
    }

    private fun readPrimaryClipText(): String? {
        return try {
            val manager = clipboardManager ?: return null
            if (!manager.hasPrimaryClip()) return null
            val clip = manager.primaryClip ?: return null
            if (clip.itemCount <= 0) return null
            clip.getItemAt(0).coerceToText(this)?.toString()
        } catch (_: SecurityException) {
            null
        } catch (_: Exception) {
            null
        }
    }

    private fun writePrimaryClipText(text: String): Boolean {
        return try {
            val manager = clipboardManager ?: return false
            val clip = ClipData.newPlainText("NEXCLIP", text)
            manager.setPrimaryClip(clip)
            true
        } catch (_: Exception) {
            false
        }
    }

    override fun onDestroy() {
        if (isListening) {
            clipboardManager?.removePrimaryClipChangedListener(clipListener)
            isListening = false
        }
        super.onDestroy()
    }
}

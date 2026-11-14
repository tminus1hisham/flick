package dev.local.flick

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.InputStream

/** The most a backup may be. Far above a real one, and it bounds what a wrong file can pull into memory. */
const val BACKUP_LIMIT = 16 * 1024 * 1024

/** Null when [input] holds more than [limit] bytes. */
fun readBounded(input: InputStream, limit: Int): ByteArray? {
    val out = ByteArrayOutputStream()
    val chunk = ByteArray(64 * 1024)
    while (true) {
        val read = input.read(chunk)
        if (read < 0) return out.toByteArray()
        if (out.size() + read > limit) return null
        out.write(chunk, 0, read)
    }
}

/**
 * MethodChannel "flick/backup": the system file picker, so no storage permission is needed and the
 * person chooses where the file lives. Spec: design/backup.md.
 */
class BackupFiles(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "flick/backup")
    private var reply: MethodChannel.Result? = null
    private var text: String? = null

    init {
        channel.setMethodCallHandler { call, result ->
            if (reply != null) {
                result.error("busy", null, null)
                return@setMethodCallHandler
            }
            when (call.method) {
                "save" -> {
                    text = call.argument<String>("text")
                    start(result, CREATE, Intent(Intent.ACTION_CREATE_DOCUMENT)
                        .addCategory(Intent.CATEGORY_OPENABLE)
                        .setType("application/json")
                        .putExtra(Intent.EXTRA_TITLE, call.argument<String>("name")))
                }
                "open" -> start(result, OPEN, Intent(Intent.ACTION_OPEN_DOCUMENT)
                    .addCategory(Intent.CATEGORY_OPENABLE)
                    .setType("*/*")
                    .putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("application/json", "application/octet-stream", "text/plain")))
                else -> result.notImplemented()
            }
        }
    }

    private fun start(result: MethodChannel.Result, code: Int, intent: Intent) {
        try {
            reply = result
            activity.startActivityForResult(intent, code)
        } catch (_: ActivityNotFoundException) {
            reply = null
            text = null
            result.error("noHandler", null, null)
        }
    }

    /** True when [requestCode] was one of this picker's. */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != CREATE && requestCode != OPEN) return false
        val result = reply ?: return true
        reply = null
        val content = text
        text = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return true
        }
        Thread {
            try {
                val answer: Any? = if (requestCode == CREATE) write(uri, content ?: "") else read(uri)
                activity.runOnUiThread { result.success(answer) }
            } catch (_: TooLarge) {
                activity.runOnUiThread { result.error("tooLarge", null, null) }
            } catch (_: Exception) {
                // A provider can fail in many ways (IO, security, a cloud account gone): each is "couldn't".
                activity.runOnUiThread { result.error("io", null, null) }
            }
        }.start()
        return true
    }

    private fun write(uri: Uri, content: String): String {
        val resolver = activity.contentResolver
        try {
            val out = resolver.openOutputStream(uri, "wt") ?: throw IllegalStateException("No output stream")
            out.use { it.write(content.toByteArray()) }
        } catch (e: Exception) {
            // The picker created an empty document; don't leave it looking like a backup.
            runCatching { DocumentsContract.deleteDocument(resolver, uri) }
            throw e
        }
        return resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { row ->
            if (row.moveToFirst()) row.getString(0) else null
        } ?: uri.lastPathSegment ?: "backup"
    }

    private fun read(uri: Uri): ByteArray {
        val input = activity.contentResolver.openInputStream(uri) ?: throw IllegalStateException("No input stream")
        return input.use { readBounded(it, BACKUP_LIMIT) } ?: throw TooLarge()
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        reply = null
        text = null
    }

    private class TooLarge : Exception()

    private companion object {
        const val CREATE = 7301
        const val OPEN = 7302
    }
}

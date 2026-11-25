package org.haluboy.pemudamasjid

import android.Manifest
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

class PdfDownloads(private val activity: MainActivity) {
    private data class Export(val name: String, val data: ByteArray, val result: MethodChannel.Result)
    private var pending: Export? = null
    companion object {
        private const val PERMISSION = 202
        private const val MIME = "application/pdf"
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "simpan" -> {
                    val file = Export(requireNotNull(call.argument("nama")), requireNotNull(call.argument("bytes")), result)
                    require((file.name.startsWith("Laporan_") || file.name.startsWith("Laporan ")) &&
                        file.name.endsWith(".pdf") &&
                        !file.name.contains('/') && !file.name.contains('\\'))
                    if (Build.VERSION.SDK_INT < 29 &&
                        activity.checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) != PackageManager.PERMISSION_GRANTED) {
                        check(pending == null)
                        pending = file
                        activity.requestPermissions(arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE), PERMISSION)
                    } else {
                        save(file)
                    }
                }
                "buka" -> {
                    val uri = Uri.parse(requireNotNull(call.argument<String>("uri")))
                    require(uri.scheme == "content")
                    activity.startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(uri, MIME)
                        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (error: Exception) {
            result.error("PDF", error.message, null)
        }
    }

    fun onPermission(code: Int, granted: Boolean) {
        if (code != PERMISSION) return
        val file = pending ?: return
        pending = null
        if (granted) save(file) else file.result.error("PDF_STORAGE", null, null)
    }

    private fun save(file: Export) {
        Thread {
            try {
                val result = if (Build.VERSION.SDK_INT >= 29) mediaStore(file) else legacy(file)
                activity.runOnUiThread { file.result.success(result) }
            } catch (error: Exception) {
                activity.runOnUiThread { file.result.error("PDF", error.message, null) }
            }
        }.start()
    }

    private fun name(base: String, number: Int) =
        if (number == 1) base else "${base.removeSuffix(".pdf")} ($number).pdf"

    @android.annotation.TargetApi(29)
    private fun mediaStore(file: Export): Map<String, String> {
        val collection = MediaStore.Downloads.EXTERNAL_CONTENT_URI
        val directory = "${Environment.DIRECTORY_DOWNLOADS}/Pemuda Masjid/"
        val resolver = activity.contentResolver
        val columnName = MediaStore.Downloads.DISPLAY_NAME
        val relativePath = MediaStore.Downloads.RELATIVE_PATH
        var number = 1
        while (true) {
            val exists = resolver.query(collection, arrayOf(columnName),
                "$relativePath = ? AND $columnName = ?", arrayOf(directory, name(file.name, number)), null)
                ?.use { it.moveToFirst() } ?: false
            if (!exists) break
            number++
        }
        val display = name(file.name, number)
        val uri = checkNotNull(resolver.insert(collection, ContentValues().apply {
            put(columnName, display)
            put(relativePath, directory)
            put(MediaStore.Downloads.MIME_TYPE, MIME)
            put(MediaStore.Downloads.IS_PENDING, 1)
        }))
        try {
            checkNotNull(resolver.openOutputStream(uri)).use { it.write(file.data) }
            check(resolver.update(uri, ContentValues().apply { put(MediaStore.Downloads.IS_PENDING, 0) }, null, null) == 1)
            val actual = resolver.query(uri, arrayOf(columnName), null, null, null)
                ?.use { if (it.moveToFirst()) it.getString(0) else null } ?: display
            return mapOf("uri" to uri.toString(), "nama" to actual)
        } catch (error: Exception) {
            resolver.delete(uri, null, null)
            throw error
        }
    }

    @Suppress("DEPRECATION")
    private fun legacy(file: Export): Map<String, String> {
        val folder = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), "Pemuda Masjid")
        check(folder.isDirectory || folder.mkdirs())
        var number = 1
        var output: File
        do {
            output = File(folder, name(file.name, number++))
        } while (!output.createNewFile())
        try {
            output.writeBytes(file.data)
            val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.laporan", output)
            MediaScannerConnection.scanFile(activity, arrayOf(output.absolutePath), arrayOf(MIME), null)
            return mapOf("uri" to uri.toString(), "nama" to output.name)
        } catch (error: Exception) {
            output.delete()
            throw error
        }
    }
}

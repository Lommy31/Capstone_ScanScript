package com.example.workstream_c

import android.Manifest
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Dipakai tombol "Buka Pengaturan" saat izin kamera ditolak.
        // Sengaja pakai MethodChannel kecil agar tidak perlu dependency
        // permission_handler hanya untuk membuka halaman pengaturan app.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "scanscript/app_settings",
        ).setMethodCallHandler { call, result ->
            if (call.method == "open") {
                try {
                    val intent = Intent(
                        Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.fromParts("package", packageName, null),
                    ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    startActivity(intent)
                    result.success(true)
                } catch (e: Exception) {
                    result.success(false)
                }
            } else {
                result.notImplemented()
            }
        }

        // "Simpan .txt": tulis byte UTF-8 ke Download/ScanScript.
        // Android 10+ lewat MediaStore (tanpa izin); Android 9- ke folder
        // Download publik (butuh WRITE_EXTERNAL_STORAGE).
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "scanscript/export",
        ).setMethodCallHandler { call, result ->
            if (call.method != "saveTxt") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val fileName = call.argument<String>("fileName")
            val bytes = call.argument<ByteArray>("bytes")
            if (fileName.isNullOrBlank() || bytes == null) {
                result.error("bad_args", "fileName/bytes kosong", null)
                return@setMethodCallHandler
            }
            try {
                val location = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    saveWithMediaStore(fileName, bytes)
                } else {
                    if (!hasLegacyWritePermission()) {
                        requestLegacyWritePermission()
                        result.error("permission_denied", "Izin penyimpanan ditolak", null)
                        return@setMethodCallHandler
                    }
                    saveLegacy(fileName, bytes)
                }
                result.success(location)
            } catch (e: SecurityException) {
                result.error("permission_denied", e.message, null)
            } catch (e: IOException) {
                val message = e.message ?: ""
                val full = message.contains("ENOSPC") ||
                    message.contains("No space left", ignoreCase = true)
                result.error(if (full) "storage_full" else "io_error", message, null)
            } catch (e: Exception) {
                result.error("io_error", e.message, null)
            }
        }
    }

    @android.annotation.TargetApi(Build.VERSION_CODES.Q)
    private fun saveWithMediaStore(fileName: String, bytes: ByteArray): String {
        val resolver = contentResolver
        val values = ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, fileName)
            put(MediaStore.Downloads.MIME_TYPE, "text/plain")
            put(
                MediaStore.Downloads.RELATIVE_PATH,
                Environment.DIRECTORY_DOWNLOADS + "/ScanScript",
            )
            put(MediaStore.Downloads.IS_PENDING, 1)
        }
        val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
            ?: throw IOException("Gagal membuat file di Download")
        try {
            val stream = resolver.openOutputStream(uri)
                ?: throw IOException("Gagal membuka file")
            stream.use { it.write(bytes) }
            val done = ContentValues().apply {
                put(MediaStore.Downloads.IS_PENDING, 0)
            }
            resolver.update(uri, done, null, null)
        } catch (e: Exception) {
            resolver.delete(uri, null, null)
            throw e
        }
        return "Download/ScanScript/$fileName"
    }

    private fun hasLegacyWritePermission(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.M ||
            checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) ==
            PackageManager.PERMISSION_GRANTED

    private fun requestLegacyWritePermission() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            requestPermissions(arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE), 4021)
        }
    }

    @Suppress("DEPRECATION")
    private fun saveLegacy(fileName: String, bytes: ByteArray): String {
        val dir = File(
            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
            "ScanScript",
        )
        if (!dir.exists() && !dir.mkdirs()) throw IOException("Gagal membuat folder")
        val file = File(dir, fileName)
        file.writeBytes(bytes)
        return "Download/ScanScript/$fileName"
    }
}

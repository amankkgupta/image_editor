package com.devhoppers.imageutils

import android.content.ContentValues
import android.media.MediaScannerConnection
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File
import java.io.FileInputStream
import java.io.IOException

class MainActivity : FlutterActivity() {
    private val channelName = "com.devhoppers.imageutils/files"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        // Copying large images or PDFs must not block the Android UI thread.
        MethodChannel(
            messenger,
            channelName,
            StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue(),
        ).setMethodCallHandler { call, result ->
                if (call.method != "saveToPublicStorage") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }

                val filePath = call.argument<String>("filePath")
                val fileName = call.argument<String>("fileName")
                val mimeType = call.argument<String>("mimeType") ?: "application/octet-stream"
                val subDir = call.argument<String>("subDir") ?: "Image Utils"

                if (filePath.isNullOrBlank() || fileName.isNullOrBlank()) {
                    result.error("invalid_args", "filePath and fileName are required", null)
                    return@setMethodCallHandler
                }

                try {
                    val savedPath = saveToPublicStorage(
                        sourcePath = filePath,
                        fileName = fileName,
                        mimeType = mimeType,
                        subDir = subDir,
                        useGallery = call.argument<Boolean>("useGallery") == true,
                        preserveExisting = call.argument<Boolean>("preserveExisting") == true,
                    )
                    result.success(savedPath)
                } catch (error: Exception) {
                    result.error("save_failed", error.message, null)
                }
            }
    }

    private fun saveToPublicStorage(
        sourcePath: String,
        fileName: String,
        mimeType: String,
        subDir: String,
        useGallery: Boolean,
        preserveExisting: Boolean,
    ): String {
        val source = File(sourcePath)
        if (!source.exists()) {
            throw IOException("Source file does not exist: $sourcePath")
        }

        val useDocuments = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
            mimeType == "application/pdf"
        val publicDirectory = when {
            useGallery -> Environment.DIRECTORY_PICTURES
            useDocuments -> Environment.DIRECTORY_DOCUMENTS
            else -> Environment.DIRECTORY_DOWNLOADS
        }
        val relativePath = if (subDir.isBlank()) {
            publicDirectory
        } else {
            "$publicDirectory/$subDir"
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, fileName)
                put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
                put(MediaStore.MediaColumns.RELATIVE_PATH, relativePath)
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }

            val resolver = applicationContext.contentResolver
            val collection = when {
                useGallery -> MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
                useDocuments -> MediaStore.Files.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
                else -> MediaStore.Downloads.EXTERNAL_CONTENT_URI
            }
            val uri = resolver.insert(collection, values)
                ?: throw IOException("Failed to create MediaStore entry in $relativePath")

            try {
                resolver.openOutputStream(uri)?.use { output ->
                    FileInputStream(source).use { input -> input.copyTo(output) }
                } ?: throw IOException("Failed to open output stream for $fileName")

                values.clear()
                values.put(MediaStore.MediaColumns.IS_PENDING, 0)
                if (resolver.update(uri, values, null, null) == 0) {
                    throw IOException("Failed to publish MediaStore entry for $fileName")
                }
            } catch (error: Exception) {
                resolver.delete(uri, null, null)
                throw error
            }

            val actualName = runCatching {
                resolver.query(uri, arrayOf(MediaStore.MediaColumns.DISPLAY_NAME), null, null, null)
                    ?.use { cursor -> if (cursor.moveToFirst()) cursor.getString(0) else null }
            }.getOrNull() ?: fileName
            return "$relativePath/$actualName"
        }

        val publicRoot = Environment.getExternalStoragePublicDirectory(publicDirectory)
        val targetDir = if (subDir.isBlank()) publicRoot else File(publicRoot, subDir)
        if (!targetDir.exists() && !targetDir.mkdirs()) {
            throw IOException("Unable to create directory: ${targetDir.path}")
        }

        var target = File(targetDir, fileName)
        if (preserveExisting) {
            val stem = fileName.substringBeforeLast('.')
            val extension = fileName.removePrefix(stem)
            var suffix = 2
            while (!target.createNewFile()) {
                target = File(targetDir, "${stem}_${suffix++}$extension")
            }
            try {
                target.outputStream().use { output ->
                    FileInputStream(source).use { input -> input.copyTo(output) }
                }
            } catch (error: Exception) {
                target.delete()
                throw error
            }
        } else {
            source.copyTo(target, overwrite = true)
        }
        if (useGallery) {
            MediaScannerConnection.scanFile(this, arrayOf(target.absolutePath), arrayOf(mimeType), null)
        }
        return target.absolutePath
    }
}

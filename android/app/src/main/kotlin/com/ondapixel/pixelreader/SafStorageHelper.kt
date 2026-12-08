package com.ondapixel.pixelreader

import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import android.provider.DocumentsContract
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.security.MessageDigest
import java.util.Locale
import java.util.UUID
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Operações nativas de Storage Access Framework (SAF) para varredura de pastas,
 * cálculo de fingerprint compatível com Dart, materialização sob demanda em cache,
 * renderização de capa de PDF via PdfRenderer e exclusão de documentos.
 */
object SafStorageHelper {
    private const val CHUNK_BYTES = 65536
    private const val MASK_32 = 0xFFFFFFFFL
    private const val SAF_BOOKS_CACHE_DIR = "saf_books"
    private const val SAF_TMP_CACHE_DIR = "saf_tmp"
    private const val MAX_BOOK_CACHE_BYTES = 350L * 1024L * 1024L
    private const val STREAM_BUFFER_BYTES = 65536

    fun takePersistablePermission(context: Context, treeUri: Uri, intentFlags: Int) {
        val resolver = context.contentResolver
        val rwFlags = intentFlags and
            (Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
        val desiredFlags = if ((rwFlags and Intent.FLAG_GRANT_READ_URI_PERMISSION) != 0) {
            rwFlags
        } else {
            Intent.FLAG_GRANT_READ_URI_PERMISSION
        }

        try {
            resolver.takePersistableUriPermission(treeUri, desiredFlags)
        } catch (_: SecurityException) {
            try {
                resolver.takePersistableUriPermission(
                    treeUri,
                    Intent.FLAG_GRANT_READ_URI_PERMISSION,
                )
            } catch (_: SecurityException) {
            }
        }
    }

    fun releasePersistablePermission(context: Context, treeUriString: String) {
        try {
            val uri = Uri.parse(treeUriString)
            val flags = Intent.FLAG_GRANT_READ_URI_PERMISSION or
                Intent.FLAG_GRANT_WRITE_URI_PERMISSION
            context.contentResolver.releasePersistableUriPermission(uri, flags)
        } catch (_: Throwable) {
        }
    }

    fun getPersistedFolders(context: Context): List<String> {
        return context.contentResolver.persistedUriPermissions
            .filter { it.isReadPermission }
            .map { it.uri.toString() }
    }

    fun scanTree(context: Context, treeUriString: String): List<Map<String, Any?>> {
        val rootUri = Uri.parse(treeUriString)
        val rootDocId = try {
            DocumentsContract.getTreeDocumentId(rootUri)
        } catch (_: Throwable) {
            return emptyList()
        }

        val resolver = context.contentResolver
        val rootLabel = resolveRootFolderLabel(resolver, rootUri, rootDocId)
        val results = ArrayList<Map<String, Any?>>()
        val visitedDocIds = HashSet<String>()

        walkDocumentTree(
            resolver = resolver,
            rootUri = rootUri,
            parentDocId = rootDocId,
            currentFolderLabel = rootLabel,
            visitedDocIds = visitedDocIds,
            results = results,
        )

        return results
    }

    private fun walkDocumentTree(
        resolver: ContentResolver,
        rootUri: Uri,
        parentDocId: String,
        currentFolderLabel: String,
        visitedDocIds: MutableSet<String>,
        results: MutableList<Map<String, Any?>>,
    ) {
        if (!visitedDocIds.add(parentDocId)) return

        val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(rootUri, parentDocId)
        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
            DocumentsContract.Document.COLUMN_SIZE,
            DocumentsContract.Document.COLUMN_LAST_MODIFIED,
        )

        val subfolders = ArrayList<Pair<String, String>>()

        try {
            resolver.query(childrenUri, projection, null, null, null)?.use { cursor ->
                val idIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DOCUMENT_ID)
                val nameIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
                val mimeIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_MIME_TYPE)
                val sizeIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_SIZE)
                val modIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_LAST_MODIFIED)

                while (cursor.moveToNext()) {
                    val docId = if (idIdx >= 0) cursor.getString(idIdx) else null
                    val displayName = if (nameIdx >= 0) cursor.getString(nameIdx) else null
                    if (docId.isNullOrBlank() || displayName.isNullOrBlank()) continue
                    if (displayName.startsWith(".")) continue

                    val mimeType = if (mimeIdx >= 0) cursor.getString(mimeIdx) else null
                    if (mimeType == DocumentsContract.Document.MIME_TYPE_DIR) {
                        val nextLabel = if (currentFolderLabel.isBlank()) {
                            displayName
                        } else {
                            "$currentFolderLabel/$displayName"
                        }
                        subfolders.add(docId to nextLabel)
                        continue
                    }

                    val lowerName = displayName.lowercase(Locale.ROOT)
                    val isSupported = lowerName.endsWith(".pdf") ||
                        lowerName.endsWith(".epub") ||
                        mimeType == "application/pdf" ||
                        mimeType == "application/epub+zip"
                    if (!isSupported) continue

                    val fileSize = if (sizeIdx >= 0 && !cursor.isNull(sizeIdx)) {
                        cursor.getLong(sizeIdx)
                    } else {
                        0L
                    }
                    val modifiedAt = if (modIdx >= 0 && !cursor.isNull(modIdx)) {
                        cursor.getLong(modIdx)
                    } else {
                        0L
                    }

                    val docUri = DocumentsContract.buildDocumentUriUsingTree(rootUri, docId)
                    val fingerprint = computeFingerprint(resolver, docUri)

                    results.add(
                        hashMapOf(
                            "path" to docUri.toString(),
                            "title" to deriveTitle(displayName),
                            "folderPath" to currentFolderLabel,
                            "fileSize" to fileSize,
                            "modifiedAt" to modifiedAt,
                            "fingerprint" to fingerprint,
                        ),
                    )
                }
            }
        } catch (_: Throwable) {
            return
        }

        for ((subDocId, subLabel) in subfolders) {
            walkDocumentTree(
                resolver = resolver,
                rootUri = rootUri,
                parentDocId = subDocId,
                currentFolderLabel = subLabel,
                visitedDocIds = visitedDocIds,
                results = results,
            )
        }
    }

    private fun resolveRootFolderLabel(
        resolver: ContentResolver,
        rootUri: Uri,
        rootDocId: String,
    ): String {
        val colonIndex = rootDocId.indexOf(':')
        if (colonIndex != -1) {
            val volume = rootDocId.substring(0, colonIndex)
            val relative = rootDocId.substring(colonIndex + 1).trim('/')
            if (relative.isNotEmpty()) {
                return relative
            }
            if (volume == "primary") {
                return "Armazenamento interno"
            }
            return volume
        }

        try {
            val docUri = DocumentsContract.buildDocumentUriUsingTree(rootUri, rootDocId)
            resolver.query(
                docUri,
                arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME),
                null,
                null,
                null,
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val name = cursor.getString(0)
                    if (!name.isNullOrBlank()) return name
                }
            }
        } catch (_: Throwable) {
        }

        return "Pasta selecionada"
    }

    private fun deriveTitle(filename: String): String {
        val dotIndex = filename.lastIndexOf('.')
        val withoutExt = if (dotIndex > 0) filename.substring(0, dotIndex) else filename
        val cleaned = withoutExt.replace('_', ' ').trim()
        return cleaned.ifEmpty { filename }
    }

    /**
     * Calcula uma assinatura idêntica bit-a-bit a `computeFileFingerprintSync` em Dart:
     * tamanho em hex + hash FNV-1a/customizado dos primeiros 64 KB e últimos 64 KB.
     */
    private fun computeFingerprint(resolver: ContentResolver, docUri: Uri): String? {
        return try {
            resolver.openFileDescriptor(docUri, "r")?.use { pfd ->
                FileInputStream(pfd.fileDescriptor).channel.use { channel ->
                    val length = channel.size()
                    if (length <= 0L) return null

                    val headCount = min(length, CHUNK_BYTES.toLong()).toInt()
                    val head = ByteArray(headCount)
                    if (!readFullyAt(channel, 0L, head, headCount)) {
                        return null
                    }

                    var tail = ByteArray(0)
                    var tailCount = 0
                    if (length > CHUNK_BYTES.toLong()) {
                        val tailStart = max(0L, length - CHUNK_BYTES.toLong())
                        tailCount = (length - tailStart).toInt()
                        tail = ByteArray(tailCount)
                        if (!readFullyAt(channel, tailStart, tail, tailCount)) {
                            return null
                        }
                    }

                    var h1 = 0x811C9DC5L
                    var h2 = 0x9E3779B9L

                    fun feed(bytes: ByteArray, count: Int, salt: Long) {
                        h1 = ((h1 xor salt) * 0x01000193L) and MASK_32
                        h2 = (((h2 shl 5) xor (h2 ushr 2)) + salt) and MASK_32
                        for (i in 0 until count) {
                            val b = (bytes[i].toInt() and 0xFF).toLong()
                            h1 = ((h1 xor b) * 0x01000193L) and MASK_32
                            h2 = ((h2 * 33L) xor (b + i.toLong())) and MASK_32
                        }
                    }

                    feed(head, headCount, 0x1F2E3D4CL)
                    if (tailCount > 0) {
                        feed(tail, tailCount, 0x5A6B7C8DL)
                    }

                    val sizeHex = length.toString(16)
                    val h1Hex = h1.toString(16).padStart(8, '0')
                    val h2Hex = h2.toString(16).padStart(8, '0')
                    "${sizeHex}_$h1Hex$h2Hex"
                }
            }
        } catch (_: Throwable) {
            null
        }
    }

    private fun readFullyAt(
        channel: java.nio.channels.FileChannel,
        offset: Long,
        target: ByteArray,
        count: Int,
    ): Boolean {
        channel.position(offset)
        val buffer = ByteBuffer.wrap(target, 0, count)
        while (buffer.hasRemaining()) {
            val read = channel.read(buffer)
            if (read <= 0) break
        }
        return !buffer.hasRemaining()
    }

    fun materializeToCache(
        context: Context,
        docUriString: String,
        fileSize: Long,
        modifiedAt: Long,
        extension: String,
    ): String {
        val ext = normalizeExtension(extension)
        val cacheDir = File(context.cacheDir, SAF_BOOKS_CACHE_DIR).apply { mkdirs() }
        val key = buildCacheKey(docUriString, fileSize, modifiedAt)
        val target = File(cacheDir, "$key$ext")

        if (target.exists() && target.length() > 0L && (fileSize <= 0L || target.length() == fileSize)) {
            target.setLastModified(System.currentTimeMillis())
            return target.absolutePath
        }

        val partFile = File(cacheDir, "$key$ext.part.${UUID.randomUUID()}")
        try {
            val uri = Uri.parse(docUriString)
            val input = context.contentResolver.openInputStream(uri)
                ?: throw IllegalStateException("Não foi possível abrir o documento para leitura.")
            input.use { stream ->
                FileOutputStream(partFile).use { output ->
                    val buffer = ByteArray(STREAM_BUFFER_BYTES)
                    while (true) {
                        val read = stream.read(buffer)
                        if (read <= 0) break
                        output.write(buffer, 0, read)
                    }
                    output.flush()
                }
            }

            if (target.exists()) {
                target.delete()
            }
            if (!partFile.renameTo(target)) {
                partFile.copyTo(target, overwrite = true)
                partFile.delete()
            }
            target.setLastModified(System.currentTimeMillis())
        } finally {
            if (partFile.exists()) {
                partFile.delete()
            }
        }

        evictCacheIfNeeded(cacheDir, keepFile = target)
        return target.absolutePath
    }

    fun copyToTempFile(
        context: Context,
        docUriString: String,
        extension: String,
    ): String {
        val ext = normalizeExtension(extension)
        val tmpDir = File(context.cacheDir, SAF_TMP_CACHE_DIR).apply { mkdirs() }
        val target = File(tmpDir, "${UUID.randomUUID()}$ext")
        val uri = Uri.parse(docUriString)
        val input = context.contentResolver.openInputStream(uri)
            ?: throw IllegalStateException("Não foi possível abrir o documento temporário.")
        input.use { stream ->
            FileOutputStream(target).use { output ->
                val buffer = ByteArray(STREAM_BUFFER_BYTES)
                while (true) {
                    val read = stream.read(buffer)
                    if (read <= 0) break
                    output.write(buffer, 0, read)
                }
                output.flush()
            }
        }
        return target.absolutePath
    }

    fun renderPdfCover(
        context: Context,
        docUriString: String,
        targetPath: String,
        targetWidth: Int,
    ): Boolean {
        val uri = Uri.parse(docUriString)
        val targetFile = File(targetPath)
        targetFile.parentFile?.mkdirs()
        val tempFile = File(targetFile.parentFile, "${targetFile.name}.part.${UUID.randomUUID()}")

        var pfd: android.os.ParcelFileDescriptor? = null
        var renderer: PdfRenderer? = null
        var page: PdfRenderer.Page? = null
        var bitmap: Bitmap? = null

        return try {
            pfd = context.contentResolver.openFileDescriptor(uri, "r") ?: return false
            renderer = PdfRenderer(pfd)
            if (renderer.pageCount <= 0) return false

            page = renderer.openPage(0)
            val safeWidth = targetWidth.coerceAtLeast(1)
            val aspect = if (page.width > 0) {
                page.height.toFloat() / page.width.toFloat()
            } else {
                1.414f
            }
            val targetHeight = (safeWidth * aspect).roundToInt().coerceIn(120, 520)

            bitmap = Bitmap.createBitmap(safeWidth, targetHeight, Bitmap.Config.ARGB_8888)
            bitmap.eraseColor(Color.WHITE)
            page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)

            FileOutputStream(tempFile).use { out ->
                if (!bitmap.compress(Bitmap.CompressFormat.JPEG, 82, out)) {
                    return false
                }
                out.flush()
            }

            if (targetFile.exists()) {
                targetFile.delete()
            }
            if (!tempFile.renameTo(targetFile)) {
                tempFile.copyTo(targetFile, overwrite = true)
                tempFile.delete()
            }
            targetFile.exists() && targetFile.length() > 0L
        } catch (_: Throwable) {
            false
        } finally {
            try {
                page?.close()
            } catch (_: Throwable) {
            }
            try {
                renderer?.close()
            } catch (_: Throwable) {
            }
            try {
                pfd?.close()
            } catch (_: Throwable) {
            }
            bitmap?.recycle()
            if (tempFile.exists()) {
                tempFile.delete()
            }
        }
    }

    fun deleteDocument(
        context: Context,
        docUriString: String,
        fileSize: Long,
        modifiedAt: Long,
        extension: String,
    ): Boolean {
        val deleted = try {
            DocumentsContract.deleteDocument(context.contentResolver, Uri.parse(docUriString))
        } catch (_: Throwable) {
            false
        }

        if (deleted) {
            try {
                val cacheDir = File(context.cacheDir, SAF_BOOKS_CACHE_DIR)
                if (cacheDir.exists()) {
                    val key = buildCacheKey(docUriString, fileSize, modifiedAt)
                    val ext = normalizeExtension(extension)
                    File(cacheDir, "$key$ext").delete()
                }
            } catch (_: Throwable) {
            }
        }

        return deleted
    }

    private fun normalizeExtension(extension: String): String {
        val cleaned = extension.trim().lowercase(Locale.ROOT)
        return when {
            cleaned == ".epub" || cleaned == "epub" -> ".epub"
            else -> ".pdf"
        }
    }

    private fun buildCacheKey(docUriString: String, fileSize: Long, modifiedAt: Long): String {
        val digest = MessageDigest.getInstance("SHA-256")
            .digest("$docUriString|$modifiedAt|$fileSize".toByteArray(Charsets.UTF_8))
        val sb = StringBuilder(24)
        for (i in 0 until 12) {
            sb.append(String.format(Locale.ROOT, "%02x", digest[i]))
        }
        return sb.toString()
    }

    private fun evictCacheIfNeeded(cacheDir: File, keepFile: File) {
        val files = cacheDir.listFiles()?.filter { it.isFile } ?: return
        var totalBytes = files.sumOf { it.length() }
        if (totalBytes <= MAX_BOOK_CACHE_BYTES) return

        val sortedOldestFirst = files
            .filter { it.absolutePath != keepFile.absolutePath }
            .sortedBy { it.lastModified() }

        for (file in sortedOldestFirst) {
            if (totalBytes <= MAX_BOOK_CACHE_BYTES) break
            val len = file.length()
            if (file.delete()) {
                totalBytes -= len
            }
        }
    }
}

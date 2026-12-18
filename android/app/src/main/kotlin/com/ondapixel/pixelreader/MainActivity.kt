package com.ondapixel.pixelreader

import android.app.Activity
import android.content.ClipData
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import android.provider.Settings
import android.view.KeyEvent
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    companion object {
        private const val UPDATER_CHANNEL = "com.ondapixel.pixelreader/updater"
        private const val PLAY_UPDATE_EVENTS_CHANNEL = "com.ondapixel.pixelreader/play_update_events"
        private const val TTS_CHANNEL = "com.ondapixel.pixelreader/tts"
        private const val TTS_EVENTS_CHANNEL = "com.ondapixel.pixelreader/tts_events"
        private const val VOLUME_KEYS_CHANNEL = "com.ondapixel.pixelreader/volume_keys"
        private const val VOLUME_KEYS_EVENTS_CHANNEL = "com.ondapixel.pixelreader/volume_keys_events"
        private const val SAF_CHANNEL = "com.ondapixel.pixelreader/saf"
        private const val OPEN_FILE_CHANNEL = "com.ondapixel.pixelreader/open_file"
        private const val OPEN_FILE_EVENTS_CHANNEL = "com.ondapixel.pixelreader/open_file_events"
        private const val REQ_INSTALL_PERMISSION = 4203
        private const val REQ_PICK_SAF_FOLDER = 4204
    }

    private val executor = Executors.newSingleThreadExecutor()
    private val safExecutor = Executors.newFixedThreadPool(2)
    private val mainHandler = Handler(Looper.getMainLooper())
    private var pendingInstallResult: MethodChannel.Result? = null
    private var pendingInstallApkPath: String? = null
    private var pendingSafPickResult: MethodChannel.Result? = null
    private lateinit var playUpdateHelper: PlayInAppUpdateHelper
    @Volatile
    private var openFileEventSink: EventChannel.EventSink? = null
    @Volatile
    private var pendingOpenFile: Map<String, Any>? = null
    @Volatile
    private var interceptVolumeKeys: Boolean = false
    @Volatile
    private var volumeKeyEventSink: EventChannel.EventSink? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleIncomingViewIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIncomingViewIntent(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        if (!::playUpdateHelper.isInitialized) {
            playUpdateHelper = PlayInAppUpdateHelper(this, mainHandler)
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, UPDATER_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isSelfUpdateEnabled" -> {
                        result.success(BuildConfig.ENABLE_SELF_UPDATE)
                    }
                    "isPlayInAppUpdateEnabled" -> {
                        result.success(BuildConfig.ENABLE_PLAY_IN_APP_UPDATE)
                    }
                    "checkPlayUpdate" -> {
                        playUpdateHelper.checkForUpdate(result)
                    }
                    "startPlayUpdate" -> {
                        val immediate = call.argument<Boolean>("immediate") ?: false
                        playUpdateHelper.startUpdate(immediate, result)
                    }
                    "completePlayUpdate" -> {
                        playUpdateHelper.completeUpdate(result)
                    }
                    "openPlayStore" -> {
                        playUpdateHelper.openPlayStore(result)
                    }
                    "installApk" -> {
                        if (!BuildConfig.ENABLE_SELF_UPDATE) {
                            result.error(
                                "SELF_UPDATE_DISABLED",
                                "Self-update is disabled in this distribution.",
                                null,
                            )
                            return@setMethodCallHandler
                        }
                        val filePath = call.argument<String>("filePath")
                        if (filePath.isNullOrBlank()) {
                            result.error("INVALID_ARGS", "filePath is required.", null)
                        } else {
                            installApk(filePath, result)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, PLAY_UPDATE_EVENTS_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    playUpdateHelper.setEventSink(events)
                }

                override fun onCancel(arguments: Any?) {
                    playUpdateHelper.setEventSink(null)
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, TTS_CHANNEL)
            .setMethodCallHandler { call, result ->
                handleTtsMethodCall(call, result)
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, TTS_EVENTS_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    TtsPlaybackService.eventSink = events
                    events?.success(TtsPlaybackService.currentStateMap())
                }

                override fun onCancel(arguments: Any?) {
                    TtsPlaybackService.eventSink = null
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, VOLUME_KEYS_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setInterceptVolumeKeys" -> {
                        interceptVolumeKeys = call.argument<Boolean>("enabled") ?: false
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, VOLUME_KEYS_EVENTS_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    volumeKeyEventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    volumeKeyEventSink = null
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SAF_CHANNEL)
            .setMethodCallHandler { call, result ->
                handleSafMethodCall(call, result)
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, OPEN_FILE_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "consumePendingFile" -> {
                        val pending = pendingOpenFile
                        pendingOpenFile = null
                        result.success(pending)
                    }
                    else -> result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, OPEN_FILE_EVENTS_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    openFileEventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    openFileEventSink = null
                }
            })
    }

    private fun handleSafMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pickFolder" -> {
                pendingSafPickResult?.success(null)
                pendingSafPickResult = result
                try {
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                        addFlags(
                            Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                                Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                                Intent.FLAG_GRANT_PREFIX_URI_PERMISSION,
                        )
                    }
                    startActivityForResult(intent, REQ_PICK_SAF_FOLDER)
                } catch (t: Throwable) {
                    pendingSafPickResult = null
                    result.error(
                        "SAF_PICK_ERROR",
                        t.message ?: "Não foi possível abrir o seletor de pastas.",
                        null,
                    )
                }
            }
            "releaseFolder" -> {
                val uri = call.argument<String>("uri")
                if (!uri.isNullOrBlank()) {
                    SafStorageHelper.releasePersistablePermission(applicationContext, uri)
                }
                result.success(true)
            }
            "getPersistedFolders" -> {
                result.success(SafStorageHelper.getPersistedFolders(applicationContext))
            }
            "scanTree" -> {
                val treeUri = call.argument<String>("treeUri")
                if (treeUri.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "treeUri is required.", null)
                    return
                }
                safExecutor.execute {
                    try {
                        val scanned = SafStorageHelper.scanTree(applicationContext, treeUri)
                        mainHandler.post { result.success(scanned) }
                    } catch (t: Throwable) {
                        mainHandler.post {
                            result.error(
                                "SAF_SCAN_ERROR",
                                t.message ?: "Falha ao escanear pasta.",
                                null,
                            )
                        }
                    }
                }
            }
            "materializeToCache" -> {
                val uri = call.argument<String>("uri")
                if (uri.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "uri is required.", null)
                    return
                }
                val fileSize = (call.argument<Number>("fileSize")?.toLong()) ?: 0L
                val modifiedAt = (call.argument<Number>("modifiedAt")?.toLong()) ?: 0L
                val extension = call.argument<String>("extension") ?: ".pdf"
                safExecutor.execute {
                    try {
                        val path = SafStorageHelper.materializeToCache(
                            context = applicationContext,
                            docUriString = uri,
                            fileSize = fileSize,
                            modifiedAt = modifiedAt,
                            extension = extension,
                        )
                        mainHandler.post { result.success(path) }
                    } catch (t: Throwable) {
                        mainHandler.post {
                            result.error(
                                "SAF_MATERIALIZE_ERROR",
                                t.message ?: "Falha ao preparar arquivo para leitura.",
                                null,
                            )
                        }
                    }
                }
            }
            "copyToTempFile" -> {
                val uri = call.argument<String>("uri")
                if (uri.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "uri is required.", null)
                    return
                }
                val extension = call.argument<String>("extension") ?: ".epub"
                safExecutor.execute {
                    try {
                        val path = SafStorageHelper.copyToTempFile(
                            context = applicationContext,
                            docUriString = uri,
                            extension = extension,
                        )
                        mainHandler.post { result.success(path) }
                    } catch (t: Throwable) {
                        mainHandler.post {
                            result.error(
                                "SAF_COPY_TEMP_ERROR",
                                t.message ?: "Falha ao copiar arquivo temporário.",
                                null,
                            )
                        }
                    }
                }
            }
            "renderPdfCover" -> {
                val uri = call.argument<String>("uri")
                val targetPath = call.argument<String>("targetPath")
                if (uri.isNullOrBlank() || targetPath.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "uri and targetPath are required.", null)
                    return
                }
                val targetWidth = (call.argument<Number>("targetWidth")?.toInt()) ?: 240
                safExecutor.execute {
                    val ok = SafStorageHelper.renderPdfCover(
                        context = applicationContext,
                        docUriString = uri,
                        targetPath = targetPath,
                        targetWidth = targetWidth,
                    )
                    mainHandler.post { result.success(ok) }
                }
            }
            "deleteDocument" -> {
                val uri = call.argument<String>("uri")
                if (uri.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "uri is required.", null)
                    return
                }
                val fileSize = (call.argument<Number>("fileSize")?.toLong()) ?: 0L
                val modifiedAt = (call.argument<Number>("modifiedAt")?.toLong()) ?: 0L
                val extension = call.argument<String>("extension") ?: ".pdf"
                safExecutor.execute {
                    val ok = SafStorageHelper.deleteDocument(
                        context = applicationContext,
                        docUriString = uri,
                        fileSize = fileSize,
                        modifiedAt = modifiedAt,
                        extension = extension,
                    )
                    mainHandler.post { result.success(ok) }
                }
            }
            else -> result.notImplemented()
        }
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (interceptVolumeKeys &&
            (event.keyCode == KeyEvent.KEYCODE_VOLUME_DOWN ||
                event.keyCode == KeyEvent.KEYCODE_VOLUME_UP)
        ) {
            if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) {
                val payload = if (event.keyCode == KeyEvent.KEYCODE_VOLUME_DOWN) {
                    "volume_down"
                } else {
                    "volume_up"
                }
                mainHandler.post {
                    volumeKeyEventSink?.success(payload)
                }
            }
            return true
        }
        return super.dispatchKeyEvent(event)
    }

    private fun handleTtsMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "startQueue" -> {
                val bookPath = call.argument<String>("bookPath")
                val bookTitle = call.argument<String>("bookTitle") ?: "PixelReader"
                val bookAuthor = call.argument<String>("bookAuthor") ?: ""
                val unitLabel = call.argument<String>("unitLabel") ?: "Página"
                val rawChunks = call.argument<List<Map<String, Any?>>>("chunks").orEmpty()
                val chunks = parseTtsChunks(rawChunks)
                if (bookPath.isNullOrBlank() || chunks.isEmpty()) {
                    result.error("INVALID_ARGS", "bookPath and non-empty chunks are required.", null)
                    return
                }
                val rate = (call.argument<Number>("rate")?.toFloat()) ?: 1.0f
                val pitch = (call.argument<Number>("pitch")?.toFloat()) ?: 1.0f
                val voiceName = call.argument<String>("voiceName")
                val engine = call.argument<String>("engine") ?: "system"
                TtsPlaybackService.startQueue(
                    context = applicationContext,
                    bookPath = bookPath,
                    bookTitle = bookTitle,
                    bookAuthor = bookAuthor,
                    unitLabel = unitLabel,
                    chunks = chunks,
                    rate = rate,
                    pitch = pitch,
                    voiceName = voiceName,
                    engine = engine,
                )
                result.success(true)
            }
            "appendChunks" -> {
                val bookPath = call.argument<String>("bookPath")
                val rawChunks = call.argument<List<Map<String, Any?>>>("chunks").orEmpty()
                val chunks = parseTtsChunks(rawChunks)
                TtsPlaybackService.appendChunks(bookPath, chunks)
                result.success(true)
            }
            "pause" -> {
                TtsPlaybackService.pause()
                result.success(true)
            }
            "resume" -> {
                TtsPlaybackService.resume()
                result.success(true)
            }
            "stop" -> {
                TtsPlaybackService.stopPlayback()
                result.success(true)
            }
            "next" -> {
                TtsPlaybackService.next()
                result.success(true)
            }
            "previous" -> {
                TtsPlaybackService.previous()
                result.success(true)
            }
            "setRate" -> {
                val rate = (call.argument<Number>("rate")?.toFloat()) ?: 1.0f
                TtsPlaybackService.updateRate(rate)
                result.success(true)
            }
            "setPitch" -> {
                val pitch = (call.argument<Number>("pitch")?.toFloat()) ?: 1.0f
                TtsPlaybackService.updatePitch(pitch)
                result.success(true)
            }
            "setVoice" -> {
                val voiceName = call.argument<String>("voiceName")
                TtsPlaybackService.updateVoice(voiceName)
                result.success(true)
            }
            "setEngineAndVoice" -> {
                val engine = call.argument<String>("engine") ?: "system"
                val voiceName = call.argument<String>("voiceName")
                TtsPlaybackService.updateEngineAndVoice(engine, voiceName)
                result.success(true)
            }
            "deliverPreparedAudio" -> {
                val requestId = (call.argument<Number>("requestId")?.toLong()) ?: 0L
                val generation = (call.argument<Number>("generation")?.toLong()) ?: 0L
                val chunkIndex = (call.argument<Number>("chunkIndex")?.toInt()) ?: -1
                val filePath = call.argument<String>("filePath")
                val errorMessage = call.argument<String>("errorMessage")
                TtsPlaybackService.deliverPreparedAudio(
                    requestId = requestId,
                    generation = generation,
                    chunkIndex = chunkIndex,
                    filePath = filePath,
                    errorMessage = errorMessage,
                )
                result.success(true)
            }
            "getVoices" -> {
                TtsPlaybackService.listInstalledVoices(applicationContext) { voices ->
                    result.success(voices)
                }
            }
            "getState" -> {
                result.success(TtsPlaybackService.currentStateMap())
            }
            else -> result.notImplemented()
        }
    }

    private fun parseTtsChunks(rawChunks: List<Map<String, Any?>>): List<TtsPlaybackService.TtsChunk> {
        return rawChunks.mapNotNull { item ->
            val text = (item["text"] as? String)?.trim().orEmpty()
            val pageNumber = (item["pageNumber"] as? Number)?.toInt() ?: 1
            if (text.isEmpty()) {
                null
            } else {
                TtsPlaybackService.TtsChunk(text = text, pageNumber = pageNumber)
            }
        }
    }

    private fun installApk(filePath: String, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !packageManager.canRequestPackageInstalls()
        ) {
            pendingInstallResult?.success(false)
            pendingInstallResult = result
            pendingInstallApkPath = filePath
            try {
                val settingsIntent = Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:$packageName"),
                )
                startActivityForResult(settingsIntent, REQ_INSTALL_PERMISSION)
            } catch (t: Throwable) {
                pendingInstallResult = null
                pendingInstallApkPath = null
                result.error(
                    "INSTALL_PERMISSION_ERROR",
                    t.message ?: "Unable to open unknown app sources settings.",
                    null,
                )
            }
            return
        }
        launchApkAsync(filePath, result)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_PICK_SAF_FOLDER) {
            val pendingResult = pendingSafPickResult ?: return
            pendingSafPickResult = null
            val treeUri = if (resultCode == Activity.RESULT_OK) data?.data else null
            if (treeUri != null) {
                SafStorageHelper.takePersistablePermission(
                    context = applicationContext,
                    treeUri = treeUri,
                    intentFlags = data?.flags ?: 0,
                )
                pendingResult.success(treeUri.toString())
            } else {
                pendingResult.success(null)
            }
            return
        }

        if (requestCode == PlayInAppUpdateHelper.REQ_PLAY_IN_APP_UPDATE) {
            if (::playUpdateHelper.isInitialized) {
                playUpdateHelper.handleActivityResult(resultCode)
            }
            return
        }

        if (requestCode != REQ_INSTALL_PERMISSION) return

        val pendingResult = pendingInstallResult ?: return
        val apkPath = pendingInstallApkPath
        pendingInstallResult = null
        pendingInstallApkPath = null

        val allowed = Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
            packageManager.canRequestPackageInstalls()
        if (allowed && !apkPath.isNullOrBlank()) {
            launchApkAsync(apkPath, pendingResult)
        } else {
            pendingResult.success(false)
        }
    }

    private fun launchApkAsync(filePath: String, result: MethodChannel.Result) {
        executor.execute {
            try {
                val launched = launchApkInstallerIntent(filePath)
                mainHandler.post { result.success(launched) }
            } catch (t: Throwable) {
                mainHandler.post {
                    result.error(
                        "INSTALL_APK_ERROR",
                        t.message ?: "Failed to launch APK installer.",
                        null,
                    )
                }
            }
        }
    }

    private fun launchApkInstallerIntent(filePath: String): Boolean {
        val source = File(filePath)
        if (!source.exists() || !source.isFile) {
            throw IllegalArgumentException("APK file not found: $filePath")
        }

        val canonicalCache = cacheDir.canonicalFile
        val canonicalFiles = filesDir.canonicalFile
        val canonicalSource = source.canonicalFile
        val shareableFile = if (
            canonicalSource.path.startsWith(canonicalCache.path + File.separator) ||
            canonicalSource.path.startsWith(canonicalFiles.path + File.separator)
        ) {
            canonicalSource
        } else {
            val updatesDir = File(canonicalCache, "updates").apply { mkdirs() }
            val staged = File(updatesDir, canonicalSource.name.ifBlank { "pixelreader_update.apk" })
            canonicalSource.copyTo(staged, overwrite = true)
            staged
        }

        val authority = "$packageName.fileprovider"
        val contentUri = FileProvider.getUriForFile(this, authority, shareableFile)
        val installIntent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(contentUri, "application/vnd.android.package-archive")
            clipData = ClipData.newRawUri("APK Update", contentUri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
            putExtra(Intent.EXTRA_NOT_UNKNOWN_SOURCE, true)
        }
        mainHandler.post {
            startActivity(installIntent)
        }
        return true
    }

    private fun handleIncomingViewIntent(intent: Intent?) {
        if (intent?.action != Intent.ACTION_VIEW) return
        val uri = intent.data ?: return
        executor.execute {
            try {
                val payload = stageExternalUriToCache(uri) ?: return@execute
                mainHandler.post {
                    val sink = openFileEventSink
                    if (sink != null) {
                        sink.success(payload)
                    } else {
                        pendingOpenFile = payload
                    }
                }
            } catch (_: Throwable) {
            }
        }
    }

    private fun stageExternalUriToCache(uri: Uri): Map<String, Any>? {
        val rawName = resolveDisplayName(uri)
        val mime = contentResolver.getType(uri)?.lowercase()
        val ext = when {
            rawName.lowercase().endsWith(".epub") || mime == "application/epub+zip" -> ".epub"
            rawName.lowercase().endsWith(".pdf") || mime == "application/pdf" -> ".pdf"
            else -> return null
        }

        val cleanBase = rawName
            .replace(Regex("""\.(pdf|epub)$""", RegexOption.IGNORE_CASE), "")
            .replace(Regex("""[^\w\s.\-()]"""), "_")
            .trim()
            .ifEmpty { "documento" }
        val safeFileName = "$cleanBase$ext"
        val dir = File(cacheDir, "external_books").apply { mkdirs() }
        val targetFile = File(dir, "${System.currentTimeMillis()}_$safeFileName")

        contentResolver.openInputStream(uri)?.use { input ->
            targetFile.outputStream().use { output ->
                input.copyTo(output)
            }
        } ?: return null

        if (!targetFile.exists() || targetFile.length() <= 0L) {
            return null
        }

        return mapOf(
            "path" to targetFile.absolutePath,
            "title" to cleanBase,
            "fileSize" to targetFile.length(),
            "modifiedAt" to System.currentTimeMillis(),
        )
    }

    private fun resolveDisplayName(uri: Uri): String {
        if (uri.scheme == "content") {
            contentResolver.query(
                uri,
                arrayOf(OpenableColumns.DISPLAY_NAME),
                null,
                null,
                null,
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (index >= 0) {
                        val name = cursor.getString(index)?.trim()
                        if (!name.isNullOrEmpty()) return name
                    }
                }
            }
        }
        return uri.lastPathSegment?.substringAfterLast('/')?.trim()
            ?.takeIf { it.isNotEmpty() }
            ?: "documento"
    }

    override fun onDestroy() {
        interceptVolumeKeys = false
        volumeKeyEventSink = null
        openFileEventSink = null
        TtsPlaybackService.eventSink = null
        pendingSafPickResult = null
        if (::playUpdateHelper.isInitialized) {
            playUpdateHelper.dispose()
        }
        executor.shutdown()
        safExecutor.shutdown()
        super.onDestroy()
    }
}

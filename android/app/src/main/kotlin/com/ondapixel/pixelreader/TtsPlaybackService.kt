package com.ondapixel.pixelreader

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.speech.tts.Voice
import android.support.v4.media.MediaMetadataCompat
import android.support.v4.media.session.MediaSessionCompat
import android.support.v4.media.session.PlaybackStateCompat
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import androidx.media.app.NotificationCompat.MediaStyle
import io.flutter.plugin.common.EventChannel
import java.io.File
import java.util.Locale
import java.util.concurrent.atomic.AtomicLong

class TtsPlaybackService : Service(), TextToSpeech.OnInitListener {

    data class TtsChunk(
        val text: String,
        val pageNumber: Int,
    )

    companion object {
        private const val CHANNEL_ID = "pixelreader_tts_playback"
        private const val NOTIFICATION_ID = 4401
        private const val WAKE_LOCK_TAG = "PixelReader:TtsWakeLock"
        private const val WAKE_LOCK_TIMEOUT_MS = 30L * 60L * 1000L

        private const val ACTION_START = "com.ondapixel.pixelreader.tts.ACTION_START"
        private const val ACTION_TOGGLE = "com.ondapixel.pixelreader.tts.ACTION_TOGGLE"
        private const val ACTION_NEXT = "com.ondapixel.pixelreader.tts.ACTION_NEXT"
        private const val ACTION_PREV = "com.ondapixel.pixelreader.tts.ACTION_PREV"
        private const val ACTION_STOP = "com.ondapixel.pixelreader.tts.ACTION_STOP"

        private val mainHandler = Handler(Looper.getMainLooper())
        private val stateLock = Any()

        @Volatile
        var eventSink: EventChannel.EventSink? = null

        @Volatile
        private var activeInstance: TtsPlaybackService? = null

        private val queue = mutableListOf<TtsChunk>()
        private var bookPath: String? = null
        private var bookTitle: String = "PixelReader"
        private var bookAuthor: String = ""
        private var unitLabel: String = "Página"
        private var currentIndex: Int = 0
        private var status: String = "idle"
        private var errorMessage: String? = null
        private var rate: Float = 1.0f
        private var pitch: Float = 1.0f
        private var voiceName: String? = null
        private var ttsEngine: String = "system"
        private var queueGeneration: Long = 0L
        private val preparedAudioFiles = mutableMapOf<Int, String>()
        private val audioRequestCounter = AtomicLong(0L)

        fun currentStateMap(): Map<String, Any?> = synchronized(stateLock) {
            val chunk = queue.getOrNull(currentIndex)
            mapOf(
                "status" to status,
                "bookPath" to bookPath,
                "bookTitle" to bookTitle,
                "bookAuthor" to bookAuthor,
                "unitLabel" to unitLabel,
                "pageNumber" to (chunk?.pageNumber ?: 0),
                "chunkIndex" to currentIndex,
                "totalChunks" to queue.size,
                "currentText" to (chunk?.text ?: ""),
                "rate" to rate.toDouble(),
                "pitch" to pitch.toDouble(),
                "voiceName" to voiceName,
                "engine" to ttsEngine,
                "errorMessage" to errorMessage,
            )
        }

        fun emitCurrentState(extras: Map<String, Any?>? = null) {
            val base = currentStateMap()
            val snapshot = if (extras == null || extras.isEmpty()) {
                base
            } else {
                base + extras
            }
            mainHandler.post {
                eventSink?.success(snapshot)
            }
        }

        fun startQueue(
            context: Context,
            bookPath: String,
            bookTitle: String,
            bookAuthor: String,
            unitLabel: String,
            chunks: List<TtsChunk>,
            rate: Float,
            pitch: Float,
            voiceName: String?,
            engine: String = "system",
        ) {
            if (chunks.isEmpty()) return
            activeInstance?.stopActiveEnginesOnly()
            synchronized(stateLock) {
                this.bookPath = bookPath
                this.bookTitle = bookTitle.ifBlank { "PixelReader" }
                this.bookAuthor = bookAuthor
                this.unitLabel = unitLabel.ifBlank { "Página" }
                queue.clear()
                queue.addAll(chunks)
                currentIndex = 0
                status = "loading"
                errorMessage = null
                this.rate = rate.coerceIn(0.5f, 2.0f)
                this.pitch = pitch.coerceIn(0.7f, 1.4f)
                this.voiceName = voiceName?.takeIf { it.isNotBlank() }
                this.ttsEngine = normalizeEngine(engine)
                queueGeneration += 1L
                clearPreparedFilesLocked()
            }
            emitCurrentState()

            val intent = Intent(context.applicationContext, TtsPlaybackService::class.java).apply {
                action = ACTION_START
            }
            ContextCompat.startForegroundService(context.applicationContext, intent)
        }

        private fun normalizeEngine(raw: String?): String {
            return when (raw?.trim()) {
                "edge" -> "edge"
                "piper" -> "piper"
                else -> "system"
            }
        }

        private fun clearPreparedFilesLocked() {
            for (path in preparedAudioFiles.values) {
                try {
                    File(path).delete()
                } catch (_: Throwable) {
                }
            }
            preparedAudioFiles.clear()
        }

        fun appendChunks(bookPath: String?, chunks: List<TtsChunk>) {
            if (chunks.isEmpty()) return
            val appended = synchronized(stateLock) {
                if (bookPath != null && this.bookPath != null && bookPath != this.bookPath) {
                    false
                } else {
                    queue.addAll(chunks)
                    true
                }
            }
            if (appended) {
                emitCurrentState()
                activeInstance?.refreshNotificationOnly()
            }
        }

        fun pause() {
            activeInstance?.pauseInternal()
        }

        fun resume() {
            activeInstance?.resumeInternal()
        }

        fun stopPlayback() {
            val instance = activeInstance
            if (instance != null) {
                instance.stopPlaybackInternal()
            } else {
                synchronized(stateLock) {
                    queue.clear()
                    currentIndex = 0
                    status = "idle"
                    errorMessage = null
                    bookPath = null
                }
                emitCurrentState()
            }
        }

        fun next() {
            activeInstance?.nextInternal()
        }

        fun previous() {
            activeInstance?.previousInternal()
        }

        fun updateRate(newRate: Float) {
            val clamped = newRate.coerceIn(0.5f, 2.0f)
            synchronized(stateLock) {
                rate = clamped
                if (ttsEngine != "system") {
                    queueGeneration += 1L
                    clearPreparedFilesLocked()
                }
            }
            activeInstance?.applyTtsParametersAndRespeakIfPlaying()
            emitCurrentState()
        }

        fun updatePitch(newPitch: Float) {
            val clamped = newPitch.coerceIn(0.7f, 1.4f)
            synchronized(stateLock) {
                pitch = clamped
                if (ttsEngine != "system") {
                    queueGeneration += 1L
                    clearPreparedFilesLocked()
                }
            }
            activeInstance?.applyTtsParametersAndRespeakIfPlaying()
            emitCurrentState()
        }

        fun updateVoice(newVoiceName: String?) {
            val normalized = newVoiceName?.takeIf { it.isNotBlank() }
            synchronized(stateLock) {
                voiceName = normalized
                if (ttsEngine != "system") {
                    queueGeneration += 1L
                    clearPreparedFilesLocked()
                }
            }
            activeInstance?.applyTtsParametersAndRespeakIfPlaying()
            emitCurrentState()
        }

        fun updateEngineAndVoice(newEngine: String, newVoiceName: String?) {
            val normalizedEngine = normalizeEngine(newEngine)
            val normalizedVoice = newVoiceName?.takeIf { it.isNotBlank() }
            activeInstance?.stopActiveEnginesOnly()
            synchronized(stateLock) {
                ttsEngine = normalizedEngine
                voiceName = normalizedVoice
                queueGeneration += 1L
                clearPreparedFilesLocked()
            }
            val instance = activeInstance
            if (instance != null) {
                instance.restartIfActive()
            } else {
                emitCurrentState()
            }
        }

        fun deliverPreparedAudio(
            requestId: Long,
            generation: Long,
            chunkIndex: Int,
            filePath: String?,
            errorMessage: String?,
        ) {
            mainHandler.post {
                activeInstance?.handlePreparedAudioInternal(
                    requestId = requestId,
                    generation = generation,
                    chunkIndex = chunkIndex,
                    filePath = filePath,
                    errorMessage = errorMessage,
                )
            }
        }

        fun listInstalledVoices(
            context: Context,
            callback: (List<Map<String, Any>>) -> Unit,
        ) {
            val instance = activeInstance
            if (instance != null && instance.ttsReady && instance.tts != null) {
                val mapped = buildVoiceList(instance.tts)
                mainHandler.post { callback(mapped) }
                return
            }

            var probeTts: TextToSpeech? = null
            probeTts = TextToSpeech(context.applicationContext) { initStatus ->
                val result = if (initStatus == TextToSpeech.SUCCESS) {
                    buildVoiceList(probeTts)
                } else {
                    emptyList()
                }
                try {
                    probeTts?.shutdown()
                } catch (_: Throwable) {
                }
                mainHandler.post { callback(result) }
            }
        }

        private fun buildVoiceList(engine: TextToSpeech?): List<Map<String, Any>> {
            val voices = try {
                engine?.voices
            } catch (_: Throwable) {
                null
            } ?: return emptyList()

            val filtered = voices
                .filter { voice ->
                    !voice.isNetworkConnectionRequired ||
                        voice.locale.language.equals("pt", ignoreCase = true)
                }

            val localesWithConcreteVoice = filtered
                .filter { !it.name.endsWith("-language", ignoreCase = true) }
                .map { it.locale.toLanguageTag().lowercase(Locale.ROOT) }
                .toSet()

            return filtered
                .asSequence()
                .filter { voice ->
                    val tag = voice.locale.toLanguageTag().lowercase(Locale.ROOT)
                    !(voice.name.endsWith("-language", ignoreCase = true) &&
                        localesWithConcreteVoice.contains(tag))
                }
                .map { voice ->
                    val localeTag = voice.locale.toLanguageTag()
                    val localeDisplay = voice.locale.getDisplayName(Locale("pt", "BR"))
                    val suffix = if (voice.isNetworkConnectionRequired) " (online)" else ""
                    val label = "$localeDisplay • ${voice.name}$suffix"
                    Triple(voicePriority(voice), localeTag, mapOf(
                        "name" to voice.name,
                        "locale" to localeTag,
                        "displayLabel" to label,
                        "isNetwork" to voice.isNetworkConnectionRequired,
                    ))
                }
                .sortedWith(
                    compareBy<Triple<Int, String, Map<String, Any>>>(
                        { it.first },
                        { it.second },
                        { it.third["name"] as String },
                    ),
                )
                .map { it.third }
                .toList()
        }

        private fun voicePriority(voice: Voice): Int {
            val lang = voice.locale.language.lowercase(Locale.ROOT)
            val country = voice.locale.country.uppercase(Locale.ROOT)
            val offlineBonus = if (voice.isNetworkConnectionRequired) 10 else 0
            val langScore = when {
                lang == "pt" && country == "BR" -> 0
                lang == "pt" -> 1
                lang == "en" -> 2
                else -> 3
            }
            return offlineBonus + langScore
        }
    }

    private var tts: TextToSpeech? = null
    private var mediaPlayer: MediaPlayer? = null
    private var pausedMediaPlayerChunk: Int? = null
    private var ttsReady: Boolean = false
    private var pendingSpeakOnInit: Boolean = false
    private var isForegroundActive: Boolean = false
    private var noisyReceiverRegistered: Boolean = false

    private val utteranceCounter = AtomicLong(0L)
    @Volatile
    private var activeUtteranceId: String? = null

    private lateinit var audioManager: AudioManager
    private lateinit var notificationManager: NotificationManager
    private lateinit var mediaSession: MediaSessionCompat
    private var audioFocusRequest: AudioFocusRequest? = null
    private var hasAudioFocus: Boolean = false
    private var wakeLock: PowerManager.WakeLock? = null

    private val audioFocusListener = AudioManager.OnAudioFocusChangeListener { focusChange ->
        when (focusChange) {
            AudioManager.AUDIOFOCUS_LOSS,
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT,
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> {
                pauseInternal()
            }
        }
    }

    private val becomingNoisyReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == AudioManager.ACTION_AUDIO_BECOMING_NOISY) {
                pauseInternal()
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        activeInstance = this
        audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        notificationManager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        ensureNotificationChannel()

        val powerManager = getSystemService(Context.POWER_SERVICE) as PowerManager
        wakeLock = powerManager.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, WAKE_LOCK_TAG).apply {
            setReferenceCounted(false)
        }

        mediaSession = MediaSessionCompat(this, "PixelReaderTtsSession").apply {
            setCallback(object : MediaSessionCompat.Callback() {
                override fun onPlay() {
                    resumeInternal()
                }

                override fun onPause() {
                    pauseInternal()
                }

                override fun onSkipToNext() {
                    nextInternal()
                }

                override fun onSkipToPrevious() {
                    previousInternal()
                }

                override fun onStop() {
                    stopPlaybackInternal()
                }
            })
            isActive = true
        }

        val filter = IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY)
        ContextCompat.registerReceiver(
            this,
            becomingNoisyReceiver,
            filter,
            ContextCompat.RECEIVER_NOT_EXPORTED,
        )
        noisyReceiverRegistered = true

        tts = TextToSpeech(applicationContext, this)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        ensureForegroundStarted()

        when (intent?.action) {
            ACTION_START -> {
                beginPlaybackFromCurrentState()
            }
            ACTION_TOGGLE -> {
                val isCurrentlyPlaying = synchronized(stateLock) {
                    status == "playing" || status == "loading"
                }
                if (isCurrentlyPlaying) {
                    pauseInternal()
                } else {
                    resumeInternal()
                }
            }
            ACTION_NEXT -> nextInternal()
            ACTION_PREV -> previousInternal()
            ACTION_STOP -> stopPlaybackInternal()
            else -> {
                val hasQueue = synchronized(stateLock) { queue.isNotEmpty() }
                if (!hasQueue) {
                    stopPlaybackInternal()
                }
            }
        }
        return START_NOT_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        activeInstance = null
        activeUtteranceId = null
        releaseWakeLock()
        abandonAudioFocus()

        if (noisyReceiverRegistered) {
            try {
                unregisterReceiver(becomingNoisyReceiver)
            } catch (_: Throwable) {
            }
            noisyReceiverRegistered = false
        }

        try {
            releaseMediaPlayer()
            tts?.stop()
            tts?.shutdown()
        } catch (_: Throwable) {
        }
        tts = null
        ttsReady = false

        try {
            mediaSession.isActive = false
            mediaSession.release()
        } catch (_: Throwable) {
        }

        super.onDestroy()
    }

    override fun onInit(initStatus: Int) {
        val engine = tts ?: return
        if (initStatus != TextToSpeech.SUCCESS) {
            ttsReady = false
            synchronized(stateLock) {
                status = "error"
                errorMessage = "Motor de voz do dispositivo indisponível."
            }
            emitCurrentState()
            stopPlaybackInternal(preserveError = true)
            return
        }

        val ptBr = Locale("pt", "BR")
        val langResult = engine.setLanguage(ptBr)
        if (langResult == TextToSpeech.LANG_MISSING_DATA ||
            langResult == TextToSpeech.LANG_NOT_SUPPORTED
        ) {
            engine.setLanguage(Locale.getDefault())
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
            engine.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                    .build(),
            )
        }

        engine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
            override fun onStart(utteranceId: String?) {
                if (utteranceId == null || utteranceId != activeUtteranceId) return
                synchronized(stateLock) {
                    if (status == "loading") {
                        status = "playing"
                    }
                }
                emitCurrentState()
            }

            override fun onDone(utteranceId: String?) {
                if (utteranceId == null || utteranceId != activeUtteranceId) return
                mainHandler.post {
                    if (utteranceId != activeUtteranceId) return@post
                    advanceAfterUtteranceDone()
                }
            }

            @Deprecated("Deprecated in Java")
            override fun onError(utteranceId: String?) {
                handleUtteranceError(utteranceId)
            }

            override fun onError(utteranceId: String?, errorCode: Int) {
                handleUtteranceError(utteranceId)
            }
        })

        ttsReady = true
        applyTtsSettings(engine)

        if (pendingSpeakOnInit) {
            pendingSpeakOnInit = false
            val isSystemEngine = synchronized(stateLock) { ttsEngine == "system" }
            if (isSystemEngine) {
                speakCurrentChunk()
            }
        }
    }

    private fun handleUtteranceError(utteranceId: String?) {
        if (utteranceId == null || utteranceId != activeUtteranceId) return
        mainHandler.post {
            if (utteranceId != activeUtteranceId) return@post
            synchronized(stateLock) {
                status = "error"
                errorMessage = "Falha ao reproduzir áudio da voz neste aparelho."
            }
            activeUtteranceId = null
            releaseWakeLock()
            abandonAudioFocus()
            updateMediaSessionAndNotification()
            emitCurrentState()
        }
    }

    private fun beginPlaybackFromCurrentState() {
        val (hasQueue, isSystem) = synchronized(stateLock) {
            queue.isNotEmpty() to (ttsEngine == "system")
        }
        if (!hasQueue) {
            stopPlaybackInternal()
            return
        }
        if (isSystem && !ttsReady) {
            pendingSpeakOnInit = true
            synchronized(stateLock) {
                status = "loading"
                errorMessage = null
            }
            updateMediaSessionAndNotification()
            emitCurrentState()
            return
        }
        speakCurrentChunk()
    }

    private fun speakCurrentChunk() {
        val (chunk, currentEngine, idx) = synchronized(stateLock) {
            Triple(queue.getOrNull(currentIndex), ttsEngine, currentIndex)
        }
        if (chunk == null) {
            stopPlaybackInternal()
            return
        }

        if (currentEngine != "system") {
            speakAudioEngineChunk(idx)
            return
        }

        releaseMediaPlayer()
        val engine = tts
        if (engine == null || !ttsReady) {
            pendingSpeakOnInit = true
            return
        }

        if (!requestAudioFocus()) {
            pauseInternal()
            return
        }

        applyTtsSettings(engine)
        acquireWakeLock()

        val token = utteranceCounter.incrementAndGet()
        val utteranceId = "chunk_${idx}_$token"
        activeUtteranceId = utteranceId

        synchronized(stateLock) {
            status = "playing"
            errorMessage = null
        }

        updateMediaSessionAndNotification()
        emitCurrentState()

        val params = Bundle().apply {
            putInt(TextToSpeech.Engine.KEY_PARAM_STREAM, AudioManager.STREAM_MUSIC)
        }
        val speakResult = engine.speak(
            chunk.text,
            TextToSpeech.QUEUE_FLUSH,
            params,
            utteranceId,
        )
        if (speakResult == TextToSpeech.ERROR) {
            handleUtteranceError(utteranceId)
        }
    }

    private fun speakAudioEngineChunk(chunkIndex: Int) {
        if (!requestAudioFocus()) {
            pauseInternal()
            return
        }
        acquireWakeLock()

        val cachedPath = synchronized(stateLock) {
            preparedAudioFiles[chunkIndex]
        }
        if (cachedPath != null && File(cachedPath).exists()) {
            playPreparedFile(chunkIndex, cachedPath)
            maybeEmitPrefetchRequest(chunkIndex + 1)
            return
        }

        releaseMediaPlayer()
        val synthReq = synchronized(stateLock) {
            status = "loading"
            errorMessage = null
            buildSynthRequestLocked(chunkIndex)
        }
        updateMediaSessionAndNotification()
        if (synthReq != null) {
            emitCurrentState(mapOf("synthesizeRequest" to synthReq))
        } else {
            emitCurrentState()
        }
    }

    private fun maybeEmitPrefetchRequest(nextIndex: Int) {
        val req = synchronized(stateLock) {
            if (ttsEngine == "system") return
            if (nextIndex < 0 || nextIndex >= queue.size) return
            if (preparedAudioFiles.containsKey(nextIndex)) return
            buildSynthRequestLocked(nextIndex)
        }
        if (req != null) {
            emitCurrentState(mapOf("prefetchRequest" to req))
        }
    }

    private fun buildSynthRequestLocked(targetIndex: Int): Map<String, Any?>? {
        val chunk = queue.getOrNull(targetIndex) ?: return null
        val reqId = audioRequestCounter.incrementAndGet()
        return mapOf(
            "requestId" to reqId,
            "generation" to queueGeneration,
            "chunkIndex" to targetIndex,
            "text" to chunk.text,
            "engine" to ttsEngine,
            "voiceName" to voiceName,
            "rate" to rate.toDouble(),
            "pitch" to pitch.toDouble(),
        )
    }

    private fun handlePreparedAudioInternal(
        requestId: Long,
        generation: Long,
        chunkIndex: Int,
        filePath: String?,
        errorMessage: String?,
    ) {
        val (matchesGen, activeEngine, idx, currentStatus) = synchronized(stateLock) {
            listOf(
                generation == queueGeneration,
                ttsEngine,
                currentIndex,
                status,
            )
        }
        if (matchesGen != true || activeEngine == "system") return

        if (!errorMessage.isNullOrBlank()) {
            if (chunkIndex == idx) {
                releaseMediaPlayer()
                releaseWakeLock()
                abandonAudioFocus()
                synchronized(stateLock) {
                    status = "error"
                    TtsPlaybackService.errorMessage = errorMessage
                }
                updateMediaSessionAndNotification()
                emitCurrentState()
            }
            return
        }

        if (filePath.isNullOrBlank() || !File(filePath).exists()) {
            if (chunkIndex == idx) {
                releaseMediaPlayer()
                releaseWakeLock()
                abandonAudioFocus()
                synchronized(stateLock) {
                    status = "error"
                    TtsPlaybackService.errorMessage =
                        "Arquivo de áudio gerado não encontrado."
                }
                updateMediaSessionAndNotification()
                emitCurrentState()
            }
            return
        }

        synchronized(stateLock) {
            preparedAudioFiles[chunkIndex] = filePath
        }

        if (chunkIndex == idx && (currentStatus == "loading" || currentStatus == "playing")) {
            playPreparedFile(chunkIndex, filePath)
            maybeEmitPrefetchRequest(chunkIndex + 1)
        }
    }

    private fun playPreparedFile(chunkIndex: Int, filePath: String) {
        releaseMediaPlayer()
        try {
            val player = MediaPlayer().apply {
                setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                        .build(),
                )
                setDataSource(filePath)
                setOnCompletionListener {
                    mainHandler.post {
                        val isStillThisChunk = synchronized(stateLock) {
                            status == "playing" && currentIndex == chunkIndex && ttsEngine != "system"
                        }
                        if (isStillThisChunk) {
                            advanceAfterUtteranceDone()
                        }
                    }
                }
                setOnErrorListener { _, _, _ ->
                    mainHandler.post {
                        val isStillThisChunk = synchronized(stateLock) {
                            currentIndex == chunkIndex && ttsEngine != "system"
                        }
                        if (isStillThisChunk) {
                            releaseMediaPlayer()
                            releaseWakeLock()
                            abandonAudioFocus()
                            synchronized(stateLock) {
                                status = "error"
                                errorMessage = "Falha ao reproduzir áudio sintetizado."
                            }
                            updateMediaSessionAndNotification()
                            emitCurrentState()
                        }
                    }
                    true
                }
                prepare()
                start()
            }
            mediaPlayer = player
            pausedMediaPlayerChunk = null
            synchronized(stateLock) {
                status = "playing"
                errorMessage = null
            }
            updateMediaSessionAndNotification()
            emitCurrentState()
        } catch (t: Throwable) {
            releaseMediaPlayer()
            releaseWakeLock()
            abandonAudioFocus()
            synchronized(stateLock) {
                status = "error"
                errorMessage = t.message ?: "Erro ao iniciar reprodução de áudio."
            }
            updateMediaSessionAndNotification()
            emitCurrentState()
        }
    }

    private fun releaseMediaPlayer() {
        pausedMediaPlayerChunk = null
        val player = mediaPlayer ?: return
        mediaPlayer = null
        try {
            if (player.isPlaying) {
                player.stop()
            }
        } catch (_: Throwable) {
        }
        try {
            player.reset()
        } catch (_: Throwable) {
        }
        try {
            player.release()
        } catch (_: Throwable) {
        }
    }

    private fun stopActiveEnginesOnly() {
        activeUtteranceId = null
        pendingSpeakOnInit = false
        try {
            tts?.stop()
        } catch (_: Throwable) {
        }
        releaseMediaPlayer()
    }

    private fun restartIfActive() {
        val shouldRestart = synchronized(stateLock) {
            queue.isNotEmpty() &&
                (status == "playing" || status == "loading" || status == "error")
        }
        if (shouldRestart) {
            speakCurrentChunk()
        } else {
            updateMediaSessionAndNotification()
            emitCurrentState()
        }
    }

    private fun advanceAfterUtteranceDone() {
        val hasNext = synchronized(stateLock) {
            if (status != "playing") {
                false
            } else if (currentIndex + 1 < queue.size) {
                currentIndex += 1
                true
            } else {
                false
            }
        }
        if (hasNext) {
            speakCurrentChunk()
        } else {
            val stillPlaying = synchronized(stateLock) { status == "playing" }
            if (stillPlaying) {
                stopPlaybackInternal()
            }
        }
    }

    private fun pauseInternal() {
        activeUtteranceId = null
        pendingSpeakOnInit = false
        try {
            tts?.stop()
        } catch (_: Throwable) {
        }
        val currentIdx = synchronized(stateLock) { currentIndex }
        val player = mediaPlayer
        if (player != null) {
            try {
                if (player.isPlaying) {
                    player.pause()
                    pausedMediaPlayerChunk = currentIdx
                }
            } catch (_: Throwable) {
                releaseMediaPlayer()
            }
        }
        releaseWakeLock()
        abandonAudioFocus()

        synchronized(stateLock) {
            if (queue.isEmpty()) {
                status = "idle"
            } else if (status == "playing" || status == "loading") {
                status = "paused"
            }
        }
        updateMediaSessionAndNotification()
        emitCurrentState()
    }

    private fun resumeInternal() {
        val (hasQueue, isSystem, idx) = synchronized(stateLock) {
            Triple(queue.isNotEmpty(), ttsEngine == "system", currentIndex)
        }
        if (!hasQueue) {
            stopPlaybackInternal()
            return
        }
        if (!isSystem && pausedMediaPlayerChunk == idx && mediaPlayer != null) {
            if (!requestAudioFocus()) {
                pauseInternal()
                return
            }
            acquireWakeLock()
            try {
                mediaPlayer?.start()
                pausedMediaPlayerChunk = null
                synchronized(stateLock) {
                    status = "playing"
                    errorMessage = null
                }
                updateMediaSessionAndNotification()
                emitCurrentState()
                return
            } catch (_: Throwable) {
                releaseMediaPlayer()
            }
        }
        if (isSystem && !ttsReady) {
            pendingSpeakOnInit = true
            synchronized(stateLock) {
                status = "loading"
                errorMessage = null
            }
            updateMediaSessionAndNotification()
            emitCurrentState()
            return
        }
        speakCurrentChunk()
    }

    private fun nextInternal() {
        val moved = synchronized(stateLock) {
            if (currentIndex + 1 < queue.size) {
                currentIndex += 1
                true
            } else {
                false
            }
        }
        if (!moved) return

        val shouldSpeak = synchronized(stateLock) {
            status == "playing" || status == "loading"
        }
        if (shouldSpeak) {
            speakCurrentChunk()
        } else {
            releaseMediaPlayer()
            updateMediaSessionAndNotification()
            emitCurrentState()
        }
    }

    private fun previousInternal() {
        val moved = synchronized(stateLock) {
            if (currentIndex > 0) {
                currentIndex -= 1
                true
            } else {
                false
            }
        }
        if (!moved && synchronized(stateLock) { queue.isEmpty() }) return

        val shouldSpeak = synchronized(stateLock) {
            status == "playing" || status == "loading"
        }
        if (shouldSpeak) {
            speakCurrentChunk()
        } else {
            releaseMediaPlayer()
            updateMediaSessionAndNotification()
            emitCurrentState()
        }
    }

    private fun stopPlaybackInternal(preserveError: Boolean = false) {
        stopActiveEnginesOnly()
        releaseWakeLock()
        abandonAudioFocus()

        synchronized(stateLock) {
            queue.clear()
            currentIndex = 0
            bookPath = null
            queueGeneration += 1L
            clearPreparedFilesLocked()
            if (!preserveError) {
                status = "idle"
                errorMessage = null
            }
        }

        mediaSession.setPlaybackState(
            PlaybackStateCompat.Builder()
                .setState(PlaybackStateCompat.STATE_STOPPED, 0L, 1.0f)
                .build(),
        )
        emitCurrentState()

        if (isForegroundActive) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
            isForegroundActive = false
        }
        stopSelf()
    }

    private fun applyTtsParametersAndRespeakIfPlaying() {
        val engine = tts
        if (engine != null && ttsReady) {
            applyTtsSettings(engine)
        }
        val shouldRestart = synchronized(stateLock) {
            status == "playing" || (ttsEngine != "system" && status == "loading")
        }
        if (shouldRestart) {
            speakCurrentChunk()
        }
    }

    private fun applyTtsSettings(engine: TextToSpeech) {
        val targetRate: Float
        val targetPitch: Float
        val targetVoice: String?
        synchronized(stateLock) {
            targetRate = rate
            targetPitch = pitch
            targetVoice = voiceName
        }

        engine.setSpeechRate(targetRate)
        engine.setPitch(targetPitch)

        if (!targetVoice.isNullOrBlank()) {
            try {
                val match = engine.voices?.firstOrNull { it.name == targetVoice }
                if (match != null) {
                    engine.voice = match
                }
            } catch (_: Throwable) {
            }
        }
    }

    private fun refreshNotificationOnly() {
        mainHandler.post {
            if (isForegroundActive) {
                updateMediaSessionAndNotification()
            }
        }
    }

    private fun ensureNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val existing = notificationManager.getNotificationChannel(CHANNEL_ID)
        if (existing != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "Leitura por voz",
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "Controles de reprodução da leitura em voz alta"
            setShowBadge(false)
            setSound(null, null)
            enableVibration(false)
        }
        notificationManager.createNotificationChannel(channel)
    }

    private fun ensureForegroundStarted() {
        val notification = buildNotification()
        if (!isForegroundActive) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK,
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            isForegroundActive = true
        } else {
            notificationManager.notify(NOTIFICATION_ID, notification)
        }
    }

    private fun updateMediaSessionAndNotification() {
        val snapshot = currentStateMap()
        val currentStatus = snapshot["status"] as? String ?: "idle"
        val title = snapshot["bookTitle"] as? String ?: "PixelReader"
        val author = snapshot["bookAuthor"] as? String ?: ""
        val unit = snapshot["unitLabel"] as? String ?: "Página"
        val page = (snapshot["pageNumber"] as? Int) ?: 0
        val currentSpeed = ((snapshot["rate"] as? Double) ?: 1.0).toFloat()

        val subtitle = buildString {
            if (page > 0) {
                append("$unit $page")
            }
            if (author.isNotBlank()) {
                if (isNotEmpty()) append(" • ")
                append(author)
            }
            if (isEmpty()) {
                append("Leitura em voz alta")
            }
        }

        val pbState = when (currentStatus) {
            "playing", "loading" -> PlaybackStateCompat.STATE_PLAYING
            "paused" -> PlaybackStateCompat.STATE_PAUSED
            "error" -> PlaybackStateCompat.STATE_ERROR
            else -> PlaybackStateCompat.STATE_STOPPED
        }

        val actions = PlaybackStateCompat.ACTION_PLAY or
            PlaybackStateCompat.ACTION_PAUSE or
            PlaybackStateCompat.ACTION_PLAY_PAUSE or
            PlaybackStateCompat.ACTION_SKIP_TO_NEXT or
            PlaybackStateCompat.ACTION_SKIP_TO_PREVIOUS or
            PlaybackStateCompat.ACTION_STOP

        mediaSession.setPlaybackState(
            PlaybackStateCompat.Builder()
                .setActions(actions)
                .setState(pbState, 0L, currentSpeed)
                .build(),
        )
        mediaSession.setMetadata(
            MediaMetadataCompat.Builder()
                .putString(MediaMetadataCompat.METADATA_KEY_TITLE, title)
                .putString(MediaMetadataCompat.METADATA_KEY_ARTIST, subtitle)
                .build(),
        )

        val notification = buildNotification()
        if (isForegroundActive) {
            notificationManager.notify(NOTIFICATION_ID, notification)
        }
    }

    private fun buildNotification(): Notification {
        val snapshot = currentStateMap()
        val currentStatus = snapshot["status"] as? String ?: "idle"
        val title = snapshot["bookTitle"] as? String ?: "PixelReader"
        val unit = snapshot["unitLabel"] as? String ?: "Página"
        val page = (snapshot["pageNumber"] as? Int) ?: 0
        val snippet = (snapshot["currentText"] as? String ?: "").trim()
        val isPlaying = currentStatus == "playing" || currentStatus == "loading"

        val contentText = when {
            page > 0 && snippet.isNotBlank() -> "$unit $page • $snippet"
            page > 0 -> "$unit $page"
            snippet.isNotBlank() -> snippet
            else -> "Leitura por voz ativa"
        }

        val pendingFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }

        val openAppIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val contentPendingIntent = PendingIntent.getActivity(this, 100, openAppIntent, pendingFlags)

        fun serviceAction(code: Int, action: String): PendingIntent {
            val intent = Intent(this, TtsPlaybackService::class.java).apply {
                this.action = action
            }
            return PendingIntent.getService(this, code, intent, pendingFlags)
        }

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(contentText)
            .setContentIntent(contentPendingIntent)
            .setOngoing(isPlaying)
            .setOnlyAlertOnce(true)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .addAction(
                android.R.drawable.ic_media_previous,
                "Anterior",
                serviceAction(101, ACTION_PREV),
            )
            .addAction(
                if (isPlaying) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play,
                if (isPlaying) "Pausar" else "Continuar",
                serviceAction(102, ACTION_TOGGLE),
            )
            .addAction(
                android.R.drawable.ic_media_next,
                "Próximo",
                serviceAction(103, ACTION_NEXT),
            )
            .addAction(
                android.R.drawable.ic_menu_close_clear_cancel,
                "Parar",
                serviceAction(104, ACTION_STOP),
            )
            .setStyle(
                MediaStyle()
                    .setMediaSession(mediaSession.sessionToken)
                    .setShowActionsInCompactView(0, 1, 2),
            )
            .build()
    }

    private fun requestAudioFocus(): Boolean {
        if (hasAudioFocus) return true
        val granted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val request = audioFocusRequest ?: AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                        .build(),
                )
                .setOnAudioFocusChangeListener(audioFocusListener)
                .build()
                .also { audioFocusRequest = it }
            audioManager.requestAudioFocus(request)
        } else {
            @Suppress("DEPRECATION")
            audioManager.requestAudioFocus(
                audioFocusListener,
                AudioManager.STREAM_MUSIC,
                AudioManager.AUDIOFOCUS_GAIN,
            )
        }
        hasAudioFocus = granted == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        return hasAudioFocus
    }

    private fun abandonAudioFocus() {
        if (!hasAudioFocus) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            audioFocusRequest?.let { audioManager.abandonAudioFocusRequest(it) }
        } else {
            @Suppress("DEPRECATION")
            audioManager.abandonAudioFocus(audioFocusListener)
        }
        hasAudioFocus = false
    }

    private fun acquireWakeLock() {
        val lock = wakeLock ?: return
        try {
            if (lock.isHeld) {
                lock.release()
            }
            lock.acquire(WAKE_LOCK_TIMEOUT_MS)
        } catch (_: Throwable) {
        }
    }

    private fun releaseWakeLock() {
        val lock = wakeLock ?: return
        try {
            if (lock.isHeld) {
                lock.release()
            }
        } catch (_: Throwable) {
        }
    }
}

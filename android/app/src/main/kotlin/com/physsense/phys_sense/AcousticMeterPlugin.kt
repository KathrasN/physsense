package com.physsense.phys_sense

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Handler
import android.os.Looper
import android.os.Process
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel

// Android 16 CDD 5.11 [C-1-5] (MUST): 1 kHz at 94 dB SPL gives RMS 520 for
// 16-bit samples. 94 - 20*log10(520 / 32768) = 129.99.
private const val UNPROCESSED_SPL_AT_FULL_SCALE = 129.99

// Android 16 CDD 5.4.2 (SHOULD, +/-3 dB): 1 kHz at 90 dB SPL gives RMS 2500.
// 90 - 20*log10(2500 / 32768) = 112.35.
private const val VOICE_RECOGNITION_SPL_AT_FULL_SCALE = 112.35

private const val BLOCK_SIZE = 2048
private const val READ_SIZE = 1024
private const val BYTES_PER_FLOAT = 4
private const val MAX_EMPTY_READS = 200
private const val EMPTY_READ_PAUSE_MS = 5L
private const val PREDECESSOR_TIMEOUT_MS = 2000L
private const val PREFERRED_SAMPLE_RATE = 48000
private const val FALLBACK_SAMPLE_RATE = 44100

/** Streams microphone blocks. Audio is never stored. */
internal class AcousticMeterPlugin(
    private val context: Context,
    messenger: BinaryMessenger,
) : EventChannel.StreamHandler {
    private val channel = EventChannel(messenger, CHANNEL_PREFIX + "audio")
    private val mainHandler = Handler(Looper.getMainLooper())

    // Main thread only. Kept after cancel so the next capture can wait for it.
    private var capture: CaptureThread? = null

    init {
        channel.setStreamHandler(SafeStreamHandler(this))
    }

    fun capabilities(): Map<String, String> = mapOf("microphone" to microphoneStatus())

    fun dispose() {
        channel.setStreamHandler(null)
        onCancel(null)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        val status = microphoneStatus()
        if (status != Status.AVAILABLE) {
            events.error(status, "Microphone cannot be used", null)
            return
        }
        val previous = capture
        previous?.cancel()
        val next = CaptureThread(audioSources(), previous, mainHandler, events)
        next.start()
        capture = next
    }

    override fun onCancel(arguments: Any?) {
        // Does not block the UI: the thread stops and releases the microphone
        // itself after the read in progress, normally about 20 ms.
        capture?.cancel()
    }

    private fun microphoneStatus(): String {
        if (!context.hasFeature(PackageManager.FEATURE_MICROPHONE)) {
            return Status.UNAVAILABLE_HARDWARE
        }
        if (!context.isGranted(Manifest.permission.RECORD_AUDIO)) {
            return Status.PERMISSION_REQUIRED
        }
        return Status.AVAILABLE
    }

    private fun audioSources(): List<AudioSourceOption> {
        val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val unprocessed: String? = audioManager.getProperty(
            AudioManager.PROPERTY_SUPPORT_AUDIO_SOURCE_UNPROCESSED,
        )
        val options = ArrayList<AudioSourceOption>()
        if (unprocessed.toBoolean()) {
            options.add(
                AudioSourceOption(
                    MediaRecorder.AudioSource.UNPROCESSED,
                    "UNPROCESSED",
                    UNPROCESSED_SPL_AT_FULL_SCALE,
                ),
            )
        }
        options.add(
            AudioSourceOption(
                MediaRecorder.AudioSource.VOICE_RECOGNITION,
                "VOICE_RECOGNITION",
                VOICE_RECOGNITION_SPL_AT_FULL_SCALE,
            ),
        )
        // The CDD sets no sensitivity for MIC; the VOICE_RECOGNITION value is
        // the closest documented figure.
        options.add(
            AudioSourceOption(
                MediaRecorder.AudioSource.MIC,
                "MIC",
                VOICE_RECOGNITION_SPL_AT_FULL_SCALE,
            ),
        )
        return options
    }
}

private class AudioSourceOption(
    val id: Int,
    val label: String,
    val splAtFullScale: Double,
)

private class OpenRecorder(val record: AudioRecord, val source: AudioSourceOption)

/** Owns one AudioRecord from creation to release; no other thread touches it. */
private class CaptureThread(
    private val sources: List<AudioSourceOption>,
    private var predecessor: Thread?,
    private val mainHandler: Handler,
    private val sink: EventChannel.EventSink,
) : Thread("PhysSenseAudio") {
    @Volatile
    private var cancelled = false

    /** Call on the main thread; nothing is sent to the sink afterwards. */
    fun cancel() {
        cancelled = true
    }

    override fun run() {
        try {
            Process.setThreadPriority(Process.THREAD_PRIORITY_URGENT_AUDIO)
            predecessor?.join(PREDECESSOR_TIMEOUT_MS)
            predecessor = null
            if (cancelled) return

            val recorder = openRecorder()
            if (recorder == null) {
                postError("Microphone is in use or could not be started")
                return
            }
            try {
                captureBlocks(recorder)
            } finally {
                closeRecord(recorder.record)
            }
        } catch (e: Exception) {
            postError(e.toString())
        }
    }

    /** Runs until cancelled. Throws when the recorder breaks. */
    private fun captureBlocks(recorder: OpenRecorder) {
        val sampleRate = recorder.record.sampleRate
        var block = FloatArray(BLOCK_SIZE)
        var filled = 0
        var emptyReads = 0
        while (!cancelled) {
            // Short reads keep the reaction to cancel() quick.
            val wanted = minOf(READ_SIZE, BLOCK_SIZE - filled)
            val count = recorder.record.read(block, filled, wanted, AudioRecord.READ_BLOCKING)
            if (count < 0) throw IllegalStateException("AudioRecord.read returned $count")
            if (count == 0) {
                emptyReads++
                if (emptyReads > MAX_EMPTY_READS) {
                    throw IllegalStateException("Microphone delivers no data")
                }
                Thread.sleep(EMPTY_READ_PAUSE_MS)
            } else {
                emptyReads = 0
                filled += count
            }
            if (filled == BLOCK_SIZE) {
                postBlock(block, sampleRate, recorder.source)
                block = FloatArray(BLOCK_SIZE)
                filled = 0
            }
        }
    }

    private fun postBlock(block: FloatArray, sampleRate: Int, source: AudioSourceOption) {
        for (i in block.indices) {
            val value = block[i]
            block[i] = if (value.isNaN()) 0f else value.coerceIn(-1f, 1f)
        }
        val payload = mapOf<String, Any?>(
            "samples" to block,
            "sampleRate" to sampleRate,
            "source" to source.label,
            "nominalSplAtFullScale" to source.splAtFullScale,
        )
        mainHandler.post {
            if (!cancelled) sink.success(payload)
        }
    }

    private fun postError(message: String) {
        mainHandler.post {
            if (!cancelled) sink.error(Status.OFFLINE_OR_UNAVAILABLE, message, null)
        }
    }

    private fun openRecorder(): OpenRecorder? {
        for (source in sources) {
            for (rate in intArrayOf(PREFERRED_SAMPLE_RATE, FALLBACK_SAMPLE_RATE)) {
                if (cancelled) return null
                val record = openRecord(source.id, rate)
                if (record != null) return OpenRecorder(record, source)
            }
        }
        return null
    }

    // The plugin checks RECORD_AUDIO before starting this thread.
    @SuppressLint("MissingPermission")
    private fun openRecord(source: Int, rate: Int): AudioRecord? {
        val channels = AudioFormat.CHANNEL_IN_MONO
        val encoding = AudioFormat.ENCODING_PCM_FLOAT
        val minBytes = AudioRecord.getMinBufferSize(rate, channels, encoding)
        if (minBytes <= 0) return null
        val bufferBytes = maxOf(minBytes * 2, BLOCK_SIZE * BYTES_PER_FLOAT * 8)
        val record = try {
            AudioRecord(source, rate, channels, encoding, bufferBytes)
        } catch (e: RuntimeException) {
            return null
        }
        var recording = false
        if (record.state == AudioRecord.STATE_INITIALIZED) {
            try {
                record.startRecording()
                recording = record.recordingState == AudioRecord.RECORDSTATE_RECORDING
            } catch (e: RuntimeException) {
                recording = false
            }
        }
        if (!recording) {
            record.release()
            return null
        }
        return record
    }

    private fun closeRecord(record: AudioRecord) {
        try {
            record.stop()
        } catch (e: IllegalStateException) {
            // Already stopped by the system; release is still required.
        }
        record.release()
    }
}

package com.thevolecitor.beatboss

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Rect
import android.graphics.Typeface
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import android.text.Layout
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.StaticLayout
import android.text.TextPaint
import android.text.style.ForegroundColorSpan
import android.view.animation.OvershootInterpolator
import java.io.File
import java.nio.ByteBuffer
import kotlin.math.max
import kotlin.math.min

/**
 * Native Android MP4 (H.264 + AAC) encoder using MediaCodec, MediaExtractor, and MediaMuxer.
 * Avoids requiring an external ffmpeg binary in PATH on Android.
 */
object LyricsVideoEncoder {

    private fun lockSurfaceCanvas(surface: android.view.Surface): Canvas {
        return if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.M) {
            surface.lockHardwareCanvas()
        } else {
            surface.lockCanvas(null)
        }
    }

    interface ProgressCallback {
        fun onProgress(progress: Double, status: String)
    }

    class AnimatedSession(
        val width: Int,
        val height: Int,
        val fps: Int,
        val frameCount: Int,
        val audioPath: String,
        val startMs: Long,
        val durationMs: Long,
        val outputPath: String,
        val bitRate: Int = 3_500_000,
    ) {
        private val evenW = (width and 1.inv()).coerceAtLeast(2)
        private val evenH = (height and 1.inv()).coerceAtLeast(2)
        private val muxer = MediaMuxer(outputPath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        private var videoEncoder: MediaCodec? = null
        private var inputSurface: android.view.Surface? = null
        private var videoTrackIndex = -1
        private var muxerStarted = false
        private var frameIdx = 0
        private var lastWrittenPtsUs = -1L
        private val pendingPtsUs = java.util.ArrayDeque<Long>()
        private val bufferInfo = MediaCodec.BufferInfo()
        private val bitmap = Bitmap.createBitmap(evenW, evenH, Bitmap.Config.ARGB_8888)
        private val srcRect = Rect(0, 0, width, height)
        private val dstRect = Rect(0, 0, evenW, evenH)
        private var rawBitmap: Bitmap? = if (width != evenW || height != evenH) {
            Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        } else null

        fun start() {
            val format = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, evenW, evenH).apply {
                setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
                setInteger(MediaFormat.KEY_BIT_RATE, bitRate)
                setInteger(MediaFormat.KEY_FRAME_RATE, fps)
                setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 2)
                if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.Q) {
                    setInteger(MediaFormat.KEY_MAX_B_FRAMES, 0)
                }
            }
            val enc = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
            enc.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            inputSurface = enc.createInputSurface()
            enc.start()
            videoEncoder = enc
        }

        fun pushRgbaFrame(rgba: ByteArray) {
            val surface = inputSurface ?: return
            val enc = videoEncoder ?: return

            val buf = ByteBuffer.wrap(rgba)
            val targetBmp = rawBitmap
            if (targetBmp == null) {
                bitmap.copyPixelsFromBuffer(buf)
            } else {
                targetBmp.copyPixelsFromBuffer(buf)
            }

            submitCurrentBitmapFrame(surface, enc)
        }

        fun repeatLastFrame(count: Int = 1) {
            val surface = inputSurface ?: return
            val enc = videoEncoder ?: return
            if (frameIdx <= 0) return
            repeat(count.coerceAtLeast(0)) {
                submitCurrentBitmapFrame(surface, enc)
            }
        }

        private fun submitCurrentBitmapFrame(surface: android.view.Surface, enc: MediaCodec) {
            pendingPtsUs.add((frameIdx * 1_000_000L) / fps)
            val targetBmp = rawBitmap
            val canvas: Canvas = lockSurfaceCanvas(surface)
            try {
                if (targetBmp == null) {
                    canvas.drawBitmap(bitmap, 0f, 0f, null)
                } else {
                    canvas.drawBitmap(targetBmp, srcRect, dstRect, null)
                }
            } finally {
                surface.unlockCanvasAndPost(canvas)
            }
            frameIdx++
            drainVideo(enc, endOfStream = false, timeoutUs = 0L)
            // Keep MediaCodec's InputSurface BufferQueue from overflowing/dropping frames
            var spin = 0
            while ((frameIdx - encodedFrames) >= 4 && spin < 8) {
                drainVideo(enc, endOfStream = false, timeoutUs = 2_000L)
                spin++
            }
        }

        fun finish(callback: ProgressCallback?): String {
            val enc = videoEncoder ?: throw IllegalStateException("Encoder not started")
            try {
                enc.signalEndOfInputStream()
                drainVideo(enc, endOfStream = true, timeoutUs = 10_000L)
            } finally {
                try { enc.stop() } catch (_: Throwable) {}
                try { enc.release() } catch (_: Throwable) {}
                try { inputSurface?.release() } catch (_: Throwable) {}
                bitmap.recycle()
                rawBitmap?.recycle()
            }

            // Now remux video + sliced audio into final outputPath
            val tempVideoPath = "$outputPath.vid.mp4"
            try {
                if (muxerStarted) muxer.stop()
            } finally {
                muxer.release()
            }

            val outFile = File(outputPath)
            val vidOnlyFile = File(tempVideoPath)
            if (outFile.exists()) {
                outFile.renameTo(vidOnlyFile)
            }

            callback?.onProgress(0.88, "Muxing audio...")
            try {
                muxVideoAndAudio(
                    videoFilePath = vidOnlyFile.absolutePath,
                    audioPath = audioPath,
                    startMs = startMs,
                    durationMs = durationMs,
                    outputPath = outputPath,
                )
            } finally {
                vidOnlyFile.delete()
            }
            callback?.onProgress(1.0, "Done")
            return outputPath
        }

        fun cancel() {
            try { videoEncoder?.stop() } catch (_: Throwable) {}
            try { videoEncoder?.release() } catch (_: Throwable) {}
            try { inputSurface?.release() } catch (_: Throwable) {}
            try { if (muxerStarted) muxer.stop() } catch (_: Throwable) {}
            try { muxer.release() } catch (_: Throwable) {}
            bitmap.recycle()
            rawBitmap?.recycle()
        }

        private var encodedFrames = 0

        private fun drainVideo(
            enc: MediaCodec,
            endOfStream: Boolean,
            timeoutUs: Long = if (endOfStream) 10_000L else 0L,
        ) {
            while (true) {
                val outIdx = enc.dequeueOutputBuffer(bufferInfo, timeoutUs)
                if (outIdx == MediaCodec.INFO_TRY_AGAIN_LATER) {
                    if (!endOfStream) break
                } else if (outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    if (!muxerStarted) {
                        videoTrackIndex = muxer.addTrack(enc.outputFormat)
                        muxer.start()
                        muxerStarted = true
                    }
                } else if (outIdx >= 0) {
                    val outBuf = enc.getOutputBuffer(outIdx)
                    if (outBuf != null && (bufferInfo.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0 && bufferInfo.size > 0 && muxerStarted) {
                        outBuf.position(bufferInfo.offset)
                        outBuf.limit(bufferInfo.offset + bufferInfo.size)
                        val targetPts = pendingPtsUs.poll() ?: ((encodedFrames * 1_000_000L) / fps)
                        val safePts = if (targetPts <= lastWrittenPtsUs) lastWrittenPtsUs + 1L else targetPts
                        lastWrittenPtsUs = safePts
                        bufferInfo.presentationTimeUs = safePts
                        muxer.writeSampleData(videoTrackIndex, outBuf, bufferInfo)
                        encodedFrames++
                    }
                    enc.releaseOutputBuffer(outIdx, false)
                    if ((bufferInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                        break
                    }
                }
            }
        }
    }

    fun exportStatic(
        pngPath: String,
        audioPath: String,
        startMs: Long,
        durationMs: Long,
        outputPath: String,
        callback: ProgressCallback?,
    ): String {
        callback?.onProgress(0.05, "Decoding card frame...")
        val bmp = BitmapFactory.decodeFile(pngPath)
            ?: throw IllegalStateException("Failed to decode card PNG")

        val evenW = (bmp.width and 1.inv()).coerceAtLeast(2)
        val evenH = (bmp.height and 1.inv()).coerceAtLeast(2)
        val fps = 1
        val totalFrames = 2

        val tempVideoPath = "$outputPath.vid.mp4"
        val muxer = MediaMuxer(tempVideoPath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        var videoTrackIndex = -1
        var muxerStarted = false

        val format = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, evenW, evenH).apply {
            setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
            setInteger(MediaFormat.KEY_BIT_RATE, 2_000_000)
            setInteger(MediaFormat.KEY_FRAME_RATE, fps)
            setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 2)
            if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.Q) {
                setInteger(MediaFormat.KEY_MAX_B_FRAMES, 0)
            }
        }
        val enc = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
        enc.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        val surface = enc.createInputSurface()
        enc.start()

        val bufferInfo = MediaCodec.BufferInfo()
        var encodedFrames = 0

        fun drain(eos: Boolean) {
            val timeoutUs = if (eos) 10_000L else 0L
            while (true) {
                val idx = enc.dequeueOutputBuffer(bufferInfo, timeoutUs)
                if (idx == MediaCodec.INFO_TRY_AGAIN_LATER) {
                    if (!eos) break
                } else if (idx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    if (!muxerStarted) {
                        videoTrackIndex = muxer.addTrack(enc.outputFormat)
                        muxer.start()
                        muxerStarted = true
                    }
                } else if (idx >= 0) {
                    val buf = enc.getOutputBuffer(idx)
                    if (buf != null && (bufferInfo.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0 && bufferInfo.size > 0 && muxerStarted) {
                        buf.position(bufferInfo.offset)
                        buf.limit(bufferInfo.offset + bufferInfo.size)
                        bufferInfo.presentationTimeUs = if (encodedFrames == 0) 0L else (durationMs * 1000L)
                        muxer.writeSampleData(videoTrackIndex, buf, bufferInfo)
                        encodedFrames++
                    }
                    enc.releaseOutputBuffer(idx, false)
                    if ((bufferInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) break
                }
            }
        }

        try {
            val srcRect = Rect(0, 0, bmp.width, bmp.height)
            val dstRect = Rect(0, 0, evenW, evenH)
            for (i in 0 until totalFrames) {
                val canvas = lockSurfaceCanvas(surface)
                try {
                    canvas.drawBitmap(bmp, srcRect, dstRect, null)
                } finally {
                    surface.unlockCanvasAndPost(canvas)
                }
                drain(false)
                val p = 0.1 + 0.55 * ((i + 1).toDouble() / totalFrames)
                callback?.onProgress(p, "Encoding video ${(p * 100).toInt()}%...")
            }
            enc.signalEndOfInputStream()
            drain(true)
        } finally {
            bmp.recycle()
            try { enc.stop() } catch (_: Throwable) {}
            try { enc.release() } catch (_: Throwable) {}
            try { surface.release() } catch (_: Throwable) {}
            try { if (muxerStarted) muxer.stop() } catch (_: Throwable) {}
            muxer.release()
        }

        callback?.onProgress(0.75, "Muxing audio...")
        try {
            muxVideoAndAudio(
                videoFilePath = tempVideoPath,
                audioPath = audioPath,
                startMs = startMs,
                durationMs = durationMs,
                outputPath = outputPath,
            )
        } finally {
            File(tempVideoPath).delete()
        }
        callback?.onProgress(1.0, "Done")
        return outputPath
    }

    private fun muxVideoAndAudio(
        videoFilePath: String,
        audioPath: String,
        startMs: Long,
        durationMs: Long,
        outputPath: String,
    ) {
        val vidExtractor = MediaExtractor()
        val audExtractor = MediaExtractor()
        var muxer: MediaMuxer? = null
        try {
            vidExtractor.setDataSource(videoFilePath)
            var vidTrack = -1
            for (i in 0 until vidExtractor.trackCount) {
                val mime = vidExtractor.getTrackFormat(i).getString(MediaFormat.KEY_MIME) ?: ""
                if (mime.startsWith("video/")) {
                    vidTrack = i
                    break
                }
            }
            if (vidTrack < 0) throw IllegalStateException("No video track generated")
            vidExtractor.selectTrack(vidTrack)
            val vidFormat = vidExtractor.getTrackFormat(vidTrack)

            if (audioPath.startsWith("http://") || audioPath.startsWith("https://")) {
                audExtractor.setDataSource(
                    audioPath,
                    mapOf("User-Agent" to "BeatBoss/1.0 (Flutter)"),
                )
            } else {
                audExtractor.setDataSource(audioPath)
            }
            var audTrack = -1
            for (i in 0 until audExtractor.trackCount) {
                val mime = audExtractor.getTrackFormat(i).getString(MediaFormat.KEY_MIME) ?: ""
                if (mime.startsWith("audio/")) {
                    audTrack = i
                    break
                }
            }
            if (audTrack < 0) throw IllegalStateException("No audio track found in source")
            audExtractor.selectTrack(audTrack)
            val audFormat = audExtractor.getTrackFormat(audTrack)
            val audMime = audFormat.getString(MediaFormat.KEY_MIME) ?: ""

            muxer = MediaMuxer(outputPath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            val muxVidTrack = muxer.addTrack(vidFormat)

            val startUs = startMs * 1000L
            val durUs = durationMs * 1000L
            audExtractor.seekTo(startUs, MediaExtractor.SEEK_TO_CLOSEST_SYNC)

            if (audMime == MediaFormat.MIMETYPE_AUDIO_AAC) {
                val muxAudTrack = muxer.addTrack(audFormat)
                muxer.start()
                copyVideoTrack(vidExtractor, muxer, muxVidTrack)
                copyDirectAudioTrack(audExtractor, muxer, muxAudTrack, startUs, durUs)
            } else {
                transcodeAudioAndMux(
                    vidExtractor = vidExtractor,
                    audExtractor = audExtractor,
                    audFormat = audFormat,
                    audMime = audMime,
                    muxer = muxer,
                    muxVidTrack = muxVidTrack,
                    startUs = startUs,
                    durUs = durUs,
                )
            }
            muxer.stop()
        } finally {
            try { vidExtractor.release() } catch (_: Throwable) {}
            try { audExtractor.release() } catch (_: Throwable) {}
            try { muxer?.release() } catch (_: Throwable) {}
        }
    }

    private fun copyVideoTrack(extractor: MediaExtractor, muxer: MediaMuxer, trackIndex: Int) {
        val buf = ByteBuffer.allocate(512 * 1024)
        val info = MediaCodec.BufferInfo()
        while (true) {
            val size = extractor.readSampleData(buf, 0)
            if (size < 0) break
            info.offset = 0
            info.size = size
            info.presentationTimeUs = extractor.sampleTime
            info.flags = if ((extractor.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC) != 0) {
                MediaCodec.BUFFER_FLAG_KEY_FRAME
            } else 0
            muxer.writeSampleData(trackIndex, buf, info)
            extractor.advance()
        }
    }

    private fun copyDirectAudioTrack(
        extractor: MediaExtractor,
        muxer: MediaMuxer,
        trackIndex: Int,
        startUs: Long,
        durUs: Long,
    ) {
        val buf = ByteBuffer.allocate(256 * 1024)
        val info = MediaCodec.BufferInfo()
        var basePts = -1L
        while (true) {
            val size = extractor.readSampleData(buf, 0)
            if (size < 0) break
            val sampleTime = extractor.sampleTime
            if (sampleTime < startUs) {
                extractor.advance()
                continue
            }
            if (basePts < 0) basePts = sampleTime
            val relPts = sampleTime - basePts
            if (relPts > durUs) break
            info.offset = 0
            info.size = size
            info.presentationTimeUs = relPts
            info.flags = if ((extractor.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC) != 0) {
                MediaCodec.BUFFER_FLAG_KEY_FRAME
            } else 0
            muxer.writeSampleData(trackIndex, buf, info)
            extractor.advance()
        }
    }

    private fun transcodeAudioAndMux(
        vidExtractor: MediaExtractor,
        audExtractor: MediaExtractor,
        audFormat: MediaFormat,
        audMime: String,
        muxer: MediaMuxer,
        muxVidTrack: Int,
        startUs: Long,
        durUs: Long,
    ) {
        if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.N) {
            audFormat.setInteger(MediaFormat.KEY_PCM_ENCODING, android.media.AudioFormat.ENCODING_PCM_16BIT)
        }
        if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.P) {
            audFormat.setInteger(MediaFormat.KEY_MAX_OUTPUT_CHANNEL_COUNT, 2)
        }
        val decoder = MediaCodec.createDecoderByType(audMime)
        decoder.configure(audFormat, null, null, 0)
        decoder.start()

        var encoder: MediaCodec? = null
        var actualSampleRate = if (audFormat.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
            audFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE)
        } else 44100
        var actualChannels = if (audFormat.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
            audFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
        } else 2
        var actualPcmEncoding = android.media.AudioFormat.ENCODING_PCM_16BIT
        var targetEncChannels = actualChannels.coerceIn(1, 2)
        val targetEncSampleRate = 48000

        val decInfo = MediaCodec.BufferInfo()
        val encInfo = MediaCodec.BufferInfo()
        var muxAudTrack = -1
        var muxerStarted = false
        var sawInputEos = false
        var sawDecoderEos = false
        var sawEncoderEos = false
        var totalPcmBytes = 0L

        fun ensureEncoderStarted(fmt: MediaFormat) {
            if (encoder != null) return
            if (fmt.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
                actualSampleRate = fmt.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            }
            if (fmt.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
                actualChannels = fmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            }
            if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.N &&
                fmt.containsKey(MediaFormat.KEY_PCM_ENCODING)
            ) {
                actualPcmEncoding = fmt.getInteger(MediaFormat.KEY_PCM_ENCODING)
            }
            targetEncChannels = actualChannels.coerceIn(1, 2)
            val aacFormat = MediaFormat.createAudioFormat(
                MediaFormat.MIMETYPE_AUDIO_AAC,
                targetEncSampleRate,
                targetEncChannels,
            ).apply {
                setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
                setInteger(MediaFormat.KEY_BIT_RATE, 192_000)
                setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 64 * 1024)
            }
            val enc = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
            enc.configure(aacFormat, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            enc.start()
            encoder = enc
        }

        fun drainEncoder(timeoutUs: Long) {
            val enc = encoder ?: return
            while (true) {
                val encOutIdx = enc.dequeueOutputBuffer(encInfo, timeoutUs)
                if (encOutIdx == MediaCodec.INFO_TRY_AGAIN_LATER) break
                if (encOutIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    if (!muxerStarted) {
                        muxAudTrack = muxer.addTrack(enc.outputFormat)
                        muxer.start()
                        muxerStarted = true
                        copyVideoTrack(vidExtractor, muxer, muxVidTrack)
                    }
                } else if (encOutIdx >= 0) {
                    val encOutBuf = enc.getOutputBuffer(encOutIdx)
                    if (encOutBuf != null && (encInfo.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0 && encInfo.size > 0 && muxerStarted) {
                        encOutBuf.position(encInfo.offset)
                        encOutBuf.limit(encInfo.offset + encInfo.size)
                        muxer.writeSampleData(muxAudTrack, encOutBuf, encInfo)
                    }
                    enc.releaseOutputBuffer(encOutIdx, false)
                    if ((encInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                        sawEncoderEos = true
                        break
                    }
                }
            }
        }

        try {
            while (!sawEncoderEos) {
                if (!sawInputEos) {
                    val inIdx = decoder.dequeueInputBuffer(5000)
                    if (inIdx >= 0) {
                        val inBuf = decoder.getInputBuffer(inIdx)!!
                        val size = audExtractor.readSampleData(inBuf, 0)
                        val pts = audExtractor.sampleTime
                        if (size < 0 || pts > startUs + durUs + 500_000L) {
                            decoder.queueInputBuffer(inIdx, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            sawInputEos = true
                        } else {
                            decoder.queueInputBuffer(inIdx, 0, size, pts, 0)
                            audExtractor.advance()
                        }
                    }
                }

                if (!sawDecoderEos) {
                    val outIdx = decoder.dequeueOutputBuffer(decInfo, 5000)
                    if (outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                        ensureEncoderStarted(decoder.outputFormat)
                    } else if (outIdx >= 0) {
                        ensureEncoderStarted(decoder.outputFormat)
                        val enc = encoder!!
                        val decBuf = decoder.getOutputBuffer(outIdx)
                        val isEos = (decInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0
                        if (decBuf != null && decInfo.size > 0 && decInfo.presentationTimeUs >= startUs) {
                            val bytesPerSample = when (actualPcmEncoding) {
                                android.media.AudioFormat.ENCODING_PCM_8BIT -> 1
                                android.media.AudioFormat.ENCODING_PCM_FLOAT -> 4
                                21 -> 3  // ENCODING_PCM_24BIT_PACKED
                                22 -> 4  // ENCODING_PCM_32BIT
                                else -> 2 // ENCODING_PCM_16BIT
                            }
                            val inBytesPerFrame = (bytesPerSample * actualChannels).coerceAtLeast(1)
                            val inFrames = decInfo.size / inBytesPerFrame
                            if (inFrames > 0) {
                                decBuf.position(decInfo.offset)
                                decBuf.order(java.nio.ByteOrder.LITTLE_ENDIAN)

                                fun readSample16(): Short {
                                    return when (actualPcmEncoding) {
                                        android.media.AudioFormat.ENCODING_PCM_8BIT -> {
                                            val u = decBuf.get().toInt() and 0xFF
                                            ((u - 128) shl 8).toShort()
                                        }
                                        android.media.AudioFormat.ENCODING_PCM_FLOAT -> {
                                            val f = decBuf.getFloat().coerceIn(-1f, 1f)
                                            (f * 32767f).toInt().toShort()
                                        }
                                        21 -> { // ENCODING_PCM_24BIT_PACKED (LE)
                                            decBuf.get() // LSB
                                            val mid = decBuf.get().toInt() and 0xFF
                                            val msb = decBuf.get().toInt()
                                            ((msb shl 8) or mid).toShort()
                                        }
                                        22 -> { // ENCODING_PCM_32BIT (LE)
                                            (decBuf.getInt() shr 16).toShort()
                                        }
                                        else -> decBuf.getShort()
                                    }
                                }

                                // 1. Convert any bit depth / multi-channel PCM to 16-bit stereo/mono
                                val normShorts = ShortArray(inFrames * targetEncChannels)
                                if (actualChannels > 2) {
                                    for (f in 0 until inFrames) {
                                        val l = readSample16().toInt()
                                        val r = readSample16().toInt()
                                        val c = if (actualChannels >= 3) readSample16().toInt() else 0
                                        for (ch in 3 until actualChannels) readSample16()
                                        normShorts[f * 2] = (l + (c * 707) / 1000).coerceIn(-32768, 32767).toShort()
                                        normShorts[f * 2 + 1] = (r + (c * 707) / 1000).coerceIn(-32768, 32767).toShort()
                                    }
                                } else {
                                    for (i in normShorts.indices) {
                                        normShorts[i] = readSample16()
                                    }
                                }

                                // 2. Resample to 44.1 kHz if source rate differs (e.g. 96kHz / 48kHz -> 44.1kHz)
                                val outShorts: ShortArray = if (actualSampleRate == targetEncSampleRate) {
                                    normShorts
                                } else {
                                    val outFrames = max(1, ((inFrames.toLong() * targetEncSampleRate) / actualSampleRate).toInt())
                                    val resampled = ShortArray(outFrames * targetEncChannels)
                                    val ratio = actualSampleRate.toDouble() / targetEncSampleRate.toDouble()
                                    for (of in 0 until outFrames) {
                                        val srcPos = of * ratio
                                        val idx0 = srcPos.toInt().coerceIn(0, inFrames - 1)
                                        val idx1 = (idx0 + 1).coerceIn(0, inFrames - 1)
                                        val frac = (srcPos - idx0).toFloat()
                                        for (ch in 0 until targetEncChannels) {
                                            val s0 = normShorts[idx0 * targetEncChannels + ch].toFloat()
                                            val s1 = normShorts[idx1 * targetEncChannels + ch].toFloat()
                                            resampled[of * targetEncChannels + ch] =
                                                (s0 + (s1 - s0) * frac).toInt().coerceIn(-32768, 32767).toShort()
                                        }
                                    }
                                    resampled
                                }

                                val outBytesPerFrame = (2 * targetEncChannels).coerceAtLeast(2)
                                val pcmLen = outShorts.size * 2
                                val pcmBytes = ByteArray(pcmLen)
                                ByteBuffer.wrap(pcmBytes).order(java.nio.ByteOrder.LITTLE_ENDIAN)
                                    .asShortBuffer().put(outShorts)

                                var offset = 0
                                var remaining = pcmLen
                                while (remaining > 0) {
                                    val currentUs = (totalPcmBytes / outBytesPerFrame) * 1_000_000L / targetEncSampleRate
                                    if (currentUs > durUs) {
                                        remaining = 0
                                        break
                                    }
                                    val encInIdx = enc.dequeueInputBuffer(5000)
                                    if (encInIdx >= 0) {
                                        val encInBuf = enc.getInputBuffer(encInIdx)!!
                                        encInBuf.clear()
                                        val toCopy = min(encInBuf.remaining(), remaining)
                                        encInBuf.put(pcmBytes, offset, toCopy)
                                        enc.queueInputBuffer(encInIdx, 0, toCopy, currentUs, 0)
                                        totalPcmBytes += toCopy
                                        offset += toCopy
                                        remaining -= toCopy
                                    }
                                    drainEncoder(0)
                                }
                            }
                        }
                        decoder.releaseOutputBuffer(outIdx, false)
                        if (isEos) {
                            sawDecoderEos = true
                            while (true) {
                                val encInIdx = enc.dequeueInputBuffer(5000)
                                if (encInIdx >= 0) {
                                    enc.queueInputBuffer(encInIdx, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                                    break
                                }
                                drainEncoder(1000)
                            }
                        }
                    }
                }

                drainEncoder(2000)
                if (sawDecoderEos && encoder == null) {
                    break
                }
            }
        } finally {
            try { decoder.stop() } catch (_: Throwable) {}
            try { decoder.release() } catch (_: Throwable) {}
            try { encoder?.stop() } catch (_: Throwable) {}
            try { encoder?.release() } catch (_: Throwable) {}
        }
    }

    data class NativeWord(val text: String, val startMs: Long, val endMs: Long)
    data class NativeLine(
        val text: String,
        val startMs: Long,
        val endMs: Long,
        val words: List<NativeWord>,
    )

    /**
     * Native zero-readback animated lyrics MP4 encoder.
     * Draws the pre-rendered static card background once, then renders lyric lines/words
     * directly onto MediaCodec's Surface in a tight loop (no VSync throttling or GPU->CPU readback).
     */
    fun exportAnimatedNative(
        bgPngPath: String,
        audioPath: String,
        startMs: Long,
        durationMs: Long,
        outputPath: String,
        fps: Int,
        bitRate: Int,
        normLeft: Float,
        normTop: Float,
        normWidth: Float,
        normHeight: Float,
        fontSizePx: Float,
        fgColor: Int,
        centered: Boolean,
        extraBold: Boolean,
        showQuotes: Boolean,
        wordSync: Boolean,
        lineMoving: Boolean,
        startLineIndex: Int,
        selectedLineCount: Int,
        rawLines: List<Map<String, Any?>>,
        callback: ProgressCallback?,
    ): String {
        callback?.onProgress(0.03, "Preparing native renderer...")
        val bgBmp = BitmapFactory.decodeFile(bgPngPath)
            ?: throw IllegalStateException("Failed to decode background PNG")

        val evenW = (bgBmp.width and 1.inv()).coerceAtLeast(2)
        val evenH = (bgBmp.height and 1.inv()).coerceAtLeast(2)
        val frameCount = max(1, ((durationMs / 1000.0) * fps).toInt())

        val lines = rawLines.map { m ->
            val txt = m["text"] as? String ?: ""
            val sMs = (m["startMs"] as? Number)?.toLong() ?: 0L
            val eMs = (m["endMs"] as? Number)?.toLong() ?: (sMs + 4000L)
            @Suppress("UNCHECKED_CAST")
            val rawW = m["words"] as? List<Map<String, Any?>> ?: emptyList()
            val words = rawW.map { w ->
                val ws = (w["startMs"] as? Number)?.toLong() ?: sMs
                val we = (w["endMs"] as? Number)?.toLong() ?: (ws + 450L)
                NativeWord(w["text"] as? String ?: "", ws, we)
            }
            NativeLine(txt, sMs, eMs, words)
        }

        val tempVideoPath = "$outputPath.vid.mp4"
        val muxer = MediaMuxer(tempVideoPath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        var videoTrackIndex = -1
        var muxerStarted = false

        val format = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, evenW, evenH).apply {
            setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
            setInteger(MediaFormat.KEY_BIT_RATE, bitRate)
            setInteger(MediaFormat.KEY_FRAME_RATE, fps)
            setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 2)
            if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.Q) {
                setInteger(MediaFormat.KEY_MAX_B_FRAMES, 0)
            }
        }
        val enc = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
        enc.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        val surface = enc.createInputSurface()
        enc.start()

        val bufferInfo = MediaCodec.BufferInfo()
        var encodedFrames = 0

        fun drain(eos: Boolean) {
            val timeoutUs = if (eos) 10_000L else 0L
            while (true) {
                val idx = enc.dequeueOutputBuffer(bufferInfo, timeoutUs)
                if (idx == MediaCodec.INFO_TRY_AGAIN_LATER) {
                    if (!eos) break
                } else if (idx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    if (!muxerStarted) {
                        videoTrackIndex = muxer.addTrack(enc.outputFormat)
                        muxer.start()
                        muxerStarted = true
                    }
                } else if (idx >= 0) {
                    val buf = enc.getOutputBuffer(idx)
                    if (buf != null && (bufferInfo.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0 && bufferInfo.size > 0 && muxerStarted) {
                        buf.position(bufferInfo.offset)
                        buf.limit(bufferInfo.offset + bufferInfo.size)
                        bufferInfo.presentationTimeUs = (encodedFrames * 1_000_000L) / fps
                        muxer.writeSampleData(videoTrackIndex, buf, bufferInfo)
                        encodedFrames++
                    }
                    enc.releaseOutputBuffer(idx, false)
                    if ((bufferInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) break
                }
            }
        }

        val boxLeft = (normLeft * evenW).coerceIn(0f, evenW.toFloat())
        val boxTop = (normTop * evenH).coerceIn(0f, evenH.toFloat())
        val boxWidth = (normWidth * evenW).coerceAtLeast(40f).toInt()
        val boxHeight = (normHeight * evenH).coerceAtLeast(40f)
        val align = if (centered) Layout.Alignment.ALIGN_CENTER else Layout.Alignment.ALIGN_NORMAL

        val textPaint = TextPaint(TextPaint.ANTI_ALIAS_FLAG).apply {
            color = fgColor
            textSize = fontSizePx
            typeface = Typeface.create(Typeface.DEFAULT, if (extraBold) Typeface.BOLD else Typeface.NORMAL)
        }
        val overshoot = OvershootInterpolator(1.25f)

        fun withAlpha(color: Int, factor: Float): Int {
            val a = ((Color.alpha(color) * factor).toInt()).coerceIn(0, 255)
            return Color.argb(a, Color.red(color), Color.green(color), Color.blue(color))
        }

        fun buildLineCharSeq(line: NativeLine, displayTxt: String, curMs: Long, isActive: Boolean): CharSequence {
            if (!wordSync || !isActive || line.words.isEmpty()) {
                return displayTxt
            }
            val sb = SpannableStringBuilder()
            for (wIdx in line.words.indices) {
                val w = line.words[wIdx]
                val wStart = w.startMs
                val wEnd = if (w.endMs > wStart) w.endMs else (wStart + 450L)
                val p = when {
                    curMs >= wEnd -> 1f
                    curMs <= wStart -> 0f
                    else -> ((curMs - wStart).toFloat() / (wEnd - wStart).coerceAtLeast(1L)).coerceIn(0f, 1f)
                }
                val alphaFactor = 0.36f + 0.64f * p
                val startSpan = sb.length
                sb.append(w.text)
                sb.setSpan(
                    ForegroundColorSpan(withAlpha(fgColor, alphaFactor)),
                    startSpan,
                    sb.length,
                    Spanned.SPAN_EXCLUSIVE_EXCLUSIVE,
                )
            }
            return sb
        }

        fun buildStaticLayout(cs: CharSequence, widthPx: Int): StaticLayout {
            return if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.M) {
                StaticLayout.Builder.obtain(cs, 0, cs.length, textPaint, widthPx)
                    .setAlignment(align)
                    .setLineSpacing(0f, 1.28f)
                    .setIncludePad(false)
                    .build()
            } else {
                @Suppress("DEPRECATION")
                StaticLayout(cs, textPaint, widthPx, align, 1.28f, 0f, false)
            }
        }

        try {
            val srcRect = Rect(0, 0, bgBmp.width, bgBmp.height)
            val dstRect = Rect(0, 0, evenW, evenH)

            for (i in 0 until frameCount) {
                val curMs = startMs + ((i * 1000L) / fps)
                val canvas = lockSurfaceCanvas(surface)
                try {
                    canvas.drawBitmap(bgBmp, srcRect, dstRect, null)
                    canvas.save()
                    canvas.clipRect(boxLeft, boxTop, boxLeft + boxWidth, boxTop + boxHeight)

                    if (lineMoving && lines.isNotEmpty()) {
                        var activeIdx = startLineIndex.coerceIn(0, lines.lastIndex)
                        for (k in activeIdx until lines.size) {
                            if (lines[k].startMs <= curMs) activeIdx = k else break
                        }
                        var virtualPos = activeIdx.toFloat()
                        if (activeIdx > startLineIndex) {
                            val sinceMs = (curMs - lines[activeIdx].startMs).coerceIn(0L, 440L)
                            val t = sinceMs / 440f
                            val eased = overshoot.getInterpolation(t)
                            virtualPos = (activeIdx - 1) + eased
                        }
                        val slotH = boxHeight * 0.41f
                        val centerY = boxTop + boxHeight * 0.5f
                        val minIdx = (activeIdx - 2).coerceAtLeast(0)
                        val maxIdx = (activeIdx + 2).coerceAtMost(lines.lastIndex)

                        for (k in minIdx..maxIdx) {
                            val delta = k - virtualPos
                            val dist = kotlin.math.abs(delta)
                            val alpha = (1f - dist * 0.62f).coerceIn(0f, 1f)
                            if (alpha <= 0.02f) continue
                            val scale = (1f - dist * 0.11f).coerceIn(0.82f, 1.04f)
                            val isAct = k == activeIdx
                            val txt = if (showQuotes && isAct) "“${lines[k].text}”" else lines[k].text
                            textPaint.color = withAlpha(fgColor, alpha)
                            val cs = buildLineCharSeq(lines[k], txt, curMs, isAct)
                            val layout = buildStaticLayout(cs, boxWidth)
                            canvas.save()
                            val pivotX = if (centered) boxLeft + boxWidth * 0.5f else boxLeft
                            val targetY = centerY + delta * slotH - layout.height * 0.5f
                            canvas.translate(pivotX, targetY)
                            canvas.scale(scale, scale, 0f, layout.height * 0.5f)
                            canvas.translate(if (centered) -boxWidth * 0.5f else 0f, 0f)
                            layout.draw(canvas)
                            canvas.restore()
                        }
                    } else if (lines.isNotEmpty()) {
                        val sIdx = startLineIndex.coerceIn(0, lines.lastIndex)
                        val eIdx = (sIdx + selectedLineCount).coerceAtMost(lines.size)
                        val layouts = ArrayList<StaticLayout>(eIdx - sIdx)
                        var rawTextH = 0f
                        textPaint.color = fgColor
                        for (k in sIdx until eIdx) {
                            val rawTxt = lines[k].text
                            val txt = if (showQuotes) {
                                "${if (k == sIdx) "“" else ""}$rawTxt${if (k == eIdx - 1) "”" else ""}"
                            } else rawTxt
                            val cs = buildLineCharSeq(lines[k], txt, curMs, true)
                            val sl = buildStaticLayout(cs, boxWidth)
                            layouts.add(sl)
                            rawTextH += sl.height
                        }
                        val gaps = (layouts.size - 1).coerceAtLeast(1)
                        val extraSpace = (boxHeight - rawTextH).coerceAtLeast(0f)
                        val gapPx = (fontSizePx * 0.32f + extraSpace / gaps)
                            .coerceIn(fontSizePx * 0.14f, fontSizePx * 1.4f)
                        val totalH = rawTextH + gapPx * (layouts.size - 1).coerceAtLeast(0)
                        var y = boxTop + ((boxHeight - totalH) * 0.5f).coerceAtLeast(0f)
                        for (sl in layouts) {
                            canvas.save()
                            canvas.translate(boxLeft, y)
                            sl.draw(canvas)
                            canvas.restore()
                            y += sl.height + gapPx
                        }
                    }

                    canvas.restore()
                } finally {
                    surface.unlockCanvasAndPost(canvas)
                }

                drain(false)
                if (i % 6 == 0 || i == frameCount - 1) {
                    val p = 0.05 + 0.78 * ((i + 1).toDouble() / frameCount)
                    callback?.onProgress(p, "Encoding frame ${i + 1} / $frameCount")
                }
            }
            enc.signalEndOfInputStream()
            drain(true)
        } finally {
            bgBmp.recycle()
            try { enc.stop() } catch (_: Throwable) {}
            try { enc.release() } catch (_: Throwable) {}
            try { surface.release() } catch (_: Throwable) {}
            try { if (muxerStarted) muxer.stop() } catch (_: Throwable) {}
            muxer.release()
        }

        callback?.onProgress(0.88, "Muxing audio...")
        try {
            muxVideoAndAudio(
                videoFilePath = tempVideoPath,
                audioPath = audioPath,
                startMs = startMs,
                durationMs = durationMs,
                outputPath = outputPath,
            )
        } finally {
            File(tempVideoPath).delete()
        }
        callback?.onProgress(1.0, "Done")
        return outputPath
    }
}


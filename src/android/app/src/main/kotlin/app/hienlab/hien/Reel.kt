package app.hienlab.hien

import android.graphics.ImageFormat
import android.media.Image
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.media.MediaMuxer
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.TreeMap
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** Frames and sound in, frames and sound out. All picture work happens in Dart. */
class Reel : MethodChannel.MethodCallHandler {
    private val pool = Executors.newCachedThreadPool()
    private val main = Handler(Looper.getMainLooper())
    private val decoders = ConcurrentHashMap<Int, Decoder>()
    private val encoders = ConcurrentHashMap<Int, Encoder>()
    private val ids = AtomicInteger(1)

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val work: () -> Any? = when (call.method) {
            "probe" -> ({ probe(call.argument("path")!!) })
            "open" -> ({ val id = ids.getAndIncrement(); decoders[id] = Decoder(call.argument("path")!!, call.argument("side")!!); id })
            "frame" -> ({ decoders[call.argument<Int>("id")!!]?.frame(call.argument<Number>("us")!!.toLong()) })
            "close" -> ({ decoders.remove(call.argument<Int>("id")!!)?.close(); null })
            "pcm" -> ({ pcm(call.argument("path")!!, call.argument("out")!!, call.argument<Number>("from")!!.toLong(), call.argument<Number>("to")!!.toLong()) })
            "encode" -> ({
                val id = ids.getAndIncrement()
                encoders[id] = Encoder(call.argument("path")!!, call.argument("w")!!, call.argument("h")!!, call.argument("fps")!!, call.argument("rate")!!, call.argument("pcm"))
                id
            })
            "push" -> ({ encoders[call.argument<Int>("id")!!]!!.push(call.argument("rgba")!!); null })
            "finish" -> ({ encoders.remove(call.argument<Int>("id")!!)!!.finish(); null })
            "cancel" -> ({ encoders.remove(call.argument<Int>("id")!!)?.cancel(); null })
            else -> { result.notImplemented(); return }
        }
        pool.execute {
            try {
                val r = work()
                main.post { result.success(r) }
            } catch (e: Throwable) {
                Log.w("hien.reel", call.method, e) // Codecs seldom say more than "IllegalStateException"; the trace says where.
                main.post { result.error("reel", e.message ?: e.javaClass.simpleName, null) }
            }
        }
    }

    fun dispose() {
        decoders.values.forEach { d -> pool.execute { d.close() } }
        encoders.values.forEach { e -> pool.execute { e.cancel() } }
        decoders.clear(); encoders.clear()
        pool.shutdown()
    }

    private fun probe(path: String): Map<String, Any?> {
        val m = MediaMetadataRetriever()
        try {
            m.setDataSource(path)
            fun n(k: Int) = m.extractMetadata(k)?.toDoubleOrNull()
            val turned = (n(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION) ?: 0.0).toInt() % 180 != 0
            val w = n(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH) ?: throw IllegalArgumentException("Tệp không có hình")
            val h = n(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT) ?: throw IllegalArgumentException("Tệp không có hình")
            val ms = n(MediaMetadataRetriever.METADATA_KEY_DURATION) ?: 0.0
            val frames = if (Build.VERSION.SDK_INT >= 28) n(MediaMetadataRetriever.METADATA_KEY_VIDEO_FRAME_COUNT) else null
            return mapOf("w" to if (turned) h else w, "h" to if (turned) w else h, "seconds" to ms / 1000,
                "fps" to if (frames != null && ms > 0) frames / ms * 1000 else 30.0,
                "sound" to (m.extractMetadata(MediaMetadataRetriever.METADATA_KEY_HAS_AUDIO) == "yes"))
        } finally { m.release() }
    }

    /** Decodes sound to interleaved 16-bit stereo at 44.1 kHz. Returns the number of stereo samples written. */
    private fun pcm(path: String, out: String, from: Long, to: Long): Int {
        val x = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            x.setDataSource(path)
            val track = (0 until x.trackCount).firstOrNull { x.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true } ?: return 0
            x.selectTrack(track)
            val f = x.getTrackFormat(track)
            x.seekTo(from, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
            codec = MediaCodec.createDecoderByType(f.getString(MediaFormat.KEY_MIME)!!)
            codec.configure(f, null, null, 0); codec.start()
            var rate = f.getInteger(MediaFormat.KEY_SAMPLE_RATE); var ch = f.getInteger(MediaFormat.KEY_CHANNEL_COUNT); var float = false
            val info = MediaCodec.BufferInfo()
            val want = ((to - from) * 44100 / 1_000_000).toInt()
            var written = 0; var carry = 0.0; var first = true; var eosIn = false
            var pl = 0; var pr = 0; val patience = Patience("Bộ đọc tiếng đứng yên")
            FileOutputStream(out).buffered(1 shl 16).use { os ->
                fun put(l: Int, r: Int) { os.write(l); os.write(l shr 8); os.write(r); os.write(r shr 8); written++ }
                while (written < want) {
                    patience.tick()
                    if (!eosIn) {
                        val i = codec.dequeueInputBuffer(5000)
                        if (i >= 0) {
                            val n = x.readSampleData(codec.getInputBuffer(i)!!, 0)
                            if (n < 0) { codec.queueInputBuffer(i, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM); eosIn = true }
                            else { codec.queueInputBuffer(i, 0, n, x.sampleTime, 0); x.advance() }
                        }
                    }
                    val o = codec.dequeueOutputBuffer(info, 5000)
                    if (o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                        rate = codec.outputFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE); ch = codec.outputFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                        float = codec.outputFormat.containsKey(MediaFormat.KEY_PCM_ENCODING) && codec.outputFormat.getInteger(MediaFormat.KEY_PCM_ENCODING) == 4
                    }
                    if (o < 0) continue
                    patience.moved()
                    val b = codec.getOutputBuffer(o)!!.order(ByteOrder.LITTLE_ENDIAN)
                    b.position(info.offset); b.limit(info.offset + info.size)
                    val frames = info.size / ((if (float) 4 else 2) * ch)
                    fun s(k: Int, c: Int): Int { val q = info.offset + (k * ch + min(c, ch - 1)) * (if (float) 4 else 2)
                        return if (float) (b.getFloat(q) * 32767).toInt().coerceIn(-32768, 32767) else b.getShort(q).toInt() }
                    if (first && frames > 0) {
                        first = false
                        // Line the first packet up with the requested start: skip into it, or pad with silence.
                        val lead = (from - info.presentationTimeUs) * rate / 1_000_000.0
                        carry = max(0.0, lead)
                        var pad = (max(0.0, -lead) * 44100 / rate).toInt()
                        while (pad-- > 0 && written < want) put(0, 0)
                    }
                    val step = rate / 44100.0
                    while (carry < frames && written < want) {
                        val i = carry.toInt(); val t = carry - i
                        val l0 = if (i == 0) pl else s(i - 1, 0); val r0 = if (i == 0) pr else s(i - 1, 1)
                        put((l0 + (s(i, 0) - l0) * t).toInt(), (r0 + (s(i, 1) - r0) * t).toInt())
                        carry += step
                    }
                    carry -= frames
                    if (frames > 0) { pl = s(frames - 1, 0); pr = s(frames - 1, 1) }
                    codec.releaseOutputBuffer(o, false)
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
                }
            }
            return written
        } finally {
            try { codec?.stop() } catch (_: Throwable) {}
            codec?.release(); x.release()
        }
    }
}

/** Random access to frames. Forward steps are cheap; backward steps keep a short run of frames. */
class Decoder(path: String, private val side: Int) {
    private val x = MediaExtractor()
    private var codec: MediaCodec
    private val others: MutableList<String>
    private val format: MediaFormat
    private var name = ""
    private var proved = false
    private var fed = false
    private val info = MediaCodec.BufferInfo()
    private val turn: Int
    private val hd: Boolean
    private var w = 0; private var h = 0
    private var prev = -1; private var prevUs = -1L
    private var next = -1; private var nextUs = -1L
    private var eosIn = false; private var eosOut = false; private var closed = false
    private val back = TreeMap<Long, ByteArray>()
    private var backTo = -1L
    private var lastUs = -1L; private var last: ByteArray? = null

    init {
        try {
            x.setDataSource(path)
            val t = (0 until x.trackCount).first { x.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("video/") == true }
            x.selectTrack(t)
            val f = x.getTrackFormat(t)
            turn = if (f.containsKey(MediaFormat.KEY_ROTATION)) f.getInteger(MediaFormat.KEY_ROTATION) else 0
            hd = if (f.containsKey(MediaFormat.KEY_COLOR_STANDARD)) f.getInteger(MediaFormat.KEY_COLOR_STANDARD) == MediaFormat.COLOR_STANDARD_BT709 || f.getInteger(MediaFormat.KEY_COLOR_STANDARD) == MediaFormat.COLOR_STANDARD_BT2020
                 else f.getInteger(MediaFormat.KEY_HEIGHT) >= 720
            others = readers(f)
            f.setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible)
            if (Build.VERSION.SDK_INT >= 31) f.setInteger(MediaFormat.KEY_COLOR_TRANSFER_REQUEST, MediaFormat.COLOR_TRANSFER_SDR_VIDEO)
            f.setInteger(MediaFormat.KEY_ROTATION, 0)
            format = f
            codec = start()
        } catch (e: Throwable) { x.release(); throw e }
    }

    /** Every decoder of this kind of film, those that say they can read this very one first. */
    private fun readers(f: MediaFormat): MutableList<String> {
        val mime = f.getString(MediaFormat.KEY_MIME)!!
        val all = MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos.filter { c -> !c.isEncoder && !(Build.VERSION.SDK_INT >= 29 && c.isAlias) && !c.name.endsWith(".secure") && c.supportedTypes.any { it.equals(mime, true) } }
        return all.sortedBy { try { if (it.getCapabilitiesForType(mime).isFormatSupported(f)) 0 else 1 } catch (_: Exception) { 1 } }.map { it.name }.toMutableList()
    }

    /** The next decoder that will start at all. */
    private fun start(): MediaCodec {
        var wrong: Throwable = IllegalStateException("Máy không có bộ đọc loại phim này")
        while (others.isNotEmpty()) {
            var c: MediaCodec? = null
            try {
                name = others.removeAt(0)
                c = MediaCodec.createByCodecName(name)
                c.configure(format, null, null, 0); c.start()
                return c
            } catch (e: Throwable) { c?.release(); wrong = e }
        }
        throw wrong
    }

    private fun drop() { if (prev >= 0) codec.releaseOutputBuffer(prev, false); if (next >= 0) codec.releaseOutputBuffer(next, false); prev = -1; next = -1; prevUs = -1; nextUs = -1 }

    @Synchronized fun frame(us: Long): Map<String, Any?> {
        check(!closed) { "Đã đóng" }
        while (true) {
            try { return find(us).also { proved = true } }
            catch (e: Exception) {
                // A decoder may take the film on and then choke on it (ten-bit films on older chips): the phone's others get their turn.
                // One that worked until now was taken away for another app, so the same one is tried again first.
                if (proved) { others.add(0, name); proved = false } else if (others.isEmpty()) throw e
                try { codec.release() } catch (_: Throwable) {}
                prev = -1; next = -1; prevUs = -1; nextUs = -1; eosIn = false; eosOut = false; fed = false; back.clear(); backTo = -1
                codec = start()
                x.seekTo(us, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
            }
        }
    }

    private fun find(us: Long): Map<String, Any?> {
        if (backTo >= 0 && us <= backTo) back.floorEntry(us)?.let { return pack(it.value) }
        val backward = prev >= 0 && us < prevUs
        // A film just opened stands at its start; whatever lies far in is jumped to, not decoded up to.
        val cold = prev < 0 && next < 0 && us > 1_500_000
        if (cold || backward || (nextUs in 0 until us - 1_500_000)) {
            // Emptied before it was given anything, a codec would forget how the film is written down.
            drop(); if (fed) codec.flush(); back.clear(); eosIn = false; eosOut = false
            x.seekTo(us, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
        }
        val bytes = if (w > 0) w.toLong() * h * 4 else 4_000_000L
        val window = if (backward) min(1_500_000L, max(2L, 72_000_000L / bytes) * 33_000L) else 0
        backTo = if (backward) us else -1
        if (!backward) back.clear()
        patience.moved()
        while (!(next >= 0 && nextUs > us) && !eosOut) {
            patience.tick()
            if (next >= 0) {
                if (prev >= 0) codec.releaseOutputBuffer(prev, false)
                prev = next; prevUs = nextUs; next = -1; nextUs = -1
                if (backward && prevUs >= us - window) back[prevUs] = convert(prev)
            }
            step()
        }
        if (eosOut && next >= 0 && nextUs <= us) { if (prev >= 0) codec.releaseOutputBuffer(prev, false); prev = next; prevUs = nextUs; next = -1; nextUs = -1 }
        val pickUs = if (prev >= 0) prevUs else nextUs
        val pick = if (prev >= 0) prev else next
        if (pick < 0) { last?.let { return pack(it) }; error("Không đọc được khung hình") }
        if (pickUs == lastUs && last != null) return pack(last!!)
        val out = back[pickUs] ?: convert(pick)
        last = out; lastUs = pickUs
        return pack(out)
    }

    private fun pack(b: ByteArray) = mapOf("w" to w, "h" to h, "rgba" to b)

    private val patience = Patience("Bộ đọc phim đứng yên")
    private fun step() {
        if (!eosIn) {
            val i = codec.dequeueInputBuffer(2000)
            if (i >= 0) {
                val n = x.readSampleData(codec.getInputBuffer(i)!!, 0)
                if (n < 0) { codec.queueInputBuffer(i, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM); eosIn = true }
                else { codec.queueInputBuffer(i, 0, n, x.sampleTime, 0); x.advance() }
                patience.moved(); fed = true
            }
        }
        val o = codec.dequeueOutputBuffer(info, 4000)
        if (o < 0) return
        patience.moved()
        if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) eosOut = true
        if (info.size == 0) { codec.releaseOutputBuffer(o, false); return }
        next = o; nextUs = info.presentationTimeUs
    }

    private var ya = ByteArray(0); private var ua = ByteArray(0); private var va = ByteArray(0)
    private fun grab(b: ByteBuffer, old: ByteArray): ByteArray { b.rewind(); val a = if (old.size >= b.remaining()) old else ByteArray(b.remaining()); b.get(a, 0, b.remaining()); return a }

    private fun convert(index: Int): ByteArray {
        val im: Image = codec.getOutputImage(index) ?: error("Máy không cho đọc khung hình")
        val c = im.cropRect; val sw = c.width(); val sh = c.height()
        val k = min(1.0, side.toDouble() / max(sw, sh))
        val dw = max(2, (sw * k / 2).roundToInt() * 2); val dh = max(2, (sh * k / 2).roundToInt() * 2)
        val turned = turn % 180 != 0
        w = if (turned) dh else dw; h = if (turned) dw else dh
        val p = im.planes
        ya = grab(p[0].buffer, ya); ua = grab(p[1].buffer, ua); va = grab(p[2].buffer, va)
        val ys = p[0].rowStride; val yp = p[0].pixelStride; val us = p[1].rowStride; val up = p[1].pixelStride; val vs = p[2].rowStride; val vp = p[2].pixelStride
        // Ten-bit films come in two bytes a sample, the low one first; the high one is the eight-bit picture.
        val hi = if (Build.VERSION.SDK_INT >= 31 && im.format == ImageFormat.YCBCR_P010) 1 else 0
        im.close()
        val out = ByteArray(w * h * 4)
        // The decoder has the last word on how its colours are written down; some cameras use the full 0 to 255.
        val f = codec.getOutputFormat(index)
        val full = f.containsKey(MediaFormat.KEY_COLOR_RANGE) && f.getInteger(MediaFormat.KEY_COLOR_RANGE) == MediaFormat.COLOR_RANGE_FULL
        val black = if (full) 0 else 16; val gain = if (full) 1024 else 1192
        val rv = if (full) (if (hd) 1613 else 1436) else if (hd) 1836 else 1634
        val gu = if (full) (if (hd) 192 else 352) else if (hd) 218 else 401
        val gv = if (full) (if (hd) 479 else 731) else if (hd) 546 else 832
        val bu = if (full) (if (hd) 1900 else 1815) else if (hd) 2163 else 2066
        val xs = IntArray(dw) { c.left + ((it + .5) * sw / dw).toInt().coerceAtMost(sw - 1) }
        val fine = sw >= dw * 2 // average four luma samples when shrinking a lot
        bands(dh) { yy ->
            val sy = c.top + ((yy + .5) * sh / dh).toInt().coerceAtMost(sh - 1)
            val yr = sy * ys + hi; val ur = (sy shr 1) * us + hi; val vr = (sy shr 1) * vs + hi
            val yr2 = if (sy + 1 < c.bottom) yr + ys else yr
            var o: Int; val inc: Int
            when (turn) {
                90 -> { o = (dh - 1 - yy) * 4; inc = w * 4 }
                180 -> { o = ((dh - 1 - yy) * w + w - 1) * 4; inc = -4 }
                270 -> { o = ((h - 1) * w + yy) * 4; inc = -w * 4 }
                else -> { o = yy * w * 4; inc = 4 }
            }
            for (xx in 0 until dw) {
                val sx = xs[xx]
                var y0 = ya[yr + sx * yp].toInt() and 255
                if (fine) { val s2 = min(sx + 1, c.right - 1); y0 = (y0 + (ya[yr + s2 * yp].toInt() and 255) + (ya[yr2 + sx * yp].toInt() and 255) + (ya[yr2 + s2 * yp].toInt() and 255) + 2) shr 2 }
                val y = (y0 - black) * gain
                val u = (ua[ur + (sx shr 1) * up].toInt() and 255) - 128
                val v = (va[vr + (sx shr 1) * vp].toInt() and 255) - 128
                val r = (y + rv * v + 512) shr 10; val g = (y - gu * u - gv * v + 512) shr 10; val b = (y + bu * u + 512) shr 10
                out[o] = (if (r < 0) 0 else if (r > 255) 255 else r).toByte()
                out[o + 1] = (if (g < 0) 0 else if (g > 255) 255 else g).toByte()
                out[o + 2] = (if (b < 0) 0 else if (b > 255) 255 else b).toByte()
                out[o + 3] = -1
                o += inc
            }
        }
        return out
    }

    @Synchronized fun close() {
        if (closed) return
        closed = true
        try { drop(); codec.stop() } catch (_: Throwable) {}
        codec.release(); x.release(); back.clear(); last = null
    }
}

/** Gives up on a codec that neither takes nor gives anything for 15 seconds. Time the app itself stood still, frozen behind others, does not count. */
private class Patience(private val what: String) {
    private var at = SystemClock.uptimeMillis(); private var spent = 0L
    fun moved() { at = SystemClock.uptimeMillis(); spent = 0 }
    fun tick() { val now = SystemClock.uptimeMillis(); spent += min(100L, now - at); at = now; check(spent < 15_000L) { what } }
}

private val hands = Runtime.getRuntime().availableProcessors().coerceIn(1, 4)
private val crew = java.util.concurrent.Executors.newFixedThreadPool(hands) { r -> Thread(r, "hien.rows").apply { isDaemon = true } }

/** Runs [row] for every row of a picture, a stretch per core. Rows must not depend on each other. */
private inline fun bands(rows: Int, crossinline row: (Int) -> Unit) {
    val jobs = (0 until hands).map { k -> crew.submit { for (y in rows * k / hands until rows * (k + 1) / hands) row(y) } }
    jobs.forEach { it.get() }
}

class Encoder(private val path: String, private val w: Int, private val h: Int, private val fps: Int, rate: Int, pcm: String?) {
    private val codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
    private val muxer = MediaMuxer(path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
    private val info = MediaCodec.BufferInfo()
    private var track = -1; private var soundTrack = -1; private var n = 0L; private var done = false; private var muxing = false
    private var soundFormat: MediaFormat? = null
    private val sound = ArrayDeque<Triple<ByteArray, Long, Int>>()
    private val yb = ByteArray(w * h); private val cu = ByteArray(w * h / 4); private val cv = ByteArray(w * h / 4)

    init {
        try {
            val f = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, w, h)
            f.setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible)
            f.setInteger(MediaFormat.KEY_BIT_RATE, rate); f.setInteger(MediaFormat.KEY_FRAME_RATE, fps); f.setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
            f.setInteger(MediaFormat.KEY_COLOR_STANDARD, MediaFormat.COLOR_STANDARD_BT709); f.setInteger(MediaFormat.KEY_COLOR_RANGE, MediaFormat.COLOR_RANGE_LIMITED)
            f.setInteger(MediaFormat.KEY_COLOR_TRANSFER, MediaFormat.COLOR_TRANSFER_SDR_VIDEO)
            codec.configure(f, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE); codec.start()
            if (pcm != null) encodeSound(pcm)
        } catch (e: Throwable) { release(); File(path).delete(); throw e }
    }

    private fun encodeSound(pcm: String) {
        val c = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
        try {
            val f = MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, 44100, 2)
            f.setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC); f.setInteger(MediaFormat.KEY_BIT_RATE, 160_000)
            c.configure(f, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE); c.start()
            val bi = MediaCodec.BufferInfo(); var pos = 0L; var eos = false
            RandomAccessFile(pcm, "r").channel.use { ch ->
                while (true) {
                    if (!eos) {
                        val i = c.dequeueInputBuffer(5000)
                        if (i >= 0) {
                            val b = c.getInputBuffer(i)!!; b.clear(); b.limit(b.capacity() / 4 * 4)
                            var got = 0
                            while (b.hasRemaining()) { val r = ch.read(b); if (r < 0) break; got += r }
                            got = got / 4 * 4
                            eos = got == 0
                            c.queueInputBuffer(i, 0, got, pos / 4 * 1_000_000 / 44100, if (eos) MediaCodec.BUFFER_FLAG_END_OF_STREAM else 0)
                            pos += got
                        }
                    }
                    val o = c.dequeueOutputBuffer(bi, 5000)
                    if (o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) soundFormat = c.outputFormat
                    if (o < 0) continue
                    if (bi.size > 0 && bi.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0) {
                        val a = ByteArray(bi.size); val b = c.getOutputBuffer(o)!!; b.position(bi.offset); b.get(a)
                        sound.add(Triple(a, bi.presentationTimeUs, bi.flags and MediaCodec.BUFFER_FLAG_KEY_FRAME))
                    }
                    c.releaseOutputBuffer(o, false)
                    if (bi.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
                }
            }
        } finally { try { c.stop() } catch (_: Throwable) {}; c.release() }
    }

    @Synchronized fun push(rgba: ByteArray) {
        check(!done) { "Đã dừng" }
        require(rgba.size >= w * h * 4) { "Khung hình sai cỡ" }
        val i = room()
        toYuv(rgba)
        // Encoders that pad rows or height need more than w * h * 3 / 2; asking for the image ends the buffer's life, so measure first.
        val size = codec.getInputBuffer(i)?.capacity() ?: 0
        val im = codec.getInputImage(i) ?: error("Bộ mã hóa không nhận ảnh")
        put(im.planes[0], yb, w, h); put(im.planes[1], cu, w / 2, h / 2); put(im.planes[2], cv, w / 2, h / 2)
        codec.queueInputBuffer(i, 0, maxOf(size, w * h * 3 / 2), n * 1_000_000 / fps, 0)
        n++
        drain(false)
    }

    /** Waits for the encoder to take another frame. */
    private fun room(): Int {
        val patience = Patience("Bộ mã hóa đứng yên")
        while (true) {
            val i = codec.dequeueInputBuffer(10_000)
            if (i >= 0) return i
            patience.tick()
            drain(false)
        }
    }

    private fun toYuv(s: ByteArray) {
        bands(h) { y ->
            var o = y * w * 4; val row = y * w
            for (x in 0 until w) {
                val r = s[o].toInt() and 255; val g = s[o + 1].toInt() and 255; val b = s[o + 2].toInt() and 255
                yb[row + x] = (16 + ((187 * r + 629 * g + 63 * b + 512) shr 10)).toByte()
                o += 4
            }
        }
        val st = w * 4
        bands(h / 2) { y -> for (x in 0 until w / 2) {
            val o = y * 2 * st + x * 8
            fun q(k: Int) = ((s[o + k].toInt() and 255) + (s[o + 4 + k].toInt() and 255) + (s[o + st + k].toInt() and 255) + (s[o + st + 4 + k].toInt() and 255) + 2) shr 2
            val r = q(0); val g = q(1); val b = q(2); val d = y * (w / 2) + x
            cu[d] = (128 + ((-103 * r - 347 * g + 450 * b + 512) shr 10)).toByte()
            cv[d] = (128 + ((450 * r - 409 * g - 41 * b + 512) shr 10)).toByte()
        } }
    }

    private fun put(p: Image.Plane, src: ByteArray, w: Int, h: Int) {
        val b = p.buffer; val rs = p.rowStride; val ps = p.pixelStride
        for (y in 0 until h) {
            if (ps == 1) { b.position(y * rs); b.put(src, y * w, w) }
            else { var o = y * rs; val r = y * w; for (x in 0 until w) { b.put(o, src[r + x]); o += ps } }
        }
    }

    private fun drain(end: Boolean) {
        val patience = Patience("Bộ mã hóa đứng yên")
        while (true) {
            val o = codec.dequeueOutputBuffer(info, if (end) 10_000 else 0)
            if (o == MediaCodec.INFO_TRY_AGAIN_LATER) {
                if (!end) return
                patience.tick()
                continue
            }
            patience.moved()
            if (o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                track = muxer.addTrack(codec.outputFormat)
                soundFormat?.let { soundTrack = muxer.addTrack(it) }
                muxer.start(); muxing = true
                continue
            }
            if (o < 0) continue
            if (info.size > 0 && info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0) {
                flushSound(info.presentationTimeUs)
                val b = codec.getOutputBuffer(o)!!; b.position(info.offset); b.limit(info.offset + info.size)
                muxer.writeSampleData(track, b, info)
            }
            codec.releaseOutputBuffer(o, false)
            if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return
        }
    }

    private fun flushSound(until: Long) {
        if (soundTrack < 0) return
        val bi = MediaCodec.BufferInfo()
        while (sound.isNotEmpty() && sound.first().second <= until) {
            val (a, t, fl) = sound.removeFirst()
            bi.set(0, a.size, t, fl)
            muxer.writeSampleData(soundTrack, ByteBuffer.wrap(a), bi)
        }
    }

    @Synchronized fun finish() {
        if (done) return
        try {
            val i = room()
            codec.queueInputBuffer(i, 0, 0, n * 1_000_000 / fps, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
            drain(true)
            flushSound(Long.MAX_VALUE)
            // Writing the table of contents can fail on a full phone, and a film without it does not play.
            if (muxing) { muxing = false; muxer.stop() }
        } catch (e: Throwable) { release(); File(path).delete(); throw e }
        release()
    }

    @Synchronized fun cancel() { if (!done) { release(); File(path).delete() } }

    private fun release() {
        done = true
        try { codec.stop() } catch (_: Throwable) {}
        codec.release()
        try { if (muxing) muxer.stop() } catch (_: Throwable) {}
        muxer.release()
    }
}

package app.hienlab.hien

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.graphics.PointF
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraMetadata
import android.hardware.camera2.CaptureRequest
import android.media.FaceDetector
import android.util.Size
import androidx.annotation.OptIn
import androidx.camera.camera2.interop.Camera2CameraControl
import androidx.camera.camera2.interop.Camera2CameraInfo
import androidx.camera.camera2.interop.CaptureRequestOptions
import androidx.camera.camera2.interop.ExperimentalCamera2Interop
import androidx.camera.core.Camera
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.core.resolutionselector.AspectRatioStrategy
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.core.content.ContextCompat
import androidx.lifecycle.LifecycleOwner
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * What the camera plugin does not offer: ISO, shutter time and faces. CameraX has one provider per process,
 * so asking it for the camera the plugin opened gives that very camera.
 */
@OptIn(ExperimentalCamera2Interop::class)
class Lens(private val owner: MainActivity, private val channel: MethodChannel) : MethodChannel.MethodCallHandler {
    private val work = Executors.newSingleThreadExecutor()
    private var eye: ImageAnalysis? = null
    private var lastLook = 0L
    private var seen = 0
    private var gone = false

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        // A photo from disk instead of the finder, so the search can be checked without a person in front of the lens.
        if (call.method == "spot") {
            val file = call.argument<String>("file")
            work.execute { val l = runCatching { spot(BitmapFactory.decodeFile(file)!!, 0, false) }.getOrNull(); owner.runOnUiThread { result.success(l) } }
            return
        }
        val id: String? = call.argument("id")
        val ready = ProcessCameraProvider.getInstance(owner)
        ready.addListener({
            if (gone) return@addListener
            try {
                val p = ready.get()
                when (call.method) {
                    "range" -> result.success(range(open(p, id!!)))
                    "manual" -> { manual(open(p, id!!), call.argument("iso"), call.argument<Number>("ns")?.toLong()); result.success(null) }
                    "faces" -> { if (call.argument<Boolean>("on") == true) look(p, id!!, call.argument<Boolean>("wide") == true) else blink(p); result.success(true) }
                    else -> result.notImplemented()
                }
            } catch (e: Throwable) { result.error("lens", e.message ?: e.javaClass.simpleName, null) }
        }, ContextCompat.getMainExecutor(owner))
    }

    private fun selector(id: String) = CameraSelector.Builder().addCameraFilter { all -> all.filter { Camera2CameraInfo.from(it).cameraId == id } }.build()

    /** Binding nothing returns the camera as it is already bound. */
    private fun open(p: ProcessCameraProvider, id: String): Camera = p.bindToLifecycle(owner as LifecycleOwner, selector(id))

    private fun range(c: Camera): List<Long>? {
        val i = Camera2CameraInfo.from(c.cameraInfo)
        val can = i.getCameraCharacteristic(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES) ?: return null
        if (CameraMetadata.REQUEST_AVAILABLE_CAPABILITIES_MANUAL_SENSOR !in can) return null
        val iso = i.getCameraCharacteristic(CameraCharacteristics.SENSOR_INFO_SENSITIVITY_RANGE) ?: return null
        val ns = i.getCameraCharacteristic(CameraCharacteristics.SENSOR_INFO_EXPOSURE_TIME_RANGE) ?: return null
        return listOf(iso.lower.toLong(), iso.upper.toLong(), ns.lower, ns.upper)
    }

    private fun manual(c: Camera, iso: Int?, ns: Long?) {
        val control = Camera2CameraControl.from(c.cameraControl)
        if (iso == null || ns == null) { control.setCaptureRequestOptions(CaptureRequestOptions.Builder().build()); return }
        control.addCaptureRequestOptions(CaptureRequestOptions.Builder()
            .setCaptureRequestOption(CaptureRequest.CONTROL_AE_MODE, CameraMetadata.CONTROL_AE_MODE_OFF)
            .setCaptureRequestOption(CaptureRequest.SENSOR_SENSITIVITY, iso)
            .setCaptureRequestOption(CaptureRequest.SENSOR_EXPOSURE_TIME, ns)
            .setCaptureRequestOption(CaptureRequest.SENSOR_FRAME_DURATION, maxOf(ns, 33_333_333L))
            .build())
    }

    private fun look(p: ProcessCameraProvider, id: String, wide: Boolean) {
        blink(p)
        val front = Camera2CameraInfo.from(open(p, id).cameraInfo).getCameraCharacteristic(CameraCharacteristics.LENS_FACING) == CameraMetadata.LENS_FACING_FRONT
        val e = ImageAnalysis.Builder()
            .setResolutionSelector(ResolutionSelector.Builder()
                .setAspectRatioStrategy(if (wide) AspectRatioStrategy.RATIO_16_9_FALLBACK_AUTO_STRATEGY else AspectRatioStrategy.RATIO_4_3_FALLBACK_AUTO_STRATEGY)
                .setResolutionStrategy(ResolutionStrategy(Size(640, if (wide) 360 else 480), ResolutionStrategy.FALLBACK_RULE_CLOSEST_HIGHER_THEN_LOWER)).build())
            .setOutputImageFormat(ImageAnalysis.OUTPUT_IMAGE_FORMAT_RGBA_8888)
            .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST).build()
        e.setAnalyzer(work) { it.use { frame -> try { find(frame, front, e) } catch (_: Throwable) {} } }
        p.bindToLifecycle(owner as LifecycleOwner, selector(id), e)
        eye = e
    }

    private fun blink(p: ProcessCameraProvider) {
        eye?.let { it.clearAnalyzer(); p.unbind(it) }
        eye = null
        tell(emptyList())
    }

    /** Four looks a second is plenty for a focus frame and leaves the phone cool. Nothing is kept. */
    private fun find(f: ImageProxy, front: Boolean, by: ImageAnalysis) {
        val now = System.currentTimeMillis()
        if (now - lastLook < 250) return
        lastLook = now
        val out = spot(f.toBitmap(), f.imageInfo.rotationDegrees, front)
        owner.runOnUiThread { if (eye === by) tell(out) }
    }

    /** Middle, width and height of every face, as parts of the upright picture. */
    private fun spot(raw: Bitmap, turn: Int, front: Boolean): List<Double> = spot(raw, turn, front, 320).ifEmpty { spot(raw, turn, front, 480) } // A head half turned away only shows in the larger one.

    private fun spot(raw: Bitmap, turn: Int, front: Boolean, side: Int): List<Double> {
        val k = side.toFloat() / maxOf(raw.width, raw.height)
        val turned = Bitmap.createBitmap(raw, 0, 0, raw.width, raw.height, Matrix().apply { postScale(k, k); postRotate(turn.toFloat()) }, true)
        // The detector wants an even width and 16-bit colour.
        val b = Bitmap.createBitmap(turned, 0, 0, turned.width and 1.inv(), turned.height).copy(Bitmap.Config.RGB_565, false)
        val got = arrayOfNulls<FaceDetector.Face>(5)
        val n = FaceDetector(b.width, b.height, got.size).findFaces(b, got)
        val mid = PointF()
        return got.take(n).filterNotNull().filter { it.confidence() > .45f }.flatMap {
            it.getMidPoint(mid)
            val d = it.eyesDistance()
            val x = mid.x / b.width
            listOf((if (front) 1 - x else x).toDouble(), ((mid.y + d * .45f) / b.height).toDouble(), (d * 2.5f / b.width).toDouble(), (d * 3.1f / b.height).toDouble())
        }
    }

    private fun tell(faces: List<Double>) {
        if (faces.isEmpty() && seen == 0) return
        seen = faces.size
        channel.invokeMethod("faces", faces)
    }

    fun dispose() { gone = true; channel.setMethodCallHandler(null); eye?.clearAnalyzer(); eye = null; work.shutdown() }
}

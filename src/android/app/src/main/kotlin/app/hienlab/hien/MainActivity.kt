package app.hienlab.hien

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.location.Location
import android.location.LocationManager
import android.media.ExifInterface
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import android.provider.Settings
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import androidx.core.graphics.drawable.toBitmap
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.text.ParsePosition
import java.text.SimpleDateFormat
import java.util.Locale
import java.util.TimeZone
import kotlin.concurrent.thread

class MainActivity : FlutterActivity() {
    private var reel: Reel? = null
    private var phone: MethodChannel? = null
    private var lens: Lens? = null
    private var arrived: Intent? = null
    private var waiting: Pair<MethodChannel.Result, (MethodChannel.Result) -> Unit>? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val m = flutterEngine.dartExecutor.binaryMessenger
        reel = Reel().also { MethodChannel(m, "hien/reel").setMethodCallHandler(it) }
        MethodChannel(m, "hien/lens").let { c -> lens = Lens(this, c).also { c.setMethodCallHandler(it) } }
        phone = MethodChannel(m, "hien/phone").also { it.setMethodCallHandler { call, result ->
            when (call.method) {
                "arrival" -> { val i = arrived; arrived = null; if (i == null) result.success(null) else unpack(i, result) }
                "store" -> result.success(store())
                "version" -> result.success(packageManager.getPackageInfo(packageName, 0).versionName)
                "settings" -> { startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))); result.success(null) }
                "taken" -> { val path: String = call.argument("path")!!; thread { val t = try { taken(path) } catch (_: Exception) { null }; runOnUiThread { result.success(t) } } }
                "networks" -> { val want: List<String> = call.argument("of")!!; val mime: String = call.argument("mime")!!; val many: Boolean = call.argument("many")!!; thread { val r = networks(want, mime, many); runOnUiThread { result.success(r) } } }
                "send" -> result.success(send(call.argument("to")!!, call.argument("files")!!, call.argument("mime")!!, call.argument("text")!!))
                "work" -> work(call.argument("title")!!, call.argument("done"), result)
                "rest" -> { Darkroom.stop(this); result.success(null) }
                "where" -> ask(Manifest.permission.ACCESS_COARSE_LOCATION, result) { where(it) }
                else -> result.notImplemented()
            }
        } }
    }

    /** Without [done] a long job begins; with it, the notice moves on. */
    private fun work(title: String, done: Int?, result: MethodChannel.Result) {
        if (done != null) { Darkroom.step(this, title, done); return result.success(true) }
        val asked = getPreferences(MODE_PRIVATE)
        // Asked once. Without it the video is made all the same, only the notice stays hidden.
        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED && !asked.getBoolean("notice", false)) {
            asked.edit().putBoolean("notice", true).apply()
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 72)
        }
        result.success(Darkroom.start(this, title))
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        // A recreated activity still carries the intent it was first opened with.
        if (savedInstanceState == null && intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY == 0) arrived = intent
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.action == Intent.ACTION_MAIN) return // Only the icon: a picture still waiting to be taken in must not be forgotten.
        arrived = intent
        phone?.invokeMethod("arrived", null)
    }

    /** Says why the app was opened. Shared files are copied in, since the permission to read them ends with this intent. */
    private fun unpack(i: Intent, result: MethodChannel.Result) {
        val data = i.data
        when {
            i.action == "android.media.action.STILL_IMAGE_CAMERA" -> result.success(mapOf("what" to "camera"))
            data?.scheme == "hien" -> result.success(if (data.host == "go") mapOf("what" to data.lastPathSegment) else null)
            i.action == Intent.ACTION_SEND || i.action == Intent.ACTION_SEND_MULTIPLE || i.action == Intent.ACTION_EDIT -> {
                @Suppress("DEPRECATION")
                val all = when (i.action) {
                    Intent.ACTION_EDIT -> listOfNotNull(data)
                    Intent.ACTION_SEND -> listOfNotNull(i.getParcelableExtra<Uri>(Intent.EXTRA_STREAM))
                    else -> i.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM) ?: listOf()
                }
                thread {
                    // Only what a provider hands over: a file path from another app could point into our own folder,
                    // and so could our own provider, also when written with a user number in front (0@…).
                    val files = all.filter { it.scheme == "content" && it.authority?.substringAfterLast('@')?.startsWith(packageName) != true }.take(50).mapIndexedNotNull { n, u -> copy(u, n) }
                    runOnUiThread { result.success(mapOf("what" to "files", "files" to files, "sent" to all.size)) }
                }
            }
            else -> result.success(null)
        }
    }

    private fun copy(u: Uri, n: Int): String? = try {
        val name = contentResolver.query(u, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { if (it.moveToFirst()) it.getString(0) else null }
        val ext = (name?.substringAfterLast('.', "")?.takeIf { it.length in 2..5 && it.all(Char::isLetterOrDigit) }
            ?: MimeTypeMap.getSingleton().getExtensionFromMimeType(contentResolver.getType(u)) ?: "jpg").lowercase()
        val f = File(File(cacheDir, "arrivals").apply { mkdirs() }, "${System.nanoTime()}_$n.$ext")
        contentResolver.openInputStream(u)!!.use { src -> f.outputStream().use(src::copyTo) }
        f.path
    } catch (_: Exception) { null }

    private fun store(): Boolean {
        for (u in listOf("market://details?id=$packageName", "https://play.google.com/store/apps/details?id=$packageName")) {
            try { startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(u))); return true } catch (_: ActivityNotFoundException) {}
        }
        return false
    }

    private fun ask(permission: String, result: MethodChannel.Result, then: (MethodChannel.Result) -> Unit) {
        if (checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED) { answer(result, then); return }
        waiting?.first?.error("busy", "Đang chờ một quyền khác", null)
        waiting = result to then
        requestPermissions(arrayOf(permission), 71)
    }

    private fun answer(result: MethodChannel.Result, then: (MethodChannel.Result) -> Unit) =
        try { then(result) } catch (e: Exception) { result.error("phone", e.message, null) }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, grants: IntArray) {
        super.onRequestPermissionsResult(code, permissions, grants)
        if (code != 71) return
        val (r, then) = waiting ?: return
        waiting = null
        if (grants.firstOrNull() == PackageManager.PERMISSION_GRANTED) answer(r, then) else r.error("denied", "Chưa được cấp quyền", null)
    }

    /** A place from yesterday is a wrong place: what the phone remembers counts for ten minutes, after that it looks again. */
    private fun where(result: MethodChannel.Result) {
        val lm = getSystemService(LOCATION_SERVICE) as LocationManager
        var waits = true
        fun say(l: Location?) { if (waits) { waits = false; result.success(l?.let { listOf(it.latitude, it.longitude) }) } }
        val known = lm.getProviders(true).mapNotNull { try { lm.getLastKnownLocation(it) } catch (_: SecurityException) { null } }.maxByOrNull { it.time }
        if (known != null && System.currentTimeMillis() - known.time < 600_000) return say(known)
        val by = listOf(LocationManager.NETWORK_PROVIDER, LocationManager.GPS_PROVIDER).firstOrNull { it in lm.getProviders(true) }
        if (by == null || Build.VERSION.SDK_INT < 30) return say(null)
        val stop = CancellationSignal()
        Handler(Looper.getMainLooper()).postDelayed({ stop.cancel(); say(null) }, 15_000) // A cancelled search never answers by itself.
        try { lm.getCurrentLocation(by, stop, mainExecutor) { say(it) } } catch (_: SecurityException) { say(null) }
    }

    /** When a picture or film was made, as written inside it. */
    private fun taken(path: String): Long? {
        fun read(s: String?, form: String, zone: TimeZone) = s?.let { SimpleDateFormat(form, Locale.US).apply { timeZone = zone }.parse(it, ParsePosition(0))?.time }
        if (path.substringAfterLast('.') in listOf("mp4", "mov", "m4v", "3gp", "3g2", "mkv", "webm")) {
            val m = MediaMetadataRetriever()
            try { m.setDataSource(path); return read(m.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DATE), "yyyyMMdd'T'HHmmss", TimeZone.getTimeZone("UTC")) } finally { m.release() }
        }
        val e = ExifInterface(path)
        return read(e.getAttribute(ExifInterface.TAG_DATETIME_ORIGINAL) ?: e.getAttribute(ExifInterface.TAG_DATETIME), "yyyy:MM:dd HH:mm:ss", TimeZone.getDefault())
    }

    /** Icons of those of [want] that are installed and take this kind of file. */
    private fun networks(want: List<String>, mime: String, many: Boolean): Map<String, ByteArray> = want.mapNotNull { p ->
        // Photos and films together: a filter for either would match */*, so ask for both.
        val takes = (if (mime == "*/*") listOf("image/jpeg", "video/mp4") else listOf(mime)).all {
            packageManager.queryIntentActivities(Intent(if (many) Intent.ACTION_SEND_MULTIPLE else Intent.ACTION_SEND).setPackage(p).setType(it), 0).isNotEmpty()
        }
        if (!takes) null else try {
            val icon = packageManager.getApplicationIcon(p).toBitmap(144, 144)
            p to ByteArrayOutputStream().also { icon.compress(Bitmap.CompressFormat.PNG, 100, it) }.toByteArray()
        } catch (_: PackageManager.NameNotFoundException) { null }
    }.toMap()

    /** Opens one app's own "new post" screen with the files attached. */
    private fun send(to: String, files: List<String>, mime: String, text: String): Boolean {
        val uris = ArrayList(files.map { FileProvider.getUriForFile(this, "$packageName.prints", File(it)) })
        val i = Intent(if (uris.size == 1) Intent.ACTION_SEND else Intent.ACTION_SEND_MULTIPLE).setPackage(to).setType(mime).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK) // In its own task: coming back here must not close a post half written.
        if (uris.size == 1) i.putExtra(Intent.EXTRA_STREAM, uris[0]) else i.putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
        if (text.isNotEmpty()) i.putExtra(Intent.EXTRA_TEXT, text)
        i.clipData = ClipData.newRawUri("", uris[0]).also { c -> uris.drop(1).forEach { c.addItem(ClipData.Item(it)) } }
        return try { startActivity(i); true } catch (_: ActivityNotFoundException) { false } catch (_: SecurityException) { false }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        lens?.dispose(); lens = null; Darkroom.stop(this)
        reel?.dispose(); reel = null; phone = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}

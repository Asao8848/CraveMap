package com.linwan.food_map

import android.app.Activity
import android.content.ContentResolver
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.BufferedInputStream
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.atomic.AtomicBoolean

/**
 * 席帖的原生存图与分享桥：只接应用自己生成的 PNG。
 * 存图走 MediaStore（Android 10+），不申请存储权限；分享只用 FileProvider 暴露分享目录里这一张。
 * 同一时刻只做一件事，主线程只回一次；失败不把半成品当成功。
 */
class XatieBridge(
    private val activity: Activity,
    messenger: BinaryMessenger,
    cacheDir: File,
) : MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(messenger, CHANNEL)
    private val executor = Executors.newSingleThreadExecutor()
    private val busy = AtomicBoolean(false)
    private val cacheRoot: File = cacheDir

    @Volatile
    private var disposed = false
    private var pendingShare: MethodChannel.Result? = null

    init {
        channel.setMethodCallHandler(this)
    }

    fun dispose() {
        disposed = true
        channel.setMethodCallHandler(null)
        pendingShare = null
        busy.set(false)
        executor.shutdownNow()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (disposed) {
            result.error("unavailable", "席帖通道不可用", null)
            return
        }
        when (call.method) {
            "saveImage" -> saveImage(call, result)
            "shareImage" -> shareImage(call, result)
            else -> result.error("unknown_method", "未知操作", null)
        }
    }

    private fun saveImage(call: MethodCall, result: MethodChannel.Result) {
        val displayName = call.argument<String>("displayName")
        if (displayName == null || !DISPLAY_NAME_PATTERN.matches(displayName)) {
            result.error("bad_args", "文件名不对", null)
            return
        }
        val file = validatedPng(call.argument<String>("path"), SAVE_DIR, false)
        if (file == null) {
            result.error("bad_args", "待存的图片不对", null)
            return
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            result.error("unsupported", "当前系统版本不支持直接存图", null)
            return
        }
        if (!busy.compareAndSet(false, true)) {
            result.error("busy", "上一个操作还没做完", null)
            return
        }
        try {
            executor.execute {
                val saved = try {
                    writeToGallery(file, displayName)
                    true
                } catch (_: Exception) {
                    false
                }
                activity.runOnUiThread {
                    busy.set(false)
                    if (disposed) return@runOnUiThread
                    if (saved) {
                        result.success(mapOf("displayName" to displayName))
                    } else {
                        result.error("write_failed", "没能存进相册", null)
                    }
                }
            }
        } catch (_: RejectedExecutionException) {
            busy.set(false)
            result.error("unavailable", "席帖通道不可用", null)
        }
    }

    private fun shareImage(call: MethodCall, result: MethodChannel.Result) {
        val file = validatedPng(call.argument<String>("path"), SHARE_DIR, true)
        if (file == null) {
            result.error("bad_args", "要分享的图片不对", null)
            return
        }
        if (!busy.compareAndSet(false, true)) {
            result.error("busy", "上一个操作还没做完", null)
            return
        }
        try {
            val uri = FileProvider.getUriForFile(
                activity,
                activity.packageName + ".xatie.fileprovider",
                file,
            )
            val send = Intent(Intent.ACTION_SEND).apply {
                type = "image/png"
                putExtra(Intent.EXTRA_STREAM, uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            val chooser = Intent.createChooser(send, null).apply {
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            pendingShare = result
            try {
                @Suppress("DEPRECATION")
                activity.startActivityForResult(chooser, REQUEST_SHARE)
            } catch (_: Exception) {
                pendingShare = null
                busy.set(false)
                result.error("share_failed", "系统分享没能打开", null)
            }
        } catch (_: Exception) {
            pendingShare = null
            busy.set(false)
            result.error("share_failed", "系统分享没能打开", null)
        }
    }

    /** 返回 true 表示这个 requestCode 是席帖分享的，结果已由本桥收口。 */
    fun onActivityResult(requestCode: Int, resultCode: Int): Boolean {
        if (requestCode != REQUEST_SHARE) return false
        val result = pendingShare
        pendingShare = null
        busy.set(false)
        if (result != null && !disposed) {
            if (resultCode == Activity.RESULT_OK) {
                result.success("shared")
            } else {
                result.success("cancelled")
            }
        }
        return true
    }

    private fun validatedPng(path: String?, dirName: String, requireDisplayName: Boolean): File? {
        if (path.isNullOrEmpty()) return null
        return try {
            val expectedDir = File(cacheRoot, dirName).canonicalFile
            val file = File(path).canonicalFile
            if (file.parentFile != expectedDir) return null
            if (!file.isFile || file.length() <= 0L) return null
            if (requireDisplayName) {
                if (!DISPLAY_NAME_PATTERN.matches(file.name)) return null
            } else if (!file.name.endsWith(".png")) {
                return null
            }
            if (!XatiePngValidator.isValid(file)) return null
            file
        } catch (_: Exception) {
            null
        }
    }

    private fun writeToGallery(file: File, displayName: String) {
        val resolver = activity.contentResolver
        val values = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, displayName)
            put(MediaStore.Images.Media.MIME_TYPE, "image/png")
            put(
                MediaStore.Images.Media.RELATIVE_PATH,
                Environment.DIRECTORY_PICTURES + "/CraveMap",
            )
            put(MediaStore.Images.Media.IS_PENDING, 1)
        }
        val collection = MediaStore.Images.Media.getContentUri(
            MediaStore.VOLUME_EXTERNAL_PRIMARY,
        )
        var uri: Uri? = null
        try {
            uri = resolver.insert(collection, values) ?: throw IOException("insert failed")
            val out = resolver.openOutputStream(uri) ?: throw IOException("open failed")
            out.use { dst ->
                file.inputStream().use { src -> src.copyTo(dst) }
            }
            if (!readBackEquals(resolver, uri, file)) {
                throw IOException("read back mismatch")
            }
            val publish = ContentValues().apply {
                put(MediaStore.Images.Media.IS_PENDING, 0)
            }
            if (resolver.update(uri, publish, null, null) <= 0) {
                throw IOException("publish failed")
            }
        } catch (e: Exception) {
            if (uri != null) {
                try {
                    resolver.delete(uri, null, null)
                } catch (_: Exception) {
                    // 清理失败不改写失败结论，下面照样抛错。
                }
            }
            throw IOException("save failed", e)
        }
    }

    private fun readBackEquals(resolver: ContentResolver, uri: Uri, file: File): Boolean {
        val input = resolver.openInputStream(uri) ?: return false
        return input.use { raw ->
            BufferedInputStream(raw).use { remote ->
                file.inputStream().use { local ->
                    val a = ByteArray(8192)
                    val b = ByteArray(8192)
                    while (true) {
                        val ra = readFull(remote, a)
                        val rb = readFull(local, b)
                        if (ra != rb) return false
                        if (ra <= 0) return true
                        for (i in 0 until ra) {
                            if (a[i] != b[i]) return false
                        }
                    }
                    @Suppress("UNREACHABLE_CODE")
                    false
                }
            }
        }
    }

    private fun readFull(input: InputStream, buf: ByteArray): Int {
        var total = 0
        while (total < buf.size) {
            val n = input.read(buf, total, buf.size - total)
            if (n < 0) break
            total += n
        }
        return total
    }

    companion object {
        private const val CHANNEL = "food_map/xatie"
        private const val REQUEST_SHARE = 7403
        private const val SAVE_DIR = "xatie_tmp"
        private const val SHARE_DIR = "xatie_share"
        private val DISPLAY_NAME_PATTERN =
            Regex("""^席帖-[0-9]{8}-[0-9]{6}\.png$""")
    }
}

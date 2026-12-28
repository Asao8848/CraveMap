package com.linwan.food_map

import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.concurrent.Executors

/**
 * 备份包的系统文件面板桥：只做 SAF 的“打开一个 zip”和“存到用户选的位置”。
 * 不申请存储权限、不引第三方依赖、不打印路径或内容。
 * 取消返回 null / false；读写出错返回错误码，绝不把半截文件当成功。
 */
class MainActivity : FlutterActivity() {
    private var pickResult: MethodChannel.Result? = null
    private var saveResult: MethodChannel.Result? = null
    private var pendingSaveSource: File? = null
    private var copying = false
    private val ioExecutor = Executors.newSingleThreadExecutor()
    private var xatieBridge: XatieBridge? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pickBackupFile" -> handlePick(result)
                    "saveBackupFile" -> handleSave(call, result)
                    else -> result.notImplemented()
                }
            }
        xatieBridge = XatieBridge(
            this,
            flutterEngine.dartExecutor.binaryMessenger,
            cacheDir,
        )
    }

    private fun isBusy(): Boolean = copying || pickResult != null || saveResult != null

    private fun handlePick(result: MethodChannel.Result) {
        if (isBusy()) {
            result.error("busy", "上一个操作还没做完", null)
            return
        }
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        pickResult = result
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQUEST_PICK)
        } catch (_: Exception) {
            pickResult = null
            result.error("unavailable", "系统文件选择打不开", null)
        }
    }

    private fun handleSave(call: MethodCall, result: MethodChannel.Result) {
        if (isBusy()) {
            result.error("busy", "上一个操作还没做完", null)
            return
        }
        val sourcePath = call.argument<String>("sourcePath")
        val source = if (sourcePath.isNullOrBlank()) null else File(sourcePath)
        if (source == null || !source.isFile) {
            result.error("bad_args", "要保存的备份包不在", null)
            return
        }
        val suggestedName = sanitizeName(call.argument<String>("suggestedName"))
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "application/zip"
            putExtra(Intent.EXTRA_TITLE, suggestedName)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
        }
        saveResult = result
        pendingSaveSource = source
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQUEST_SAVE)
        } catch (_: Exception) {
            saveResult = null
            pendingSaveSource = null
            result.error("unavailable", "系统保存位置打不开", null)
        }
    }

    private fun sanitizeName(raw: String?): String {
        val trimmed = raw?.trim().orEmpty()
        val base = trimmed.substringAfterLast('/').substringAfterLast('\\')
        return if (base.isBlank()) DEFAULT_BACKUP_NAME else base
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (xatieBridge?.onActivityResult(requestCode, resultCode) == true) return
        when (requestCode) {
            REQUEST_PICK -> {
                val result = pickResult ?: return
                pickResult = null
                val uri = data?.data
                if (resultCode != RESULT_OK || uri == null) {
                    result.success(null)
                    return
                }
                copyPickedToCache(uri, result)
            }
            REQUEST_SAVE -> {
                val result = saveResult ?: return
                val source = pendingSaveSource
                saveResult = null
                pendingSaveSource = null
                val uri = data?.data
                if (resultCode != RESULT_OK || uri == null || source == null) {
                    result.success(false)
                    return
                }
                writeBackupToDocument(source, uri, result)
            }
        }
    }

    /** 把用户选中的 zip 流式复制进应用私有缓存，返回本地路径；旧的临时包先清掉。 */
    private fun copyPickedToCache(uri: Uri, result: MethodChannel.Result) {
        copying = true
        ioExecutor.execute {
            var target: File? = null
            try {
                val dir = File(cacheDir, IMPORT_CACHE_DIR)
                if (!dir.exists() && !dir.mkdirs()) throw IOException("cache dir unavailable")
                dir.listFiles()?.forEach { old ->
                    if (old.isFile && old.name.startsWith(IMPORT_PREFIX)) {
                        old.delete()
                    }
                }
                val file = File(dir, "$IMPORT_PREFIX${System.currentTimeMillis()}_${System.nanoTime()}.zip")
                target = file
                val input = contentResolver.openInputStream(uri) ?: throw IOException("stream unavailable")
                input.use { source ->
                    file.outputStream().use { out -> source.copyTo(out) }
                }
                runOnUiThread {
                    copying = false
                    result.success(file.absolutePath)
                }
            } catch (_: Exception) {
                target?.delete()
                runOnUiThread {
                    copying = false
                    result.error("read_failed", "读取所选文件失败", null)
                }
            }
        }
    }

    /** 把打包好的 zip 写到用户通过系统面板选定的文档；失败时尽量删掉目标里的残件并报错。 */
    private fun writeBackupToDocument(source: File, uri: Uri, result: MethodChannel.Result) {
        copying = true
        ioExecutor.execute {
            try {
                val input = source.inputStream()
                input.use { src ->
                    val out = contentResolver.openOutputStream(uri, "wt")
                        ?: throw IOException("stream unavailable")
                    out.use { dst -> src.copyTo(dst) }
                }
                runOnUiThread {
                    copying = false
                    result.success(true)
                }
            } catch (_: Exception) {
                try {
                    DocumentsContract.deleteDocument(contentResolver, uri)
                } catch (_: Exception) {
                    // 目标删除不了也不谎报成功：下面返回错误。
                }
                runOnUiThread {
                    copying = false
                    result.error("write_failed", "没能保存备份文件", null)
                }
            }
        }
    }

    override fun onDestroy() {
        xatieBridge?.dispose()
        xatieBridge = null
        ioExecutor.shutdownNow()
        super.onDestroy()
    }

    companion object {
        private const val CHANNEL = "food_map/backup_files"
        private const val REQUEST_PICK = 7401
        private const val REQUEST_SAVE = 7402
        private const val IMPORT_CACHE_DIR = "backup_import"
        private const val IMPORT_PREFIX = "picked_"
        private const val DEFAULT_BACKUP_NAME = "馋-备份.zip"
    }
}

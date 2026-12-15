package com.monoheart.progress_manager

import android.content.Context
import android.content.Intent
import android.hardware.display.DisplayManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Display
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "progress_manager/save_file"
    private val saveRequestCode = 4901
    private var pendingResult: MethodChannel.Result? = null
    private var pendingBytes: ByteArray? = null

    private var displayManager: DisplayManager? = null
    private val displayListener = object : DisplayManager.DisplayListener {
        override fun onDisplayAdded(displayId: Int) {}
        override fun onDisplayRemoved(displayId: Int) {}
        override fun onDisplayChanged(displayId: Int) {
            applyHighRefreshRate()
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        applyHighRefreshRate()
        displayManager = (getSystemService(Context.DISPLAY_SERVICE) as? DisplayManager)?.also {
            it.registerDisplayListener(displayListener, Handler(Looper.getMainLooper()))
        }
    }

    override fun onResume() {
        super.onResume()
        // 荣耀 MagicOS / ColorOS / MIUI 等系统从后台切回时可能重置刷新率，恢复时重新申请。
        applyHighRefreshRate()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) {
            applyHighRefreshRate()
        }
    }

    override fun onDestroy() {
        displayManager?.unregisterDisplayListener(displayListener)
        displayManager = null
        super.onDestroy()
    }

    /// 适配荣耀、华为、小米、OPPO/一加、vivo、三星、Pixel 等机型的高刷屏幕（90/120/144Hz）：
    /// 保持当前物理分辨率不变，选择该分辨率下刷新率最高的 Display.Mode，
    /// 并同时设置 preferredDisplayModeId 与 preferredRefreshRate。
    private fun applyHighRefreshRate() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        val currentDisplay = resolveDisplay() ?: return
        val supportedModes = currentDisplay.supportedModes
        if (supportedModes.isNullOrEmpty()) return

        val currentMode = currentDisplay.mode
        val sameResModes = supportedModes.filter {
            it.physicalWidth == currentMode.physicalWidth &&
                it.physicalHeight == currentMode.physicalHeight
        }
        val candidates = if (sameResModes.isNotEmpty()) sameResModes else supportedModes.toList()
        val bestMode = candidates.maxByOrNull { it.refreshRate } ?: return

        val params = window.attributes
        if (params.preferredDisplayModeId != bestMode.modeId ||
            params.preferredRefreshRate != bestMode.refreshRate
        ) {
            params.preferredDisplayModeId = bestMode.modeId
            params.preferredRefreshRate = bestMode.refreshRate
            window.attributes = params
        }
    }

    private fun resolveDisplay(): Display? {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            display?.let { return it }
        }
        val dm = getSystemService(Context.DISPLAY_SERVICE) as? DisplayManager
        dm?.getDisplay(Display.DEFAULT_DISPLAY)?.let { return it }
        @Suppress("DEPRECATION")
        return windowManager.defaultDisplay
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                if (call.method == "saveFile") {
                    val name = call.argument<String>("name")
                    val bytes = call.argument<ByteArray>("bytes")
                    if (name == null || bytes == null) {
                        result.error("bad_args", "name/bytes required", null)
                        return@setMethodCallHandler
                    }
                    pendingResult = result
                    pendingBytes = bytes
                    val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
                        putExtra(Intent.EXTRA_TITLE, name)
                    }
                    startActivityForResult(intent, saveRequestCode)
                } else {
                    result.notImplemented()
                }
            }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != saveRequestCode) return
        val result = pendingResult
        val bytes = pendingBytes
        pendingResult = null
        pendingBytes = null
        if (result == null) return

        val uri = data?.data
        if (resultCode == RESULT_OK && uri != null && bytes != null) {
            try {
                contentResolver.openOutputStream(uri)?.use { it.write(bytes) }
                result.success(uri.toString())
            } catch (e: Exception) {
                result.error("write_failed", e.message, null)
            }
        } else {
            // 用户取消。
            result.success(null)
        }
    }
}

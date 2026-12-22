package com.shawon.xpense

import android.Manifest
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.media.MediaRecorder
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var recorder: MediaRecorder? = null
    private var pendingAction: String? = null
    private var widgetChannel: MethodChannel? = null

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        intent.getStringExtra("widget_action")?.let {
            widgetChannel?.invokeMethod("openAction", it)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        pendingAction = intent?.getStringExtra("widget_action")
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger,
            "com.shawon.xpense/auto_backup").setMethodCallHandler { call, result ->
            when (call.method) {
                "schedule" -> { AutoBackup.schedule(this); result.success(true) }
                "cancel" -> { AutoBackup.cancel(this); result.success(true) }
                "lastBackupMs" -> result.success(AutoBackup.lastBackupMs(this))
                else -> result.notImplemented()
            }
        }
        widgetChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger,
            "com.shawon.xpense/widget")
        widgetChannel!!.setMethodCallHandler { call, result ->
            when (call.method) {
                "initialAction" -> { result.success(pendingAction); pendingAction = null }
                "update" -> {
                    val mgr = AppWidgetManager.getInstance(this)
                    val ids = mgr.getAppWidgetIds(
                        ComponentName(this, MoneiWidgetProvider::class.java))
                    MoneiWidgetProvider.updateAll(this, mgr, ids)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
        // Native audio recorder for API voice entry (v1.0.17).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger,
            "com.shawon.xpense/voice").setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    if (checkSelfPermission(Manifest.permission.RECORD_AUDIO)
                        != PackageManager.PERMISSION_GRANTED) {
                        requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 77)
                        result.error("permission",
                            "Microphone permission requested — tap mic again after allowing.", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val path = call.argument<String>("path")!!
                        recorder = (if (Build.VERSION.SDK_INT >= 31)
                            MediaRecorder(this) else @Suppress("DEPRECATION") MediaRecorder()).apply {
                            setAudioSource(MediaRecorder.AudioSource.MIC)
                            setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
                            setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
                            setAudioEncodingBitRate(64000)
                            setAudioSamplingRate(44100)
                            setOutputFile(path)
                            prepare(); start()
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("record", "Could not start recording: ${e.message}", null)
                    }
                }
                "stop" -> {
                    try { recorder?.stop() } catch (_: Exception) {}
                    recorder?.release(); recorder = null
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }
}

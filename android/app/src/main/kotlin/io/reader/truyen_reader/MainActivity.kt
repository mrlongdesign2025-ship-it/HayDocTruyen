package io.reader.truyen_reader

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val app = applicationContext
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "haydoctruyen/tai").setMethodCallHandler { call, result ->
            when (call.method) {
                "show" -> result.success(
                    DownloadService.show(
                        app,
                        call.argument<String>("title") ?: "",
                        call.argument<String>("text") ?: "",
                        call.argument<Int>("done") ?: 0,
                        call.argument<Int>("total") ?: 0,
                    ),
                )
                "hide" -> {
                    DownloadService.hide(app)
                    result.success(null)
                }
                "ask" -> {
                    if (Build.VERSION.SDK_INT >= 33 &&
                        checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
                    ) {
                        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 7301)
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }
}

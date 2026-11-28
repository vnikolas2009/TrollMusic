package com.trollmusic.trollmusic

import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// audio_service на Android должен делить FlutterEngine с активностью.
// Обычный FlutterActivity приводит к тому, что AudioService.init() не
// завершается, runApp() не вызывается и приложение висит на чёрном экране.
class MainActivity : AudioServiceActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Данные для виджета «Сейчас играет» (см. NowPlayingWidget).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "trollmusic/widget")
            .setMethodCallHandler { call, result ->
                if (call.method == "update") {
                    NowPlayingWidget.save(
                        applicationContext,
                        call.argument<String>("title") ?: "",
                        call.argument<String>("artist") ?: "",
                        call.argument<Boolean>("playing") ?: false,
                        call.argument<String>("cover") ?: "",
                    )
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
    }
}

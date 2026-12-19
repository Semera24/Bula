package et.bula.bula_prototype

import android.media.AudioAttributes
import android.media.MediaPlayer
import io.flutter.FlutterInjector
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/// Plays Bula's alert tones (new order, food ready, bill requested) from the
/// app's own assets. No permission needed; the sound follows the phone's
/// notification volume and silent mode.
class MainActivity : FlutterActivity() {
    private var player: MediaPlayer? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "bula/alert_sound")
            .setMethodCallHandler { call, result ->
                if (call.method != "play") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val asset = call.argument<String>("asset")
                if (asset == null || !asset.startsWith("assets/sounds/")) {
                    result.error("bad_asset", "unknown sound", null)
                    return@setMethodCallHandler
                }
                try {
                    play(asset)
                    result.success(null)
                } catch (e: Exception) {
                    result.error("play_failed", e.javaClass.simpleName, null)
                }
            }
    }

    private fun play(asset: String) {
        val key = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset(asset)
        val fd = assets.openFd(key)
        player?.release()
        player = MediaPlayer().apply {
            setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_NOTIFICATION_EVENT)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
            )
            setDataSource(fd.fileDescriptor, fd.startOffset, fd.length)
            fd.close()
            setOnCompletionListener { it.release(); if (player === it) player = null }
            prepare()
            start()
        }
    }

    override fun onDestroy() {
        player?.release()
        player = null
        super.onDestroy()
    }
}

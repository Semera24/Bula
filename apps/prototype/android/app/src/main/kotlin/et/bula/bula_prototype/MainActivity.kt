package et.bula.bula_prototype

import android.media.AudioAttributes
import android.media.MediaPlayer
import android.speech.tts.TextToSpeech
import io.flutter.FlutterInjector
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

/// Bula's staff alerts: a tone from the app's own assets (new order, food
/// ready, bill requested, paid), then a short sentence spoken by the phone's
/// own text-to-speech voice ("Food is ready, table 5"). No permission needed;
/// both follow the phone's notification volume and silent mode, and go to
/// headphones when they are plugged in. If the phone has no voice for the
/// staff member's language (often Amharic), it says the English words.
class MainActivity : FlutterActivity() {
    private var player: MediaPlayer? = null
    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private var waiting: Triple<String, String, String>? = null

    private val attrs: AudioAttributes = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_NOTIFICATION_EVENT)
        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
        .build()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Hub mode: where the café hub's files live (app-private storage,
        // not backed up: allowBackup is off, D-39).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "bula/storage")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "filesDir" -> result.success(filesDir.absolutePath)
                    // The hub phone's TLS certificate, made once (HubCert.java).
                    "makeHubCert" -> try {
                        result.success(HubCert.make("bula-hub").toList())
                    } catch (e: Exception) {
                        result.error("cert_failed", e.javaClass.simpleName, null)
                    }
                    else -> result.notImplemented()
                }
            }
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
                val text = call.argument<String>("text")
                val say = if (text.isNullOrBlank()) null else Triple(
                    text.take(200),
                    call.argument<String>("lang") ?: "en",
                    (call.argument<String>("english") ?: text).take(200),
                )
                try {
                    play(asset) { if (say != null) speak(say) }
                    result.success(null)
                } catch (e: Exception) {
                    result.error("play_failed", e.javaClass.simpleName, null)
                }
            }
    }

    private fun play(asset: String, then: () -> Unit) {
        val key = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset(asset)
        val fd = assets.openFd(key)
        player?.release()
        player = MediaPlayer().apply {
            setAudioAttributes(attrs)
            setDataSource(fd.fileDescriptor, fd.startOffset, fd.length)
            fd.close()
            setOnCompletionListener {
                it.release()
                if (player === it) player = null
                then()
            }
            prepare()
            start()
        }
    }

    /// Speaks (text, lang, english). The engine starts on first use; a
    /// sentence asked for before it is ready is said once it is.
    private fun speak(say: Triple<String, String, String>) {
        val engine = tts
        if (engine == null) {
            waiting = say
            val onInit = TextToSpeech.OnInitListener { status ->
                ttsReady = status == TextToSpeech.SUCCESS
                if (ttsReady) {
                    tts?.setAudioAttributes(attrs)
                    waiting?.let { speakNow(it) }
                }
                waiting = null
            }
            // Google's engine covers more languages (Amharic among them on
            // many phones) than some phone makers' default engines; use it
            // when the phone has it, else the phone's default.
            tts = if (hasPackage(GOOGLE_TTS)) {
                TextToSpeech(this, onInit, GOOGLE_TTS)
            } else {
                TextToSpeech(this, onInit)
            }
            return
        }
        if (ttsReady) speakNow(say) else waiting = say
    }

    private fun speakNow(say: Triple<String, String, String>) {
        val engine = tts ?: return
        val (text, lang, english) = say
        val own = Locale.forLanguageTag(lang)
        val hasOwn = lang == "en" ||
            engine.isLanguageAvailable(own) >= TextToSpeech.LANG_AVAILABLE
        engine.language = if (hasOwn) own else Locale.ENGLISH
        engine.speak(if (hasOwn) text else english, TextToSpeech.QUEUE_FLUSH, null, "bula-alert")
    }

    private fun hasPackage(name: String): Boolean = try {
        packageManager.getPackageInfo(name, 0)
        true
    } catch (e: Exception) {
        false
    }

    companion object {
        private const val GOOGLE_TTS = "com.google.android.tts"
    }

    override fun onDestroy() {
        player?.release()
        player = null
        tts?.shutdown()
        tts = null
        super.onDestroy()
    }
}

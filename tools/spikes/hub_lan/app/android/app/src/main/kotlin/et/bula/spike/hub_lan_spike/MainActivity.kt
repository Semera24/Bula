package et.bula.spike.hub_lan_spike

import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// BULA-102 spike. Screen side: starts/stops HubService, passes autorun args.
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "bula.spike/control")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startHub" -> { HubService.start(this); result.success(null) }
                    "stopHub" -> { HubService.stop(this); result.success(null) }
                    "launchArgs" -> result.success(
                        mapOf(
                            "autorun" to intent?.getStringExtra("autorun"),
                            "orders" to intent?.getStringExtra("orders"),
                        )
                    )
                    else -> result.notImplemented()
                }
            }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (intent?.getStringExtra("start_hub") == "1") HubService.start(this)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (intent.getStringExtra("start_hub") == "1") HubService.start(this)
    }
}

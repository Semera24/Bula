package et.bula.spike.hub_lan_spike

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// BULA-102b spike. Screen side (main process): start / restart / stop the hub
// service, report its state, UI watchdog restarts, autorun args.
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "bula.spike/control")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // Start and Restart are the owner's taps: manual, clear a halt.
                    "startHub", "restartHub" -> {
                        HubService.start(this, call.method, manual = true)
                        result.success(null)
                    }
                    "stopHub" -> { HubService.stop(this); result.success(null) }
                    "hubState" -> result.success(HubControl.state(this))
                    "watchdogRestart" -> {
                        // Visible activity: Android allows the FGS start. Not
                        // manual: a crash-loop halt is respected.
                        HubControl.event(this, "ui_watchdog_restart", "${call.arguments}")
                        try {
                            HubService.start(this, "ui_watchdog")
                            result.success(true)
                        } catch (e: Exception) {
                            HubControl.event(this, "ui_watchdog_refused", e.javaClass.simpleName)
                            result.success(false)
                        }
                    }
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
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            // Needed for the "hub stopped" alert; asked only on Android 13+.
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1)
        }
        handleExtras(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleExtras(intent)
    }

    // Test automation: am start ... --es bind loopback|any|invalid_test --es start_hub 1
    // --es test_stop_service 1: stop the service but leave it enabled, so the
    // watchdogs (UI, alarm) have something to recover. Spike only.
    private fun handleExtras(i: Intent?) {
        HubControl.setBindMode(this, i?.getStringExtra("bind"))
        if (i?.getStringExtra("test_stop_service") == "1") {
            HubControl.event(this, "test_stop_service")
            stopService(Intent(this, HubService::class.java))
        }
        if (i?.getStringExtra("start_hub") == "1") {
            HubService.start(this, "launch_extra", manual = true)
        }
    }
}

package et.bula.spike.hub_lan_spike

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import kotlin.system.exitProcess

/**
 * BULA-102b spike: keeps the hub alive, in its own process (`:hub`, see the
 * manifest) so a crash of the screen side does not take the server down and
 * vice versa.
 *
 * A foreground service of type specialUse owns a screenless Flutter engine
 * that runs `hubMain` (Dart). Recovery layers, none of which can undo an
 * Android force-stop (Android cancels alarms and blocks restarts until the
 * user opens the app again):
 *  - START_STICKY: Android recreates the service after its process dies.
 *  - Dart start failure (bind, journal) -> engine retried after 2 s.
 *  - Crash-loop guard: 3 failures in 10 min -> stop retrying, post an alert;
 *    only a manual Restart clears it.
 *  - AlarmWatchdog and the UI watchdog start it again if the process is gone.
 * Holds a partial wake lock and a Wi-Fi lock while serving.
 */
class HubService : Service() {
    private var engine: FlutterEngine? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null
    private val main = Handler(Looper.getMainLooper())
    private var halted = false
    private var engineBind: String? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        // F-2: handing a crash to Android's default handler makes Android
        // treat a second crash within ~60 s as "keeps stopping": it holds the
        // process for ~5 min and then does not restart the service (measured
        // on API 34). Instead: record the failure, then end this process
        // ourselves. Android sees a dead process and START_STICKY restarts
        // it; our crash-loop guard (not Android's) limits retries.
        // Native (engine) crashes bypass this handler.
        Thread.setDefaultUncaughtExceptionHandler { _, e ->
            try {
                HubControl.clearRunning(this)
                HubControl.recordFailure(this, "uncaught:${e.javaClass.simpleName}")
            } catch (_: Throwable) {
            }
            android.os.Process.killProcess(android.os.Process.myPid())
            exitProcess(10)
        }
        if (HubControl.wasRunning(this)) {
            // The last hub process ended without a clean stop (crash, kill).
            HubControl.clearRunning(this)
            HubControl.recordFailure(this, "unclean_end")
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // Must call startForeground promptly after startForegroundService,
        // even when we are about to stop.
        startInForeground()
        val manual = intent?.getBooleanExtra(EXTRA_MANUAL, false) == true
        val reason = intent?.getStringExtra(EXTRA_REASON) ?: "sticky_restart"
        HubControl.event(this, "service_start", "reason=$reason manual=$manual")
        if (manual) {
            HubControl.clearFailures(this)
            getSystemService(NotificationManager::class.java).cancel(ALERT_ID)
            halted = false
        }
        if (HubControl.isCrashLoop(this)) {
            halt("crash_loop")
            return START_NOT_STICKY
        }
        HubControl.setEnabled(this, true)
        if (manual && engine != null && engineBind != HubControl.bind(this)) {
            // Owner restarted with a different bind address: restart cleanly.
            engine?.destroy()
            engine = null
            HubControl.clearRunning(this)
        }
        if (engine == null) startEngine()
        AlarmWatchdog.schedule(this)
        return START_STICKY
    }

    private fun startEngine() {
        val t0 = SystemClock.elapsedRealtime()
        HubControl.markRunning(this)
        val loader = FlutterInjector.instance().flutterLoader()
        loader.startInitialization(applicationContext)
        loader.ensureInitializationComplete(applicationContext, null)
        val e = FlutterEngine(applicationContext)
        MethodChannel(e.dartExecutor.binaryMessenger, "bula.spike/hub")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hubReady" -> {
                        HubControl.event(this, "hub_ready", "${call.arguments}")
                        result.success(null)
                    }
                    "hubFailed" -> {
                        result.success(null)
                        main.post { onHubFailed("${call.arguments}") }
                    }
                    else -> result.notImplemented()
                }
            }
        e.dartExecutor.executeDartEntrypoint(
            DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "hubMain"),
            listOf(filesDir.absolutePath, HubControl.bind(this)),
        )
        engine = e
        engineBind = HubControl.bind(this)
        acquireLocks()
        HubControl.event(this, "engine_started", "ms=${SystemClock.elapsedRealtime() - t0}")
    }

    private fun onHubFailed(reason: String) {
        engine?.destroy()
        engine = null
        HubControl.clearRunning(this) // counted here, not again as unclean_end
        if (HubControl.recordFailure(this, "dart:${reason.take(80)}")) {
            halt("crash_loop")
            return
        }
        main.postDelayed({ if (engine == null && !halted) startEngine() }, 2000)
    }

    /** Stops for good (until a manual Restart) and tells the owner why. */
    private fun halt(why: String) {
        halted = true
        engine?.destroy()
        engine = null
        HubControl.clearRunning(this)
        HubControl.event(this, "halted", why)
        postAlert()
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun postAlert() {
        val nm = getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(
            NotificationChannel(ALERT_CHANNEL, "Bula hub problems", NotificationManager.IMPORTANCE_HIGH)
        )
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE,
        )
        nm.notify(
            ALERT_ID,
            Notification.Builder(this, ALERT_CHANNEL)
                .setContentTitle("Bula hub stopped")
                .setContentText("It kept stopping. Open Bula and tap Restart hub.")
                .setSmallIcon(android.R.drawable.stat_notify_error)
                .setContentIntent(open)
                .build(),
        )
    }

    private fun startInForeground() {
        val nm = getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(
            NotificationChannel(CHANNEL, "Bula hub", NotificationManager.IMPORTANCE_LOW)
        )
        val n: Notification = Notification.Builder(this, CHANNEL)
            .setContentTitle("Bula hub is running")
            .setContentText("Kitchen and lobby connect to this device")
            .setSmallIcon(android.R.drawable.stat_sys_upload_done)
            .setOngoing(true)
            .build()
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(NOTIFICATION_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIFICATION_ID, n)
        }
    }

    @Suppress("DEPRECATION")
    private fun acquireLocks() {
        if (wakeLock != null) return
        val pm = getSystemService(PowerManager::class.java)
        wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "bula:hub").apply {
            setReferenceCounted(false); acquire()
        }
        val wm = applicationContext.getSystemService(WifiManager::class.java)
        wifiLock = wm.createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "bula:hub").apply {
            setReferenceCounted(false); acquire()
        }
    }

    override fun onDestroy() {
        main.removeCallbacksAndMessages(null)
        engine?.destroy()
        engine = null
        wakeLock?.release()
        wifiLock?.release()
        HubControl.clearRunning(this) // clean stop: not a failure
        HubControl.event(this, "service_destroyed")
        super.onDestroy()
    }

    companion object {
        private const val CHANNEL = "hub"
        private const val ALERT_CHANNEL = "hub_alert"
        private const val NOTIFICATION_ID = 41
        private const val ALERT_ID = 42
        const val EXTRA_MANUAL = "manual"
        const val EXTRA_REASON = "reason"

        /**
         * Starts the hub. [manual] = the owner tapped Start/Restart: clears the
         * crash-loop halt. Throws if Android refuses a foreground-service start
         * from the background (Android 12+ without an exemption).
         */
        fun start(c: Context, reason: String, manual: Boolean = false) {
            c.startForegroundService(
                Intent(c, HubService::class.java)
                    .putExtra(EXTRA_REASON, reason)
                    .putExtra(EXTRA_MANUAL, manual),
            )
        }

        fun stop(c: Context) {
            HubControl.setEnabled(c, false)
            AlarmWatchdog.cancel(c)
            HubControl.event(c, "stop_requested")
            c.stopService(Intent(c, HubService::class.java))
        }
    }
}

package et.bula.spike.hub_lan_spike

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.os.SystemClock
import android.util.Log
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor

/**
 * BULA-102 spike: keeps the hub alive.
 *
 * A foreground service of type specialUse owns a screenless Flutter engine
 * that runs `hubMain` (Dart). START_STICKY asks Android to recreate it after
 * the process is killed; BootReceiver starts it after a reboot. Holds a
 * partial wake lock and a Wi-Fi lock so the server answers with the screen
 * off. Logs only ids and timings (tag BulaHub).
 */
class HubService : Service() {
    private var engine: FlutterEngine? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        startInForeground()
        if (engine == null) {
            val t0 = SystemClock.elapsedRealtime()
            prefs(this).edit().putBoolean(KEY_ENABLED, true).apply()
            val loader = FlutterInjector.instance().flutterLoader()
            loader.startInitialization(applicationContext)
            loader.ensureInitializationComplete(applicationContext, null)
            val e = FlutterEngine(applicationContext)
            e.dartExecutor.executeDartEntrypoint(
                DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "hubMain"),
                listOf(filesDir.absolutePath),
            )
            engine = e
            acquireLocks()
            Log.i(TAG, "engine started in ${SystemClock.elapsedRealtime() - t0} ms, " +
                "sticky_restart=${intent == null}")
        }
        return START_STICKY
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
        engine?.destroy()
        engine = null
        wakeLock?.release()
        wifiLock?.release()
        Log.i(TAG, "service destroyed")
        super.onDestroy()
    }

    companion object {
        const val TAG = "BulaHub"
        private const val CHANNEL = "hub"
        private const val NOTIFICATION_ID = 41
        const val KEY_ENABLED = "hub_enabled"

        fun prefs(c: Context) = c.getSharedPreferences("spike", Context.MODE_PRIVATE)

        fun start(c: Context) {
            c.startForegroundService(Intent(c, HubService::class.java))
        }

        fun stop(c: Context) {
            prefs(c).edit().putBoolean(KEY_ENABLED, false).apply()
            c.stopService(Intent(c, HubService::class.java))
        }
    }
}

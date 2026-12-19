package et.bula.spike.hub_lan_spike

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.SystemClock
import android.util.Log

/**
 * BULA-102b spike: background watchdog. Every [INTERVAL_MS] (longer in Doze)
 * it checks whether the `:hub` process exists and, if the hub is enabled and
 * not halted by the crash-loop guard, tries to start it again.
 *
 * Whether Android allows that start is exactly what this spike measures:
 *  - Android 8-11: a foreground service may be started from the background.
 *  - Android 12+: only with an exemption. An EXACT alarm is one; an inexact
 *    alarm is not. Exact alarms need SCHEDULE_EXACT_ALARM, which on Android
 *    14+ is denied by default (user grants it under "Alarms & reminders").
 *  - After a force-stop Android cancels our alarms: nothing here runs until
 *    the user opens the app. This watchdog does not and cannot fix that.
 * Every attempt and refusal is written to the evidence log.
 */
class AlarmWatchdog : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (!HubControl.isEnabled(context)) return
        schedule(context)
        if (HubControl.isCrashLoop(context)) {
            HubControl.event(context, "alarm_skip", "crash_loop")
            return
        }
        // Serving = the :hub process exists AND it holds the running marker
        // (a stopped service can leave a cached process behind).
        if (HubControl.hubProcessAlive(context) && HubControl.wasRunning(context)) {
            Log.d(HubControl.TAG, "alarm: hub serving")
            return
        }
        try {
            HubService.start(context, "alarm_watchdog")
            HubControl.event(context, "alarm_restart", "accepted")
        } catch (e: Exception) {
            HubControl.event(context, "alarm_restart", "refused=${e.javaClass.simpleName}")
        }
    }

    companion object {
        const val INTERVAL_MS = 3 * 60 * 1000L

        private fun pending(c: Context) = PendingIntent.getBroadcast(
            c, 7, Intent(c, AlarmWatchdog::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

        fun exactAllowed(c: Context): Boolean =
            Build.VERSION.SDK_INT < 31 ||
                c.getSystemService(AlarmManager::class.java).canScheduleExactAlarms()

        fun schedule(c: Context) {
            val am = c.getSystemService(AlarmManager::class.java)
            val at = SystemClock.elapsedRealtime() + INTERVAL_MS
            val exact = exactAllowed(c)
            if (exact) {
                am.setExactAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP, at, pending(c))
            } else {
                am.setAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP, at, pending(c))
            }
            Log.d(HubControl.TAG, "alarm scheduled exact=$exact")
        }

        fun cancel(c: Context) {
            c.getSystemService(AlarmManager::class.java).cancel(pending(c))
        }
    }
}

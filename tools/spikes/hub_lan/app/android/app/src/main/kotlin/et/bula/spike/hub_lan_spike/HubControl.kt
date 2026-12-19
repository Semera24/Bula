package et.bula.spike.hub_lan_spike

import android.app.ActivityManager
import android.content.Context
import android.os.Build
import android.util.Log
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

/**
 * BULA-102b spike: hub control state shared by the UI process and the `:hub`
 * process. Plain small files in app-private storage (SharedPreferences is not
 * safe across processes). Holds only flags, timestamps and reason codes:
 * no order data, no tokens.
 *
 * Crash-loop rule: [MAX_FAILURES] hub failures within [WINDOW_MS] halt
 * automatic restarts until the owner taps Restart (manual start).
 */
object HubControl {
    const val TAG = "BulaHub"
    const val MAX_FAILURES = 3
    const val WINDOW_MS = 10 * 60 * 1000L
    private const val EVENTS_MAX_BYTES = 64 * 1024

    private fun dir(c: Context) = File(c.filesDir, "hubctl").apply { mkdirs() }
    private fun f(c: Context, name: String) = File(dir(c), name)

    fun isEnabled(c: Context) = f(c, "enabled").exists()
    fun setEnabled(c: Context, on: Boolean) {
        if (on) f(c, "enabled").writeText("1") else f(c, "enabled").delete()
    }

    /** Address the hub binds to: 0.0.0.0 (LAN) or 127.0.0.1 (USB tests only). */
    fun bind(c: Context): String =
        f(c, "bind").takeIf { it.exists() }?.readText()?.trim()?.ifEmpty { null } ?: "0.0.0.0"

    fun setBindMode(c: Context, mode: String?) {
        val addr = when (mode) {
            "loopback" -> "127.0.0.1"
            "any" -> "0.0.0.0"
            // Test-only: an address this device does not own, so bind fails.
            "invalid_test" -> "203.0.113.1"
            else -> return
        }
        f(c, "bind").writeText(addr)
    }

    // "running" marker: present while the hub process should be serving. If a
    // new hub process finds it, the previous one ended without a clean stop.
    fun markRunning(c: Context) = f(c, "running").writeText("${System.currentTimeMillis()}")
    fun clearRunning(c: Context) { f(c, "running").delete() }
    fun wasRunning(c: Context) = f(c, "running").exists()

    fun isCrashLoop(c: Context) = f(c, "crashloop").exists()

    /** Records a hub failure; returns true if the crash-loop limit is now reached. */
    @Synchronized
    fun recordFailure(c: Context, reason: String): Boolean {
        val now = System.currentTimeMillis()
        val kept = failureTimes(c).filter { now - it.first < WINDOW_MS } + (now to reason)
        f(c, "failures").writeText(kept.joinToString("") { "${it.first} ${it.second}\n" })
        val loop = kept.size >= MAX_FAILURES
        if (loop) f(c, "crashloop").writeText("$now")
        event(c, "hub_failure", "reason=$reason recent=${kept.size} crash_loop=$loop")
        return loop
    }

    private fun failureTimes(c: Context): List<Pair<Long, String>> {
        val file = f(c, "failures")
        if (!file.exists()) return emptyList()
        return file.readLines().mapNotNull { line ->
            val sp = line.indexOf(' ')
            val t = (if (sp < 0) line else line.substring(0, sp)).toLongOrNull()
            t?.let { it to (if (sp < 0) "" else line.substring(sp + 1)) }
        }
    }

    fun clearFailures(c: Context) {
        f(c, "failures").delete()
        f(c, "crashloop").delete()
    }

    /** Appends one evidence line (UTC time, kind, detail) and logs it. */
    @Synchronized
    fun event(c: Context, kind: String, detail: String = "") {
        val fmt = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US)
        fmt.timeZone = TimeZone.getTimeZone("UTC")
        val line = "${fmt.format(Date())} pid=${android.os.Process.myPid()} $kind $detail".trim()
        Log.i(TAG, "event $line")
        val file = f(c, "events.log")
        if (file.exists() && file.length() > EVENTS_MAX_BYTES) file.delete()
        file.appendText(line + "\n")
    }

    fun hubProcessAlive(c: Context): Boolean {
        val am = c.getSystemService(ActivityManager::class.java)
        return am.runningAppProcesses?.any { it.processName == c.packageName + ":hub" } == true
    }

    fun state(c: Context): Map<String, Any?> {
        val now = System.currentTimeMillis()
        val recent = failureTimes(c).filter { now - it.first < WINDOW_MS }
        val am = c.getSystemService(android.app.AlarmManager::class.java)
        return mapOf(
            "enabled" to isEnabled(c),
            "crash_loop" to isCrashLoop(c),
            "recent_failures" to recent.size,
            "last_failure" to recent.lastOrNull()?.second,
            "hub_process_alive" to hubProcessAlive(c),
            "bind" to bind(c),
            "sdk" to Build.VERSION.SDK_INT,
            "exact_alarms_allowed" to (Build.VERSION.SDK_INT < 31 || am.canScheduleExactAlarms()),
        )
    }
}

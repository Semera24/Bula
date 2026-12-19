package et.bula.spike.hub_lan_spike

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * BULA-102b spike: restarts the hub after a reboot or an app update if it was
 * enabled. BOOT_COMPLETED arrives only after the owner unlocks the device the
 * first time (credential-encrypted storage; accepted by the owner).
 */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED &&
            intent.action != Intent.ACTION_MY_PACKAGE_REPLACED) return
        if (intent.action == Intent.ACTION_BOOT_COMPLETED) {
            // A power cut or reboot is not a hub failure.
            HubControl.clearRunning(context)
        }
        val enabled = HubControl.isEnabled(context)
        HubControl.event(context, "boot_receiver",
            "action=${intent.action?.substringAfterLast('.')} enabled=$enabled " +
                "crash_loop=${HubControl.isCrashLoop(context)}")
        if (!enabled) return
        AlarmWatchdog.schedule(context)
        try {
            HubService.start(context, "boot")
        } catch (e: Exception) {
            HubControl.event(context, "boot_start_refused", e.javaClass.simpleName)
        }
    }
}

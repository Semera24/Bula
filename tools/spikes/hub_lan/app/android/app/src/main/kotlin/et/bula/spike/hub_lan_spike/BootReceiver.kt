package et.bula.spike.hub_lan_spike

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log

/** BULA-102 spike: restarts the hub after a reboot or an app update if it was enabled. */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED &&
            intent.action != Intent.ACTION_MY_PACKAGE_REPLACED) return
        val enabled = HubService.prefs(context).getBoolean(HubService.KEY_ENABLED, false)
        Log.i(HubService.TAG, "${intent.action}, hub_enabled=$enabled")
        if (enabled) {
            try {
                HubService.start(context)
            } catch (e: Exception) {
                // Android 15+ may refuse some FGS types from BOOT_COMPLETED.
                Log.e(HubService.TAG, "could not start hub after boot: ${e.javaClass.simpleName}")
            }
        }
    }
}

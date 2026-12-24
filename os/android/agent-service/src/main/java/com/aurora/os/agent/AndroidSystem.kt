package com.aurora.os.agent

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.os.BatteryManager
import android.os.PowerManager
import android.provider.Settings
import android.util.Log
import com.aurora.agent.agent.DeviceState
import com.aurora.agent.agent.PermissionChecker
import com.aurora.agent.agent.Thermal
import com.aurora.agent.capability.CapabilityManifest
import com.aurora.agent.store.AppInstaller
import com.aurora.agent.store.StoreListing
import com.aurora.agent.system.SystemHooks
import java.util.concurrent.CompletableFuture
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit

/** Device state and settings for the agent, from the real Android services. */
class AndroidSystemHooks(private val context: Context) : SystemHooks {
    private val battery = context.getSystemService(BatteryManager::class.java)
    private val power = context.getSystemService(PowerManager::class.java)

    override fun deviceState(): DeviceState {
        // Thermal status comes from the thermal HAL, fed by the arm NTCs (see device/aurora/glasses/thermal).
        val thermal = when (power.currentThermalStatus) {
            PowerManager.THERMAL_STATUS_NONE, PowerManager.THERMAL_STATUS_LIGHT -> Thermal.NORMAL
            PowerManager.THERMAL_STATUS_MODERATE -> Thermal.WARM
            else -> Thermal.HOT
        }
        return DeviceState(
            batteryPercent = battery.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY),
            charging = battery.isCharging,
            thermal = thermal,
            online = true,
            cloudAllowed = Settings.Secure.getInt(context.contentResolver, "aurora_cloud_ai", 0) == 1,
        )
    }

    override fun setBrightness(percent: Int) {
        Settings.System.putInt(context.contentResolver, Settings.System.SCREEN_BRIGHTNESS_MODE, Settings.System.SCREEN_BRIGHTNESS_MODE_MANUAL)
        Settings.System.putInt(context.contentResolver, Settings.System.SCREEN_BRIGHTNESS, (percent * 255 / 100).coerceIn(1, 255))
    }
}

/** Whether an app holds a runtime permission (CAMERA, RECORD_AUDIO, location...). */
class AndroidPermissionChecker(private val pm: PackageManager, private val ownPackage: String) : PermissionChecker {
    override fun granted(appId: String, permission: String): Boolean = // the built-in apps run inside the agent, with its permissions
        appId == "aurora.system" || pm.checkPermission(permission, if (appId in BUILT_IN) ownPackage else appId) == PackageManager.PERMISSION_GRANTED

    companion object { val BUILT_IN = setOf("com.aurora.messages", "com.aurora.phonebook") }
}

/**
 * Installs an APK from the Aurora Store with the PackageInstaller session API.
 * The agent app is privileged and holds INSTALL_PACKAGES, so the install is
 * silent; the user already said "yes" on the confirm card. Runtime permissions
 * (camera, microphone) are still asked the first time the app needs them.
 */
class SessionInstaller(private val context: Context) : AppInstaller {
    override fun install(listing: StoreListing, apk: ByteArray, manifest: CapabilityManifest): String {
        val pi = context.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL).apply {
            setAppPackageName(listing.appId)
            setSize(apk.size.toLong())
            setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
            setInstallerPackageName(context.packageName)
        }
        val id = pi.createSession(params)
        val done = CompletableFuture<Pair<Int, String?>>()
        pending[id] = done
        pi.openSession(id).use { s ->
            s.openWrite("base.apk", 0, apk.size.toLong()).use { it.write(apk); s.fsync(it) }
            val intent = Intent(context, InstallResultReceiver::class.java).putExtra("session", id)
            val pending = PendingIntent.getBroadcast(context, id, intent, PendingIntent.FLAG_MUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            s.commit(pending.intentSender)
        }
        val (status, msg) = done.get(120, TimeUnit.SECONDS)
        check(status == PackageInstaller.STATUS_SUCCESS) { msg ?: "install failed ($status)" }
        return listing.appId
    }

    companion object { val pending = ConcurrentHashMap<Int, CompletableFuture<Pair<Int, String?>>>() }
}

class InstallResultReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.getIntExtra("session", -1)
        val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
        val msg = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE)
        Log.i("AuroraInstall", "session $id: $status $msg")
        SessionInstaller.pending.remove(id)?.complete(status to msg)
    }
}

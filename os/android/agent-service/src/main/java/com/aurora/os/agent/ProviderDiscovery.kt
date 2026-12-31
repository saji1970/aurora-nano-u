package com.aurora.os.agent

import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.ServiceConnection
import android.content.pm.PackageManager
import android.os.IBinder
import android.util.Log
import com.aurora.agent.capability.CapabilityManifest
import com.aurora.agent.capability.CapabilityProvider
import com.aurora.agent.capability.CapabilityRegistry
import com.aurora.agent.capability.ToolResult
import com.aurora.sdk.AuroraCapabilityService
import com.aurora.sdk.ICapabilityProvider
import kotlinx.serialization.json.JsonObject
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * Finds every installed app that offers capabilities and keeps the registry in
 * step as apps are installed, updated and removed.
 *
 * An app qualifies if it exports a service with action
 * `com.aurora.intent.action.CAPABILITY_PROVIDER`, protected by
 * `com.aurora.permission.BIND_CAPABILITY_PROVIDER` (so no other app can call it),
 * and ships `assets/aurora-capabilities.json`. The manifest is read straight
 * from the app's APK, without starting the app, so discovery costs nothing at
 * runtime; the app's service is bound only when one of its capabilities is used.
 */
class ProviderDiscovery(private val context: Context, private val registry: CapabilityRegistry) {
    private val pm = context.packageManager
    private val providers = HashMap<String, BinderCapabilityProvider>()

    fun scanAll() {
        val services = pm.queryIntentServices(Intent(AuroraCapabilityService.ACTION), PackageManager.GET_META_DATA)
        for (ri in services) load(ri.serviceInfo.packageName, ri.serviceInfo.name)
        Log.i(TAG, "registered ${registry.installedApps().size} apps with ${registry.all().size} capabilities")
    }

    private fun load(pkg: String, serviceClass: String) {
        if (pkg in AndroidPermissionChecker.BUILT_IN) { Log.w(TAG, "$pkg: the name belongs to a built-in app; skipped"); return }
        val si = runCatching { pm.getServiceInfo(ComponentName(pkg, serviceClass), 0) }.getOrNull() ?: return
        if (si.permission != BIND_PERMISSION) {
            Log.w(TAG, "$pkg: capability service must require $BIND_PERMISSION; skipped"); return
        }
        val text = runCatching {
            context.createPackageContext(pkg, 0).assets.open(AuroraCapabilityService.MANIFEST_ASSET).bufferedReader().use { it.readText() }
        }.getOrElse { Log.w(TAG, "$pkg: no readable ${AuroraCapabilityService.MANIFEST_ASSET}"); return }
        val manifest = runCatching { CapabilityManifest.parse(text) }.getOrElse { Log.w(TAG, "$pkg: bad manifest: $it"); return }
        if (manifest.appId != pkg) { Log.w(TAG, "$pkg: manifest appId ${manifest.appId} doesn't match the package; skipped"); return }
        providers.remove(pkg)?.unbind()
        val provider = BinderCapabilityProvider(context, ComponentName(pkg, serviceClass))
        try {
            registry.register(manifest, provider)
            providers[pkg] = provider
        } catch (e: IllegalArgumentException) { Log.w(TAG, e.message ?: "rejected") }
    }

    private fun drop(pkg: String) { if (pkg in AndroidPermissionChecker.BUILT_IN) return; registry.unregister(pkg); providers.remove(pkg)?.unbind() }

    /** Listens for installs, updates and removals. */
    fun watch(): BroadcastReceiver {
        val r = object : BroadcastReceiver() {
            override fun onReceive(c: Context, i: Intent) {
                val pkg = i.data?.schemeSpecificPart ?: return
                when (i.action) {
                    Intent.ACTION_PACKAGE_REMOVED -> if (!i.getBooleanExtra(Intent.EXTRA_REPLACING, false)) drop(pkg)
                    else -> {
                        drop(pkg)
                        pm.queryIntentServices(Intent(AuroraCapabilityService.ACTION).setPackage(pkg), 0)
                            .forEach { load(pkg, it.serviceInfo.name) }
                    }
                }
            }
        }
        val f = IntentFilter().apply {
            addAction(Intent.ACTION_PACKAGE_ADDED); addAction(Intent.ACTION_PACKAGE_REPLACED)
            addAction(Intent.ACTION_PACKAGE_CHANGED); addAction(Intent.ACTION_PACKAGE_REMOVED)
            addDataScheme("package")
        }
        context.registerReceiver(r, f, Context.RECEIVER_EXPORTED)
        return r
    }

    companion object {
        const val BIND_PERMISSION = "com.aurora.permission.BIND_CAPABILITY_PROVIDER"
        private const val TAG = "AuroraDiscovery"
    }
}

/** Calls an app's capability service over Binder, binding on first use and staying bound while the app is installed. */
class BinderCapabilityProvider(private val context: Context, private val component: ComponentName) : CapabilityProvider {
    @Volatile private var remote: ICapabilityProvider? = null
    @Volatile private var ready = CountDownLatch(1)

    private val conn = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName, binder: IBinder) { remote = ICapabilityProvider.Stub.asInterface(binder); ready.countDown() }
        override fun onServiceDisconnected(name: ComponentName) { remote = null; ready = CountDownLatch(1) }
        override fun onBindingDied(name: ComponentName) { unbind() }
    }
    private var bound = false

    @Synchronized
    override fun invoke(capabilityId: String, args: JsonObject): ToolResult {
        if (!bound) {
            bound = context.bindService(Intent().setComponent(component), conn, Context.BIND_AUTO_CREATE or Context.BIND_NOT_FOREGROUND)
            if (!bound) return ToolResult.error("couldn't start ${component.packageName}")
        }
        if (!ready.await(3, TimeUnit.SECONDS)) return ToolResult.error("${component.packageName} didn't respond")
        val r = remote ?: return ToolResult.error("${component.packageName} stopped")
        val json = r.invoke(capabilityId, args.toString())
        return runCatching { CapabilityManifest.json.decodeFromString(ToolResult.serializer(), json) }
            .getOrElse { ToolResult.error("${component.packageName} returned an unreadable result") }
    }

    @Synchronized
    fun unbind() {
        if (bound) runCatching { context.unbindService(conn) }
        bound = false; remote = null; ready = CountDownLatch(1)
    }
}

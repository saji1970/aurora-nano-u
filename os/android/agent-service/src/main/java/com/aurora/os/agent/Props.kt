package com.aurora.os.agent

/**
 * Reads system properties (set in device/aurora/glasses/device.mk). android.os.SystemProperties
 * is not in the public SDK, so this goes through reflection; the agent app is a privileged
 * platform app, which is allowed to read these.
 */
object Props {
    private val get by lazy { Class.forName("android.os.SystemProperties").getMethod("get", String::class.java, String::class.java) }
    fun get(key: String, def: String): String = runCatching { get.invoke(null, key, def) as String }.getOrDefault(def)
    fun int(key: String, def: Int): Int = get(key, "").toIntOrNull() ?: def
}

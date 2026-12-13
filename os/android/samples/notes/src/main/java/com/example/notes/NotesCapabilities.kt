package com.example.notes

import com.aurora.sdk.AuroraCapabilityService
import com.aurora.sdk.CapabilityResult
import org.json.JSONArray
import org.json.JSONObject

/** The whole app: two capabilities, backed by SharedPreferences. */
class NotesCapabilities : AuroraCapabilityService() {
    private val prefs by lazy { getSharedPreferences("notes", MODE_PRIVATE) }

    private fun load(): MutableList<String> {
        val a = JSONArray(prefs.getString("notes", "[]"))
        return MutableList(a.length()) { a.getString(it) }
    }

    override fun onCapability(capabilityId: String, args: JSONObject): CapabilityResult = when (capabilityId) {
        "com.example.notes.add" -> {
            val text = args.getString("text").trim()
            val notes = load().apply { add(0, text) }
            prefs.edit().putString("notes", JSONArray(notes.take(200)).toString()).apply()
            CapabilityResult.ok("Saved “$text”.").text(text, title = "Quick note saved").build()
        }
        "com.example.notes.recent" -> {
            val notes = load().take(5)
            if (notes.isEmpty()) CapabilityResult.ok("You have no quick notes yet.").build()
            else CapabilityResult.ok("Your latest note is “${notes.first()}”.")
                .list("Quick notes", notes).data(JSONArray(notes)).build()
        }
        else -> CapabilityResult.error("unknown capability $capabilityId")
    }
}

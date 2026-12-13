package com.aurora.sdk;

// Implemented by every app that offers capabilities (via AuroraCapabilityService).
// Only the Aurora agent can bind to it. JSON strings keep the interface stable
// while the capability format grows.
interface ICapabilityProvider {
    // The contents of assets/aurora-capabilities.json.
    String manifest();
    // Runs one capability. argsJson was already checked against the declared parameters.
    // Returns a ToolResult as JSON: {"ok":true,"summary":"...","data":{...},"cards":[...]}
    String invoke(String capabilityId, String argsJson);
}

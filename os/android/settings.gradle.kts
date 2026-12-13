// Aurora OS Android modules. Open this folder in Android Studio.
pluginManagement {
    repositories { google(); mavenCentral(); gradlePluginPortal() }
}
dependencyResolutionManagement {
    repositories { google(); mavenCentral() }
}
rootProject.name = "aurora-os-android"

// The agent runtime is plain Kotlin shared with the simulator (os/agent-core);
// this pulls it in as com.aurora:agent-core.
includeBuild("..")

include(":sdk")            // library third-party apps use to publish capabilities
include(":agent-service")  // privileged system app: the LLM + agent loop (+ llama.cpp JNI)
include(":shell")          // agent-first home screen and system UI for the lenses
include(":samples:notes")  // example third-party app built with the SDK

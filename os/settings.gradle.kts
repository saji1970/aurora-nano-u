// Host-side build of the parts of Aurora OS that are plain Kotlin/JVM and can be
// built and tested on any computer: the agent runtime (agent-core) and the
// glasses simulator. The Android modules live in os/android and need the Android SDK.
pluginManagement {
    repositories { gradlePluginPortal(); mavenCentral() }
}
dependencyResolutionManagement {
    repositories { mavenCentral() }
}
rootProject.name = "aurora-os"
include(":agent-core")

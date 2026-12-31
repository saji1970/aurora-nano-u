plugins {
    kotlin("jvm") version "2.0.21"
    kotlin("plugin.serialization") version "2.0.21"
    application
}

group = "com.aurora"
version = "0.1.0"

// Bytecode stays at Java 17 so the same code runs inside the Android system app.
java { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }
kotlin { compilerOptions { jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17) } }

dependencies {
    implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.7.3")
    implementation("com.google.zxing:core:3.5.4") // reads product barcodes, on this device
    testImplementation(kotlin("test"))
}

application {
    mainClass.set("com.aurora.agent.sim.SimulatorKt")
}

tasks.test { useJUnitPlatform() }

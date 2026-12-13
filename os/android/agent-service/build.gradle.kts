plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "com.aurora.os.agent"
    compileSdk = 35
    ndkVersion = "27.2.12479018"

    defaultConfig {
        applicationId = "com.aurora.os.agent"
        minSdk = 33        // ships inside the Aurora system image (Android 14/15 BSP)
        targetSdk = 35
        versionCode = 1
        versionName = "0.1.0"
        ndk { abiFilters += "arm64-v8a" }
        externalNativeBuild {
            cmake {
                arguments += listOf("-DANDROID_STL=c++_shared", "-DGGML_NATIVE=OFF", "-DCMAKE_BUILD_TYPE=Release")
                // Armv9 cores on the QCM8550: dot-product and i8mm speed up Q4 matmuls a lot.
                cFlags += "-march=armv8.6-a+dotprod+i8mm"
                cppFlags += "-march=armv8.6-a+dotprod+i8mm"
            }
        }
    }
    externalNativeBuild { cmake { path = file("src/main/cpp/CMakeLists.txt"); version = "3.22.1" } }
    compileOptions { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }
    kotlinOptions { jvmTarget = "17" }
    buildFeatures { aidl = true }
}

dependencies {
    implementation("com.aurora:agent-core:0.1.0")
    implementation(project(":sdk"))
    implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.7.3")
}

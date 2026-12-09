plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
}

// Settings shared with the rest of the project live in config/os.env
val osEnv: Map<String, String> = file("../../config/os.env").readLines()
    .filter { Regex("^[A-Z0-9_]+=.*").matches(it) }
    .associate { it.substringBefore("=") to it.substringAfter("=") }

fun env(name: String): String = osEnv[name] ?: error("config/os.env has no $name")

android {
    namespace = "io.github.fouz312.amberlight"
    compileSdk {
        version = release(36)
    }

    defaultConfig {
        applicationId = "io.github.fouz312.amberlight"
        minSdk = 30
        targetSdk = 36
        versionCode = (System.getenv("GITHUB_RUN_NUMBER") ?: "1").toInt()
        versionName = env("OS_VERSION")

        ndk {
            abiFilters += "arm64-v8a"
        }

        buildConfigField("String", "OS_NAME", "\"${env("OS_NAME")}\"")
        // The OS files are published in the same repository that builds them.
        buildConfigField("String", "RELEASE_REPO", "\"${env("KERNEL_REPO")}\"")
        buildConfigField("String", "RELEASE_TAG", "\"${env("OS_BUILD_TAG")}\"")
    }

    buildFeatures {
        compose = true
        buildConfig = true
    }

    // QEMU is shipped as two native files that the app starts as programs, so they
    // must be unpacked to disk when the app is installed.
    packaging {
        jniLibs {
            useLegacyPackaging = true
        }
    }

    val keystorePath = System.getenv("SIGNING_KEYSTORE_PATH")
    if (keystorePath != null) {
        signingConfigs {
            create("release") {
                storeFile = file(keystorePath)
                storePassword = System.getenv("SIGNING_PASSWORD")
                keyAlias = System.getenv("SIGNING_KEY_ALIAS") ?: "app"
                keyPassword = System.getenv("SIGNING_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            if (keystorePath != null) {
                signingConfig = signingConfigs.getByName("release")
            }
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

dependencies {
    implementation(platform("androidx.compose:compose-bom:2025.12.00"))
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.activity:activity-compose:1.10.1")
    implementation("androidx.core:core-ktx:1.16.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.2")
    implementation("com.github.luben:zstd-jni:1.5.7-7@aar")
}

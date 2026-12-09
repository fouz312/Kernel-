// Versions that match each other (Android Gradle plugin 9.0.1 needs Gradle 9.1+, JDK 17,
// SDK build tools 36.0.0, and brings its own Kotlin 2.2.10).
plugins {
    id("com.android.application") version "9.0.1" apply false
    id("org.jetbrains.kotlin.plugin.compose") version "2.2.10" apply false
}

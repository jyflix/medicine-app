import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The shop's own signing key. The file stays on the computer that builds the app: see README.
val signingKey = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}

android {
    namespace = "com.jyflix.pharmacy"
    // flutter_local_notifications needs API 37 to compile against.
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // Scheduled medicine reminders use java.time on older Android versions.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.jyflix.pharmacy"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (!signingKey.isEmpty) {
            create("release") {
                storeFile = rootProject.file(signingKey.getProperty("storeFile"))
                storePassword = signingKey.getProperty("storePassword")
                keyAlias = signingKey.getProperty("keyAlias")
                keyPassword = signingKey.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            // Without a key of its own the app gets the debug key. That installs on a phone,
            // but app stores refuse it.
            signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}

flutter {
    source = "../.."
}

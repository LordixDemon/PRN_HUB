import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}
val releaseStoreFilePath: String? =
    keystoreProperties.getProperty("storeFile")
        ?: System.getenv("PRNHUB_KEYSTORE_PATH")
val hasReleaseSigning = !releaseStoreFilePath.isNullOrBlank()

android {
    namespace = "app.prnhub.prn_hub"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    buildFeatures {
        buildConfig = true
    }

    defaultConfig {
        applicationId = "app.prnhub.prn_hub"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                storeFile = rootProject.file(releaseStoreFilePath!!)
                storePassword =
                    keystoreProperties.getProperty("storePassword")
                        ?: System.getenv("PRNHUB_KEYSTORE_PASSWORD")
                        ?: ""
                keyAlias =
                    keystoreProperties.getProperty("keyAlias")
                        ?: System.getenv("PRNHUB_KEY_ALIAS")
                        ?: ""
                keyPassword =
                    keystoreProperties.getProperty("keyPassword")
                        ?: System.getenv("PRNHUB_KEY_PASSWORD")
                        ?: ""
            }
        }
    }

    buildTypes {
        release {
            if (hasReleaseSigning) {
                signingConfig = signingConfigs.getByName("release")
            }
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

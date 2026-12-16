import java.util.Properties

plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

val releaseFile = rootProject.file("key.properties")
val releaseProperties = Properties()
if (releaseFile.isFile) releaseFile.inputStream().use { releaseProperties.load(it) }
val liveRequested = gradle.startParameter.taskNames.any { it.contains("live", ignoreCase = true) && it.contains("release",ignoreCase=true) }
if (liveRequested && !releaseFile.isFile) throw GradleException("Für den Live-Release fehlt android/key.properties.")

android {
    namespace = "org.rescue27.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "org.rescue27.app"
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (releaseFile.isFile) create("production") {
            storeFile = file(releaseProperties.getProperty("storeFile"))
            storePassword = releaseProperties.getProperty("storePassword")
            keyAlias = releaseProperties.getProperty("keyAlias")
            keyPassword = releaseProperties.getProperty("keyPassword")
        }
    }

    flavorDimensions += "environment"
    productFlavors {
        create("demo") {
            dimension = "environment"
            signingConfig = signingConfigs.getByName("debug")
            applicationIdSuffix = ".demo"
            versionNameSuffix = "-demo"
        }
        create("dorf") {
            dimension = "environment"
            signingConfig = signingConfigs.getByName("debug")
            applicationIdSuffix = ".dorf"
            versionNameSuffix = "-dorf"
        }
        create("emulator") {
            dimension = "environment"
            applicationIdSuffix = ".emulator"
            versionNameSuffix = "-emulator"
            signingConfig = signingConfigs.getByName("debug")
        }
        create("live") {
            if (releaseFile.isFile) signingConfig = signingConfigs.getByName("production")
            dimension = "environment"
            manifestPlaceholders["inviteDomain"] = providers.gradleProperty("inviteDomain").orElse("friendshare.org").get()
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

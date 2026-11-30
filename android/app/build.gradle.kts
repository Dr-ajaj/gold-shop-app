import java.io.FileInputStream
import java.util.Base64
import java.util.Properties

import groovy.json.JsonSlurper

// Shop identity: shops/<SHOP>/shop.json (SHOP env as in release.yml, default dar_dahab).
val shopId: String = System.getenv("SHOP") ?: (project.findProperty("shop") as String?) ?: "dar_dahab"
@Suppress("UNCHECKED_CAST")
val shopJson = JsonSlurper().parse(file("../../shops/$shopId/shop.json")) as Map<String, Any?>
val shopAppId = (shopJson["app_id"] as String?) ?: "app.goldshop.$shopId"
val shopLabel = (shopJson["display_name"] as String?) ?: (shopJson["name_ar"] as String)

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing: android/key.properties (storeFile, storePassword, keyAlias,
// keyPassword) is written by CI from secrets; without it release builds fall
// back to debug signing. Never commit key.properties or the keystore.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val hasReleaseKey = keystorePropertiesFile.exists()
if (hasReleaseKey) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

// White-label: app name from shops/<SHOP>/shop.json (SHOP comes from --dart-define).
val dartDefines: Map<String, String> =
    ((project.findProperty("dart-defines") as String?) ?: "")
        .split(",")
        .filter { it.isNotBlank() }
        .map { String(Base64.getDecoder().decode(it)) }
        .associate { it.substringBefore("=") to it.substringAfter("=") }
val shopId = dartDefines["SHOP"] ?: "dar_dahab"
val shopJson = rootProject.file("../shops/$shopId/shop.json")
@Suppress("UNCHECKED_CAST")
val shopConf: Map<String, Any?> =
    if (shopJson.exists()) groovy.json.JsonSlurper().parse(shopJson, "UTF-8") as Map<String, Any?> else emptyMap()
val appLabel = (shopConf["name_ar"] as String?) ?: "Gold Shop"

android {
    namespace = "app.goldshop.gold_shop_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = shopAppId
        resValue("string", "app_name", shopLabel)
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["appLabel"] = appLabel
    }

    signingConfigs {
        if (hasReleaseKey) {
            create("release") {
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
            }
        }
    }

    buildTypes {
        release {
            signingConfig =
                if (hasReleaseKey) signingConfigs.getByName("release") else signingConfigs.getByName("debug")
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

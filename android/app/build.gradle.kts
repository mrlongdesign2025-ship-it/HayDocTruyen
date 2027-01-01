import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keyProps = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}

android {
    namespace = "io.reader.truyen_reader"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "io.reader.truyen_reader"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (keyProps.isNotEmpty()) create("release") {
            storeFile = file(keyProps.getProperty("storeFile"))
            keyAlias = keyProps.getProperty("keyAlias")
            storePassword = keyProps.getProperty("password")
            keyPassword = keyProps.getProperty("password")
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}

// Thiếu tệp này app vẫn build được nhưng mở lên là thoát: chưa nối với thư viện Android nào.
// Hay gặp khi `flutter pub get` dừng giữa chừng trên Windows chưa bật Developer Mode;
// đặt FLUTTER_WINDOWS=false rồi chạy lại `flutter pub get`.
tasks.named("preBuild") {
    val registrant = file("src/main/java/io/flutter/plugins/GeneratedPluginRegistrant.java")
    doFirst {
        check(registrant.exists()) { "Thiếu GeneratedPluginRegistrant.java, hãy chạy lại flutter pub get." }
    }
}

import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
}

android {
    namespace = "app.guga.watch"
    compileSdk = 36
    defaultConfig {
        applicationId = "app.guga.watch"
        minSdk = 26
        // 33：后台监听蓝牙的前台服务不必声明类型，开机也能直接拉起。
        targetSdk = 33
        versionCode = 1
        versionName = "1.0.0"
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
    // 和手机的约定只有一份，在手机工程里。
    sourceSets["main"].kotlin.srcDir("../../android/app/src/main/kotlin/app/guga/link")

    // 和手机端共用 android/key.properties；没有时退回调试签名，不能用于发布。
    val keys = Properties().apply {
        val file = rootProject.file("../android/key.properties")
        if (file.exists()) file.inputStream().use { load(it) }
    }
    val signed = keys.getProperty("storeFile") != null
    if (signed) signingConfigs.create("release") {
        storeFile = file(keys.getProperty("storeFile"))
        storePassword = keys.getProperty("storePassword")
        keyAlias = keys.getProperty("keyAlias")
        keyPassword = keys.getProperty("keyPassword")
    }
    buildTypes.getByName("release") {
        isMinifyEnabled = true
        proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"))
        signingConfig = signingConfigs.getByName(if (signed) "release" else "debug")
    }
}

dependencies {
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20240303")
    testImplementation("com.google.zxing:core:3.5.3")
}

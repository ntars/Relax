import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// 手册 13.3：release 构建必须有签名配置，禁止退回 debug 签名。
// 口令文件 keystore.properties 在仓库外，gitignore；四键只在 .example 占位。
val keystorePropsFile = rootProject.file("keystore.properties")
val isReleaseBuild = gradle.startParameter.taskNames.any { it.contains("Release", ignoreCase = true) }
require(!isReleaseBuild || keystorePropsFile.exists()) {
    "缺少 keystore.properties：禁止用 debug 签名发布"
}
val keystoreProps = Properties().apply {
    if (keystorePropsFile.exists()) keystorePropsFile.inputStream().use { load(it) }
}

android {
    // namespace 只决定 R 类与 MainActivity 的包名，applicationId 才是安装身份；
    // 后者必须与既有 APK 一致（com.relax.family），否则覆盖安装会变成两个应用。
    namespace = "com.relax.relax_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    signingConfigs {
        create("release") {
            if (keystorePropsFile.exists()) {
                storeFile = file(keystoreProps.getProperty("storeFile"))
                storePassword = keystoreProps.getProperty("storePassword")
                keyAlias = keystoreProps.getProperty("keyAlias")
                keyPassword = keystoreProps.getProperty("keyPassword")
            }
        }
    }

    defaultConfig {
        applicationId = "com.relax.family"
        // 手册 0.4：Android 8.0 / API 24+，不跟随 Flutter 默认值漂移。
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // 明文流量一律关闭：客户端只走内嵌 CA 的 TLS。
        manifestPlaceholders["usesCleartextTraffic"] = "false"
    }

    buildTypes {
        debug {
            manifestPlaceholders["usesCleartextTraffic"] = "true"
        }
        release {
            signingConfig = signingConfigs.getByName("release")
            // Flutter 3.50 默认打开资源裁剪，而它要求同时开启代码压缩；
            // 本项目不混淆（FFI 生成物与反射都用不上），所以两开关一起关。
            isMinifyEnabled = false
            isShrinkResources = false
            // FFI 库是 cdylib，混淆器不碰它，但保留 release 符号便于崩溃栈解析。
            // 只对 librelax_ffi.so 保留符号；通配所有 *.so 会把未裁剪的 libflutter.so 打进包（体积暴涨）。
            packaging {
                jniLibs.keepDebugSymbols.add("*/arm64-v8a/librelax_ffi.so")
                jniLibs.keepDebugSymbols.add("*/armeabi-v7a/librelax_ffi.so")
            }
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

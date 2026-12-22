import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// 正式签名只从 android/key.properties 读，文件与口令都不入库。
// 缺任何一项时 release 直接中止，绝不退回 debug 签名；debug 构建不受影响。
val signingPropertiesFile = rootProject.projectDir.resolve("key.properties")
val signingProperties = Properties()
if (signingPropertiesFile.isFile) {
    FileInputStream(signingPropertiesFile).use { signingProperties.load(it) }
}
val requiredSigningKeys = listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
val missingSigningKeys = requiredSigningKeys.filter {
    signingProperties.getProperty(it).isNullOrBlank()
}
val configuredStoreFile = signingProperties.getProperty("storeFile")
    ?.trim()
    ?.takeIf { it.isNotEmpty() }
    ?.let { rootProject.projectDir.resolve(it) }
val hasCompleteReleaseSigning = signingPropertiesFile.isFile &&
    missingSigningKeys.isEmpty() &&
    configuredStoreFile != null &&
    configuredStoreFile.isFile

gradle.taskGraph.whenReady {
    val buildingRelease = allTasks.any { it.name.contains("Release", ignoreCase = true) }
    if (!buildingRelease) return@whenReady
    if (!signingPropertiesFile.isFile) {
        throw GradleException(
            "缺少 android/key.properties：release 包必须用正式签名，不会退回 debug 签名。" +
                "请按 android/签名发布说明.md 配好再构建。"
        )
    }
    if (missingSigningKeys.isNotEmpty()) {
        throw GradleException(
            "android/key.properties 缺少 ${missingSigningKeys.joinToString("、")}，" +
                "正式签名不完整，release 构建已中止。"
        )
    }
    if (configuredStoreFile == null || !configuredStoreFile.isFile) {
        throw GradleException(
            "android/key.properties 里的 storeFile 指向的 keystore 不存在；" +
            "正式签名配置不可用，release 构建已中止。"
        )
    }
}

android {
    namespace = "com.linwan.food_map"
    // permission_handler_android 14.2.1 需要 compileSdk 37；本机已装 android-37.0。
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.linwan.food_map"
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
    }

    signingConfigs {
        if (hasCompleteReleaseSigning && configuredStoreFile != null) {
            create("release") {
                storeFile = configuredStoreFile
                storePassword = signingProperties.getProperty("storePassword")
                keyAlias = signingProperties.getProperty("keyAlias").trim()
                keyPassword = signingProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            // 只在正式签名配置齐全时挂上；缺失时由上面的 taskGraph 检查直接中止 release。
            if (hasCompleteReleaseSigning) {
                signingConfig = signingConfigs.getByName("release")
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

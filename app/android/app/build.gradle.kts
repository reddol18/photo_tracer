import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// 업로드 키: app/android/key.properties (저장소에 올리지 않는다, docs/store/signing.md 참고)
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()
val hasUploadKey = keystorePropertiesFile.exists()
if (hasUploadKey) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
} else {
    logger.warn(
        "경고: app/android/key.properties가 없어 release를 debug 키로 서명합니다. " +
            "이 빌드는 Play에 올릴 수 없습니다 (docs/store/signing.md)."
    )
}

android {
    namespace = "com.reddol18.photo_tracer"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.reddol18.photo_tracer"
        // ImageDecoder(HEIC)가 28부터라 28이 바닥. 갤럭시 S8 같은 Android 9 폰도 받으려고 29에서 낮췄다 (#26)
        // 29 이상 API(RELATIVE_PATH·loadThumbnail·열 상태·setRequireOriginal)는 SDK_INT로 나눠 쓴다
        minSdk = 28
        ndk { abiFilters += listOf("arm64-v8a") }
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // BuildConfig.DEBUG: 개발용 파일 쓰기를 릴리스에서 막는 판정(Dev.kt)
    buildFeatures {
        buildConfig = true
    }

    // 모델은 첫 실행 때 앱 폴더로 복사해 ONNX Runtime에 경로로 넘긴다. 압축하지 않아야 복사가 빠르다
    androidResources {
        noCompress += listOf("onnx")
    }

    // abiFilters는 Flutter가 덮어써 ONNX Runtime·ML Kit의 다른 ABI 라이브러리(약 75MB)가 남는다 — 패키징에서 뺀다
    packaging {
        jniLibs { excludes += listOf("lib/x86/**", "lib/x86_64/**", "lib/armeabi-v7a/**") }
    }

    signingConfigs {
        if (hasUploadKey) {
            create("release") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            // key.properties가 있으면 업로드 키로 서명해 Play에 올린다. 없으면 debug 키로 서명해
            // adb 설치·시험용으로만 쓴다(설정 단계에서 경고를 남긴다)
            signingConfig = if (hasUploadKey) signingConfigs.getByName("release")
                else signingConfigs.getByName("debug")
            // R8이 ONNX Runtime·ML Kit의 JNI/리플렉션 클래스를 지우지 않게 끈다
            isMinifyEnabled = false
            isShrinkResources = false
        }
    }

    testOptions {
        unitTests.all {
            it.testLogging { showStandardStreams = true }
            it.jvmArgs("-Dstdout.encoding=UTF-8", "-Dfile.encoding=UTF-8")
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

dependencies {
    implementation("com.google.mlkit:face-detection:16.1.7")
    // PC 검증(poc/, onnxruntime 1.31)과 같은 버전 — 가중치 8비트(MatMulNBits) 커널 차이를 없앤다
    implementation("com.microsoft.onnxruntime:onnxruntime-android:1.31.0")
    implementation("androidx.work:work-runtime-ktx:2.10.1")
    // 프레임워크 ExifInterface는 29에서 시간대 태그(OFFSET_TIME_ORIGINAL)를 못 읽는다. androidx는 버전과 무관하게 읽는다 (#26)
    implementation("androidx.exifinterface:exifinterface:1.4.1")
    testImplementation("junit:junit:4.13.2")
}

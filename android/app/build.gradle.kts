import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// android/key.properties: storeFile, storePassword, keyAlias, keyPassword. Never committed.
val signing = Properties().apply {
    rootProject.file("key.properties").takeIf(File::isFile)?.inputStream()?.use(::load)
}

android {
    namespace = "app.kuchie.reader"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // flutter_local_notifications uses java.time, which Android 7 lacks.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "app.kuchie.reader"
        minSdk = 24
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (signing.containsKey("storeFile")) {
            create("release") {
                storeFile = file(signing.getProperty("storeFile"))
                storePassword = signing.getProperty("storePassword")
                keyAlias = signing.getProperty("keyAlias")
                keyPassword = signing.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            // Without a key of its own, a build for this Mac's test devices only.
            signingConfig = signingConfigs.findByName("release") ?: signingConfigs.getByName("debug")
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }

    packaging {
        // A quarter gigabyte of Vulkan checks for engine developers, in debug builds only.
        jniLibs.excludes += "**/libVkLayer_khronos_validation.so"
        resources.excludes += setOf("META-INF/{AL2.0,LGPL2.1}", "DebugProbesKt.bin")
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
    implementation(project(":extensions"))
    implementation("androidx.core:core-ktx:1.17.0")
    implementation("androidx.browser:browser:1.9.0")
    implementation("androidx.exifinterface:exifinterface:1.4.1")
    // Page translation, with the models that read text inside the app: phones without Google Play
    // services have it too. The languages to translate between download when first needed.
    implementation("com.google.mlkit:text-recognition:16.0.1")
    implementation("com.google.mlkit:text-recognition-japanese:16.0.1")
    implementation("com.google.mlkit:text-recognition-korean:16.0.1")
    implementation("com.google.mlkit:text-recognition-chinese:16.0.1")
    implementation("com.google.mlkit:language-id:17.0.6")
    implementation("com.google.mlkit:translate:17.0.3")
    // Clean translation: runs the model that redraws art behind text. Newer versions draw the
    // same, but make the app twice as much larger (36 MB against 19).
    implementation("com.microsoft.onnxruntime:onnxruntime-android:1.23.2")
    // Pages of imported PDFs. Its guava serves a page cache Kuchie doesn't use.
    // From 2.0.2 on it wants compileSdk 37.
    implementation("io.legere:pdfiumandroid:2.0.1") { exclude(group = "com.google.guava") }
    testImplementation("junit:junit:4.13.2")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}

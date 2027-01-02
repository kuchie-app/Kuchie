plugins {
    id("com.android.library")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.serialization")
}

// Runs Mihon extensions on the device's own ART: the source API extensions are
// built against (from Mihon, Apache-2.0) and Kuchie's host for them.
android {
    namespace = "app.kuchie.extensions"
    compileSdk = 36

    defaultConfig {
        minSdk = 24
        consumerProguardFiles("consumer-rules.pro")
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
        freeCompilerArgs.add("-Xcontext-parameters")
    }
}

dependencies {
    // What extensions link against, so versions follow Mihon's.
    // 5.5 needs Android 17's SDK to build.
    api("com.squareup.okhttp3:okhttp:5.4.0")
    api("com.squareup.okhttp3:okhttp-brotli:5.4.0")
    api("com.squareup.okhttp3:okhttp-dnsoverhttps:5.4.0")
    api("com.squareup.okhttp3:okhttp-zstd:5.4.0")
    api("com.squareup.okio:okio:3.18.2")
    api("org.jsoup:jsoup:1.24.1")
    api("io.reactivex:rxjava:1.3.8")
    api("uy.kohesive.injekt:injekt-core:1.16.1")
    api("androidx.preference:preference-ktx:1.2.1")
    // Mihon's build of app.cash.quickjs 0.9.2: fits phones with 16 KB memory pages, knows BigInt.
    api("com.github.zhanghai.quickjs-java:quickjs-android:547f5b1597")
    api("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.11.0")
    api("org.jetbrains.kotlinx:kotlinx-serialization-json:1.13.0")
    api("org.jetbrains.kotlinx:kotlinx-serialization-json-okio:1.13.0")
    api("org.jetbrains.kotlinx:kotlinx-serialization-protobuf:1.13.0")

    api("io.github.pdvrieze.xmlutil:core-android:1.0.2")
    api("io.github.pdvrieze.xmlutil:serialization:1.0.2")

    implementation("androidx.webkit:webkit:1.18.0")
    implementation("org.nanohttpd:nanohttpd:2.3.1")
    // TLS 1.3 for Android 7 to 9, see ModernTls.
    implementation("org.conscrypt:conscrypt-android:2.10.0")
    testImplementation("junit:junit:4.13.2")
}

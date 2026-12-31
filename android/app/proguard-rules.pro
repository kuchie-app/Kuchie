# Extensions are separate APKs that call these by name, so nothing here is visible to R8's own
# search for uses. The list is Mihon's (app/proguard-rules.pro); :extensions keeps the source API.
-dontobfuscate
-keepattributes Signature, *Annotation*, InnerClasses, EnclosingMethod

-keep,allowshrinking class * extends uy.kohesive.injekt.api.FullTypeReference

-keep,allowoptimization class androidx.preference.** { public protected *; }
-keep,allowoptimization class kotlin.** { public protected *; }
-keep,allowoptimization class kotlinx.coroutines.** { public protected *; }
-keep,allowoptimization class kotlinx.serialization.** { public protected *; }
-keep,allowoptimization class okhttp3.** { public protected *; }
-keep,allowoptimization class okio.** { public protected *; }
-keep,allowoptimization class org.jsoup.** { public protected *; }
-keep,allowoptimization class rx.** { public protected *; }
-keep,allowoptimization class app.cash.quickjs.** { public protected *; }
-keep,allowoptimization class uy.kohesive.injekt.** { public protected *; }
-keep,allowoptimization class com.squareup.zstd.** { public protected *; }
-keep,allowoptimization class nl.adaptivity.xmlutil.** { public protected *; }

# Extensions also extend these. R8 sees no subclass, so allowoptimization lets it make open classes
# and methods final and call them directly: the extension then fails to load, in release builds only.
# tool/qa/check_release_apk.py checks this list in CI.
-keep !final class androidx.preference.**, app.cash.quickjs.**, com.squareup.zstd.**, kotlin.**,
    kotlinx.coroutines.**, kotlinx.serialization.**, nl.adaptivity.xmlutil.**, okhttp3.**, okio.**,
    org.jsoup.**, rx.**, uy.kohesive.injekt.** {
    public protected !static !final <methods>;
}

-keepclassmembers class * implements java.io.Serializable {
    java.lang.Object writeReplace();
    java.lang.Object readResolve();
}

# RxJava 1 reads these fields through Unsafe.
-dontwarn sun.misc.**
-dontnote rx.internal.util.PlatformDependent
-keepclassmembers class rx.internal.util.unsafe.*ArrayQueue*Field* {
    long producerIndex;
    long consumerIndex;
}
-keepclassmembers class rx.internal.util.unsafe.BaseLinkedQueueProducerNodeRef {
    rx.internal.util.atomic.LinkedQueueNode producerNode;
}
-keepclassmembers class rx.internal.util.unsafe.BaseLinkedQueueConsumerNodeRef {
    rx.internal.util.atomic.LinkedQueueNode consumerNode;
}

# kotlinx.serialization finds serializers by reflection.
-keepclassmembers class kotlinx.serialization.json.** {
    *** Companion;
}
-keepclasseswithmembers class kotlinx.serialization.json.** {
    kotlinx.serialization.KSerializer serializer(...);
}
-keep,includedescriptorclasses class eu.kanade.**$$serializer { *; }
-keepclassmembers class eu.kanade.** {
    *** Companion;
}
-keepclasseswithmembers class eu.kanade.** {
    kotlinx.serialization.KSerializer serializer(...);
}
-keep public enum nl.adaptivity.xmlutil.EventType { *; }

-dontwarn androidx.window.extensions.**
-dontwarn androidx.window.sidecar.**

# ML Kit creates its registrars by reflection. Its own rule keeps the classes, but R8 removes a
# constructor nothing calls. What it reads by reflection or from native code stays whole.
-keep class * implements com.google.firebase.components.ComponentRegistrar { <init>(); }
-keep class com.google.mlkit.** { *; }
-keepclassmembers class com.google.android.gms.internal.mlkit_** { <fields>; }

# ONNX Runtime's native code finds its Java classes by name.
-keep class ai.onnxruntime.** { *; }

# PDFium's page cache, unused here, wants a guava that isn't in the app.
-dontwarn com.google.common.cache.**

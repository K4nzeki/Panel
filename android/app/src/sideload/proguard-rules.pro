# Runtime rules for the sideload-only Mihon / Tachiyomi extension host.
-keep class eu.kanade.tachiyomi.** { *; }
-keep class tachiyomi.core.common.** { *; }
-keep class mihon.core.common.** { *; }
-keep class com.readlist.panel.ext.** { *; }

-keep,allowoptimization class kotlin.** { public protected *; }
-keep,allowoptimization class kotlinx.coroutines.** { public protected *; }
-keep,allowoptimization class kotlinx.serialization.** { public protected *; }
-keep,allowoptimization class okhttp3.** { public protected *; }
-keep,allowoptimization class okio.** { public protected *; }
-keep class com.squareup.zstd.** { *; }
-keep,allowoptimization class org.jsoup.** { public protected *; }
-keep,allowoptimization class rx.** { public protected *; }
-keep,allowoptimization class uy.kohesive.injekt.** { public protected *; }
-keep,allowoptimization class androidx.preference.** { public protected *; }

-keepattributes *Annotation*, Signature, InnerClasses, EnclosingMethod, Exceptions
-dontwarn org.conscrypt.**
-dontwarn org.bouncycastle.**
-dontwarn org.openjsse.**
-dontwarn org.jspecify.annotations.**
-dontwarn com.google.re2j.**
-dontwarn javax.annotation.**
-dontwarn javax.xml.stream.**

-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}

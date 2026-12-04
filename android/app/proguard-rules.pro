# Common Panel rules. Sideload-only extension runtime rules live in
# src/sideload/proguard-rules.pro and are not applied to the Play flavor.

-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}

# Apache Tika's desktop StAX path is not used on Android.
-dontwarn javax.xml.stream.**

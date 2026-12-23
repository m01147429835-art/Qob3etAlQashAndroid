# Add project-specific ProGuard rules here.
# Keeping JavascriptInterface bridge methods safe if minification is ever enabled.
-keepclassmembers class com.qob3etalqash.pos.MainActivity$AndroidBridge {
    @android.webkit.JavascriptInterface <methods>;
}

# Flutter engine and plugin bindings
# (The Flutter Gradle plugin automatically supplies flutter_proguard_rules.pro)
-dontwarn io.flutter.plugin.**
-dontwarn android.**

# Keep FlutterPlugin implementations while allowing shrinking and obfuscation
-if class * implements io.flutter.embedding.engine.plugins.FlutterPlugin
-keep,allowshrinking,allowobfuscation class <1>

# Attributes required for reflection and retracing
-keepattributes *Annotation*
-keepattributes Exceptions
-keepattributes InnerClasses
-keepattributes Signature
-keepattributes SourceFile,LineNumberTable

# Desugaring java.time support
-dontwarn java.time.**

# Flutter Play Store deferred components (not used by app)
-dontwarn com.google.android.play.core.**

# Class repackaging for DEX compactness and performance
-repackageclasses ''



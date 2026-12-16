# Keep ML Kit, CameraX, mobile_scanner, and Firebase reflection registrars
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.vision.** { *; }
-keep class dev.steenbakker.mobile_scanner.** { *; }
-keep class androidx.camera.** { *; }
-keep class com.google.firebase.** { *; }
-keep class * implements com.google.firebase.components.ComponentRegistrar { *; }

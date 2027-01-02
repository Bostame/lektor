# Keep UniFFI / JNA native bridge classes intact under R8
-keep class com.sun.jna.** { *; }
-keep class * implements com.sun.jna.** { *; }
-keep class dev.lektor.core.** { *; }
-dontwarn com.sun.jna.**

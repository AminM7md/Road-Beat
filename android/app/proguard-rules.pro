# Keep Road Beat native channel & activity classes
-keep class com.example.road_beat.** { *; }

# Keep Dart JNI / FFI bridge classes called from native libdartjni.so
-keep class com.github.dart_lang.jni.** { *; }
-keep class com.github.dart_lang.jni_flutter.** { *; }

# Keep video thumbnail & media player plugins
-keep class com.fluttercavalry.fc_native_video_thumbnail.** { *; }
-keep class com.ryanheise.** { *; }
-dontwarn com.google.android.exoplayer2.**
-dontwarn androidx.media3.**

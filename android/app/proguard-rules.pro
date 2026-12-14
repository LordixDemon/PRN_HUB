# Flutter wrapper & plugin reflection safety
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-keep class app.prnhub.prn_hub.** { *; }

# Media3 / ExoPlayer HLS & progressive playback reflection targets
-keep class androidx.media3.exoplayer.hls.** { *; }
-keep class androidx.media3.exoplayer.dash.** { *; }
-keep class androidx.media3.exoplayer.smoothstreaming.** { *; }
-dontwarn androidx.media3.**
-dontwarn com.google.android.exoplayer2.**

# Flutter deferred components reference optional Play Core classes not bundled here
-dontwarn com.google.android.play.core.**

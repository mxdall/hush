# WebRTC is reached from native code and from JNI callbacks.
-keep class org.webrtc.** { *; }
-keepclassmembers class org.webrtc.** { *; }
-dontwarn org.webrtc.**

# The signalling and models are plain Kotlin with org.json, no reflection.
-keepattributes Signature,*Annotation*,InnerClasses,EnclosingMethod

-dontwarn okhttp3.**
-dontwarn okio.**
-dontwarn org.conscrypt.**
-dontwarn org.bouncycastle.**
-dontwarn org.openjsse.**

# R8 optimization passes are slow on one core; shrinking and renaming are enough here.
-dontoptimize

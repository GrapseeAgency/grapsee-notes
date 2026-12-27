# Android and Compose AndroidX libraries provide their own consumer rules.
# Notes uses explicit JSON fields and direct Kotlin types; no broad package
# keep, warning suppression or reflective serializer is needed by our model.
# Keep useful source locations for private release crash retracing.
-keepattributes SourceFile,LineNumberTable

# Local Tesseract/Leptonica JNI calls retain actual Java bridge names in release.
-keep class com.googlecode.tesseract.android.** { *; }
-keep class com.googlecode.leptonica.android.** { *; }

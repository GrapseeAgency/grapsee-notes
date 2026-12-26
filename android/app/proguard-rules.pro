# Android and Compose AndroidX libraries provide their own consumer rules.
# Notes uses explicit JSON fields and direct Kotlin types; no broad package
# keep, warning suppression or reflective serializer is needed by our model.
# Keep useful source locations for private release crash retracing.
-keepattributes SourceFile,LineNumberTable

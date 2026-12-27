plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}
// Explicitly opt in only on a disposable native-evidence runner. Ordinary
// release builds remain unsigned and never consume this temporary certificate.
val nativeReleaseEvidence = providers.gradleProperty("notesNativeReleaseEvidence").orNull == "true"
fun evidenceSigningValue(name: String): String =
    providers.environmentVariable(name).orNull ?: error("Missing disposable native release evidence variable: "+name)

android {
    if (nativeReleaseEvidence) {
        testBuildType = "release"
        // The instrumentation APK and tested optimized app need the same
        // ephemeral runner-only certificate. No user's signing key is used.
        signingConfigs.getByName("debug") {
            storeFile = file(evidenceSigningValue("NOTES_EVIDENCE_KEYSTORE"))
            storePassword = evidenceSigningValue("NOTES_EVIDENCE_STORE_PASSWORD")
            keyAlias = evidenceSigningValue("NOTES_EVIDENCE_KEY_ALIAS")
            keyPassword = evidenceSigningValue("NOTES_EVIDENCE_KEY_PASSWORD")
        }
    }
    namespace = "com.grapsee.notes"
    compileSdk = 35
    defaultConfig {
        applicationId = "com.grapsee.notes"
        minSdk = 26
        targetSdk = 35
        versionCode = 4
        versionName = "0.2.1-customization"
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
    buildFeatures { compose = true }
    buildTypes {
        getByName("release") {
            isDebuggable = false
            isMinifyEnabled = true
            // Note cover, editor and scene resources are selected by name at
            // runtime. Do not let a resource shrink pass discard real artwork.
            isShrinkResources = false
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            // Distribution signing is deliberately external. The narrowly
            // opt-in disposable native gate retains R8 and nondebuggable
            // behavior, changing only the temporary matching certificate.
            if (nativeReleaseEvidence) signingConfig = signingConfigs.getByName("debug")
        }
    }
}
dependencies {
    implementation(platform("androidx.compose:compose-bom:2024.12.01"))
    implementation("androidx.compose.material3:material3")
    implementation("androidx.activity:activity-compose:1.10.0")
    implementation("androidx.lifecycle:lifecycle-viewmodel-ktx:2.8.7")
    // Pinned local OCR engine; bundled English/Bengali models, no network SDK.
    implementation("cz.adaptech.tesseract4android:tesseract4android:4.9.0")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20240303")
    androidTestImplementation(platform("androidx.compose:compose-bom:2024.12.01"))
    androidTestImplementation("androidx.compose.ui:ui-test-junit4")
    androidTestImplementation("androidx.test.ext:junit:1.2.1")
    androidTestImplementation("androidx.test:runner:1.6.2")
    // AndroidX Test carries class-retained Error Prone annotations that the
    // opt-in R8 instrumentation variant must actually resolve. This stays
    // off the production and ordinary Debug instrumentation classpaths.
    if (nativeReleaseEvidence) {
        androidTestCompileOnly("com.google.errorprone:error_prone_annotations:2.18.0")
    }
    debugImplementation("androidx.compose.ui:ui-test-manifest")
}

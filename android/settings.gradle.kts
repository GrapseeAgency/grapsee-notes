pluginManagement { repositories { google(); mavenCentral(); gradlePluginPortal() } }
dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google(); mavenCentral()
        maven("https://jitpack.io") { content { includeGroup("cz.adaptech.tesseract4android") } }
    }
}
rootProject.name = "GrapseeNotes"
include(":app")

// Standard release bundles are always the complete install-time distribution.
// A source-only Debug or explicitly disposable native-evidence build is not
// a complete distributable release. Other abbreviated release tasks fail
// closed in :app rather than silently shipping only the starter collection.
val requestedDelivery = gradle.startParameter.taskNames.any {
    it.substringAfterLast(':').lowercase(java.util.Locale.ROOT) in
        setOf("bundle","bundlerelease","packagereleasebundle","signreleasebundle")
}
val nativeEvidence = providers.gradleProperty("notesNativeReleaseEvidence").orNull == "true"
if (providers.gradleProperty("grapseeFullArtwork").orNull == "true" || (requestedDelivery && !nativeEvidence)) {
    (1..4).forEach { include(":grapsee_art_" + it.toString().padStart(2,'0')) }
}

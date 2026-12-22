# Grapsee Notes

A local-first notebook for Android and iPhone. Write a title, a body, or both. Search looks in both fields. Your most recently edited note appears first. Notes does not need an account or sync entries to Grapsee.

## Using your notebook

1. Choose **New note**. Add a title or start writing in the body. **Save** keeps the note in this app. Unsaved drafts are not a backup.
2. Type in **Search notes** to find text in titles or bodies. Choose a result to edit it. Saving updates the same note, even when two titles match.
3. **Cancel** lets you keep editing or discard unsaved changes. **Delete note** asks for confirmation before removing the saved note.
4. If the notebook cannot be read, Notes does not replace it with an empty file. Reload it rather than clearing app storage. Clearing storage or uninstalling the app may remove your notes. OS backup and migration behavior depends on your device.

No account, analytics, cloud service, collaboration, export, or cross-device sync is implemented. The Android and iOS storage formats are private to each app. Do not use them to copy notes between platforms.

## Development

- **Android:** Kotlin, Jetpack Compose and Material 3; minimum Android 8 (API 26). With JDK 17 and Android SDK 35 installed, open `android/` in Android Studio. From that directory run `./gradlew :app:testDebugUnitTest :app:assembleDebug`. The debug APK is `app/build/outputs/apk/debug/app-debug.apk`. On a disposable supported emulator, `./gradlew :app:connectedDebugAndroidTest` exercises the editor, search, discard and delete.
- **iPhone:** SwiftUI; minimum iOS 16. Open `ios/GrapseeNotes.xcodeproj` in Xcode and select an iPhone simulator. See [iOS development notes](ios/README.md). `cd ios && swift test` runs the storage and search tests without building an iPhone app.
- **CI:** The public-repository workflow defines two standard hosted jobs: Android unit tests and debug builds, plus Swift package tests and an unsigned iPhone simulator build. Android also assembles but does not run the instrumentation package. Ordinary pushes do not upload artifacts. To request a one-day debug APK artifact, explicitly select **Save one debug APK** on a manual run; artifact storage is subject to the organization’s allowance. Builds are not App Store or Play Store releases.

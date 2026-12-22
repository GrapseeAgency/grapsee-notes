# Grapsee Notes for iOS

This is a native SwiftUI first slice for iOS 16 or later. In Xcode, open
`GrapseeNotes.xcodeproj`, select the shared `GrapseeNotes` scheme and an iPhone
simulator, then run. The bundle identifier is `com.grapsee.notes`. There is no
account, analytics, network client, shared database, export, or cross-platform
file compatibility promise. No custom artwork or release assets are included.

The app owns a versioned JSON file in its Application Support directory. Writes
use Foundation's atomic replacement and iOS complete file protection. A read
failure disables editing and creation instead of making a new book over the
file. Successful edits retain the note ID. Only a successful write updates the
visible snapshot. This is single-window storage, not synchronization or a
cross-process transaction. Normal OS backup policies may apply.

For the same storage/search model used in the app, run `swift test` from this
directory with an already available Swift toolchain. The XCTest source covers
create/edit/delete with reopen, Unicode search, unreadable input, and stale
writes. The app scheme itself does not contain a runnable UIKit/XCUITest target.

On an isolated simulator, manually verify: empty launch; create and reopen a
note after terminating the app; edit and search by title and body; preserve
Bengali and emoji through save/reopen; cancel an edit both by keeping and
discarding changes; cancel deletion then confirm deletion; check large text and
VoiceOver labels. Test unreadable-file behavior only with synthetic data and a
disposable simulator. The source and these instructions are not evidence that
the app was built, run, or accessibility-tested.

import Foundation
import XCTest
@testable import NotesCore

final class NavigationTests: XCTestCase {
    func testMoreRemainsRootThroughRepeatedSelectionAndBack() {
        var state = NotesNavigationState()
        state.select(.more)
        XCTAssertEqual(state.root, .more)
        XCTAssertTrue(state.path.isEmpty)
        for _ in 0..<8 { state.select(.more) }
        XCTAssertEqual(state.root, .more)
        XCTAssertTrue(state.path.isEmpty)
        state.push(.expanded(.favorites))
        XCTAssertEqual(state.path, [.expanded(.favorites)])
        XCTAssertEqual(state.root, .more)
        state.push(.expanded(.favorites))
        XCTAssertEqual(state.path.count, 1)
        state.back()
        XCTAssertEqual(state.root, .more)
        XCTAssertTrue(state.path.isEmpty)
        state.select(.notes)
        XCTAssertEqual(state.root, .notes)
    }

    func testFolderDetailAndSearchBackPreserveActualUnderlyingDestination() {
        var state = NotesNavigationState()
        state.select(.folders)
        state.activeFolder = "research"
        let id = UUID()
        state.push(.expanded(.detail(id)))
        state.back()
        XCTAssertEqual(state.root, .folders)
        XCTAssertEqual(state.activeFolder, "research")
        state.back()
        XCTAssertEqual(state.root, .folders)
        XCTAssertNil(state.activeFolder)
        state.push(.expanded(.search))
        state.push(.folder("work"))
        state.push(.expanded(.detail(id)))
        state.back()
        XCTAssertEqual(state.path, [.expanded(.search), .folder("work")])
        state.back()
        XCTAssertEqual(state.path, [.expanded(.search)])
        state.select(.tags)
        XCTAssertEqual(state.root, .tags)
        XCTAssertTrue(state.path.isEmpty)
        state.select(.tags)
        XCTAssertEqual(state.root, .tags)
        state.select(.more)
        XCTAssertEqual(state.root, .more)
        XCTAssertTrue(state.path.isEmpty)
    }
}

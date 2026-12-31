import Foundation
import XCTest
@testable import NotesCore

final class PaperTextSizePreferenceTests:XCTestCase {
    func testAllExistingTextSizeChoicesAndLabelsRemainExact() {
        XCTAssertEqual(PaperTextSizePreference.allCases.map(\.rawValue),["system","standard","large","extraLarge"])
        XCTAssertEqual(PaperTextSizePreference.allCases.map(\.label),["System","Standard","Large","Extra large"])
        for choice in PaperTextSizePreference.allCases{XCTAssertEqual(PaperTextSizePreference.resolved(choice.rawValue),choice)}
        XCTAssertEqual(PaperTextSizePreference.resolved("\u{0000}"),.system)
    }
    func testUnknownPreferenceFallsBackWithoutWritingBackToStorage()throws {
        let suite="com.grapsee.notes.synthetic-text-size-"+UUID().uuidString
        let defaults=try XCTUnwrap(UserDefaults(suiteName:suite))
        defer{defaults.removePersistentDomain(forName:suite)}
        let key="grapsee.paper.textSize"
        for raw in ["","Large","unknown-future-choice","extra-large","999"]{
            defaults.set(raw,forKey:key)
            XCTAssertEqual(PaperTextSizePreference.resolved(try XCTUnwrap(defaults.string(forKey:key))),.system)
            XCTAssertEqual(defaults.string(forKey:key),raw)
        }
        defaults.removeObject(forKey:key)
        XCTAssertEqual(PaperTextSizePreference.resolved(defaults.string(forKey:key) ?? "system"),.system)
        XCTAssertNil(defaults.object(forKey:key))
    }
}

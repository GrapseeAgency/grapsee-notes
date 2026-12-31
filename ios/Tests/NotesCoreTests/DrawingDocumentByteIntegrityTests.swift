import Foundation
import XCTest
@testable import NotesCore

final class DrawingDocumentByteIntegrityTests:XCTestCase {
    private func replaceTitle(_ bytes:Data,with replacement:Data)throws->Data {
        let needle=Data("EXACT_TEST_TITLE".utf8)
        let range=try XCTUnwrap(bytes.range(of:needle))
        XCTAssertNil(bytes[range.upperBound...].range(of:needle))
        var result=bytes;result.replaceSubrange(range,with:replacement);return result
    }
    private func malformed(_ valid:Data)throws->[Data] {
        [try replaceTitle(valid,with:Data([0xc3,0x28])),
         try replaceTitle(valid,with:Data("\\ud83d".utf8)),
         Data("{\"title\":\"Other title\",".utf8)+valid.dropFirst(),
         Data("{\"t\\u0069tle\":\"Other title\",".utf8)+valid.dropFirst(),
         valid+Data([0]),valid+Data([0])+Data("{}".utf8),valid+Data("{}".utf8)]
    }
    func testValidLegacyUnicodeEscapesAndExistingByteBudgetRemainCompatible()throws {
        let document=DrawingDocument(title:"বসন্ত 🌊 \"a\" \\ path\n\u{0000}")
        let valid=try DrawingDocumentCodec.encode(document)
        let text=try XCTUnwrap(String(data:valid,encoding:.utf8))
        let escaped=Data(text.replacingOccurrences(of:"🌊",with:"\\ud83c\\udf0a").utf8)
        XCTAssertEqual(document.schemaVersion,1)
        XCTAssertEqual(try DrawingDocumentCodec.decode(valid),document)
        XCTAssertEqual(try DrawingDocumentCodec.decode(escaped),document)
        XCTAssertEqual(try DrawingDocumentCodec.encode(DrawingDocumentCodec.decode(valid)),valid)
        let exactLimit=valid+Data(repeating:32,count:DrawingDocumentCodec.maximumBytes-valid.count)
        XCTAssertEqual(try DrawingDocumentCodec.decode(exactLimit),document)
        XCTAssertThrowsError(try DrawingDocumentCodec.decode(exactLimit+Data([32])))
    }
    func testMalformedOriginalBytesCannotReplaceAnActualUnsavedCanvasOrSavedSource()throws {
        let document=DrawingDocument(title:"EXACT_TEST_TITLE")
        let valid=try DrawingDocumentCodec.encode(document)
        let directory=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        defer{try? FileManager.default.removeItem(at:directory)}
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        let path=directory.appendingPathComponent("notes.json")
        let store=FileNotesStore(url:path);var book=NotesBook(store:store);try book.reload()
        let saved=try book.saveDrawingEditorDraft(makeDrawingNoteDraft(document:document,original:nil))
        let durable=try Data(contentsOf:path)
        var engine=DrawingEngine(document:document)
        XCTAssertTrue(engine.begin(DrawingPoint(x:0.15,y:0.3)));engine.append(DrawingPoint(x:0.8,y:0.6));XCTAssertTrue(engine.end())
        let unsaved=engine.document;XCTAssertTrue(engine.canUndo);XCTAssertFalse(engine.canRedo)
        let source=directory.appendingPathComponent("selected.gdraw")
        for bad in try malformed(valid) {
            try bad.write(to:source);let exact=try Data(contentsOf:source)
            // Same actual decode-before-replacement sequence as native import.
            XCTAssertThrowsError(try engine.replaceDocument(DrawingDocumentCodec.decode(Data(contentsOf:source))))
            XCTAssertEqual(engine.document,unsaved);XCTAssertTrue(engine.canUndo);XCTAssertFalse(engine.canRedo)
            var corrupt=saved
            let prior=try XCTUnwrap(saved.attachments.first)
            corrupt.attachments=[NoteAttachment(id:prior.id,name:prior.name,data:exact,addedAt:prior.addedAt,sourceKind:prior.sourceKind)]
            XCTAssertThrowsError(try decodeDrawingNoteAttachment(corrupt.attachments[0]))
            // The actual update path must not discard an unreadable current attachment.
            XCTAssertThrowsError(try makeDrawingNoteDraft(document:unsaved,original:corrupt))
            XCTAssertEqual(try Data(contentsOf:source),exact);XCTAssertEqual(try Data(contentsOf:path),durable)
            var reopened=NotesBook(store:store);try reopened.reload();XCTAssertEqual(reopened.notes,[saved])
        }
        XCTAssertEqual(try decodeDrawingNoteAttachment(XCTUnwrap(saved.attachments.first)),document)
        XCTAssertTrue(engine.undo());XCTAssertEqual(engine.document,document)
    }
}

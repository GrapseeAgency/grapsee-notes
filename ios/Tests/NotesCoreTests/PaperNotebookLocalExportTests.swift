import Foundation
import XCTest
@testable import NotesCore

final class PaperNotebookLocalExportTests:XCTestCase {
    private var dir:URL!
    override func setUpWithError()throws{
        dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
    }
    override func tearDownWithError()throws{try FileManager.default.removeItem(at:dir)}
    private var source:URL{dir.appendingPathComponent("notes-v1.json")}
    // Existing Settings export-only bound, not a new notebook content limit.
    private let existingCopyLimit=64*1024*1024

    func testExactValidatedNotebookCopyIncludesDurableContentAndNeverChangesSource()throws{
        let store=FileNotesStore(url:source)
        var book=NotesBook(store:store);try book.reload()
        XCTAssertThrowsError(try store.validatedExportBytes(expected:book.snapshotValue,maximumBytes:existingCopyLimit)){
            XCTAssertEqual($0 as? PaperNotebookExportError,.noSavedNotebook)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath:source.path))
        let attachment=NoteAttachment(name:"Original.txt",data:Data("Synthetic private attachment".utf8))
        var draft=EditorDraft(note:nil,folderId:"work",kind:.note)
        draft.title="Keep actual";draft.body="বাংলা 🪴";draft.attachments=[attachment]
        let note=try book.saveEditorDraft(draft)
        var changed=EditorDraft(note:note,folderId:note.folderId,kind:note.kind)
        changed.body="Newer exact content"
        _=try book.saveEditorDraft(changed)
        let expected=book.snapshotValue,raw=try Data(contentsOf:source)
        XCTAssertEqual(try store.validatedExportBytes(expected:expected,maximumBytes:existingCopyLimit),raw)
        XCTAssertEqual(expected.notes.flatMap(\.attachments),[attachment])
        XCTAssertEqual(expected.revisions.count,1)
        XCTAssertThrowsError(try store.validatedExportBytes(expected:expected,maximumBytes:raw.count-1))
        XCTAssertEqual(try Data(contentsOf:source),raw)
        XCTAssertEqual(try store.snapshot(),expected)
        let copy=dir.appendingPathComponent("selected-notebook.json")
        try raw.write(to:copy)
        XCTAssertTrue(try verifyPaperNotebookCopy(at:copy,expected:raw))
        XCTAssertEqual(try inspectPaperNotebookCopy(at:copy,expected:raw),.verified)
        var altered=raw;altered[altered.startIndex] ^= 1
        try altered.write(to:copy)
        XCTAssertFalse(try verifyPaperNotebookCopy(at:copy,expected:raw))
        XCTAssertEqual(try inspectPaperNotebookCopy(at:copy,expected:raw),.different)
        XCTAssertEqual(try Data(contentsOf:copy),altered)
        XCTAssertEqual(try Data(contentsOf:source),raw)
    }

    func testStaleOrCorruptSameLengthSourceCannotBeExportedAndBytesStayUntouched()throws{
        let store=FileNotesStore(url:source)
        var book=NotesBook(store:store);try book.reload()
        let note=try book.save(id:nil,title:"Actual",body:"Original")
        let expected=book.snapshotValue
        let raw=try Data(contentsOf:source)
        var corrupt=raw;corrupt[corrupt.startIndex]=91
        XCTAssertEqual(corrupt.count,raw.count)
        try corrupt.write(to:source)
        XCTAssertThrowsError(try store.validatedExportBytes(expected:expected,maximumBytes:existingCopyLimit))
        XCTAssertEqual(try Data(contentsOf:source),corrupt)
        try raw.write(to:source)
        _=try book.save(id:note.id,title:"Actual",body:"Different saved text")
        let updated=try Data(contentsOf:source)
        XCTAssertThrowsError(try store.validatedExportBytes(expected:expected,maximumBytes:existingCopyLimit)){
            XCTAssertEqual($0 as? NotesError,.changedOnDisk)
        }
        XCTAssertEqual(try store.validatedExportBytes(expected:book.snapshotValue,maximumBytes:existingCopyLimit),updated)
        XCTAssertEqual(try Data(contentsOf:source),updated)
    }

    func testExportLifecycleRejectsStaleTapCancellationCompletionAndReadback()throws{
        var flow=PaperNotebookExportLifecycle()
        let oldTap=flow.actionOwner,first=try XCTUnwrap(flow.begin(renderedOwner:oldTap))
        XCTAssertTrue(flow.prepared(first))
        XCTAssertTrue(flow.finish(.presenting(first))) // real cancellation/no receipt
        let freshTap=flow.actionOwner,second=try XCTUnwrap(flow.begin(renderedOwner:freshTap))
        XCTAssertNil(flow.begin(renderedOwner:oldTap))
        XCTAssertFalse(flow.prepared(first));XCTAssertFalse(flow.verify(first))
        XCTAssertFalse(flow.finish(.presenting(first)))
        XCTAssertTrue(flow.prepared(second));XCTAssertTrue(flow.verify(second))
        XCTAssertFalse(flow.finish(.presenting(second))) // old binding/cancel callback
        XCTAssertFalse(flow.finish(.verifying(first)))
        XCTAssertTrue(flow.finish(.verifying(second)))
        let last=try XCTUnwrap(flow.begin(renderedOwner:flow.actionOwner))
        flow.invalidate() // route dismissed
        XCTAssertFalse(flow.prepared(last));XCTAssertFalse(flow.finish(.preparing(last)))
        XCTAssertEqual(flow.phase,.idle)
    }

    func testReadbackUnavailableOversizeOrSymbolicLinkCannotClaimVerified()throws{
        let bytes=Data("Actual selected copy".utf8)
        let copy=dir.appendingPathComponent("selected.json")
        XCTAssertFalse(try verifyPaperNotebookCopy(at:copy,expected:bytes))
        XCTAssertEqual(try inspectPaperNotebookCopy(at:copy,expected:bytes),.unavailable)
        try (bytes+Data([0])).write(to:copy)
        XCTAssertThrowsError(try verifyPaperNotebookCopy(at:copy,expected:bytes))
        try FileManager.default.removeItem(at:copy)
        let actual=dir.appendingPathComponent("actual.json")
        try bytes.write(to:actual)
        try FileManager.default.createSymbolicLink(at:copy,withDestinationURL:actual)
        XCTAssertThrowsError(try verifyPaperNotebookCopy(at:copy,expected:bytes))
        XCTAssertEqual(try Data(contentsOf:actual),bytes)
    }
}

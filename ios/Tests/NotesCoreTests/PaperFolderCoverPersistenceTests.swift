import Foundation
import XCTest
@testable import NotesCore

final class PaperFolderCoverPersistenceTests:XCTestCase {
    private let photo = NoteCoverImage(data:Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAYAAAD0In+KAAAADklEQVR4nGP4IKLxH4QBE0sEV4QcGWEAAAAASUVORK5CYII=")!,width:2,height:1)
    private func version(_ url:URL)throws->Int {
        try XCTUnwrap((JSONSerialization.jsonObject(with:Data(contentsOf:url)) as? [String:Any])?["version"] as? Int)
    }
    private func update(_ book:inout NotesBook,_ f:NoteFolder,parentId:String?,illustration:Int?,pinned:Bool,custom:NoteCoverImage?)throws{
        try book.updateFolder(id:f.id,name:f.name,color:f.color,icon:f.icon,description:f.description,cover:f.cover,
                              paperIllustration:illustration,pinned:pinned,parentId:parentId,customCover:custom)
    }

    func testFolderRoundtripPinnedHierarchyPhotoAndLegacyFields()throws{
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:dir)}
        let store=FileNotesStore(url:dir.appendingPathComponent("book.json"))
        var book=NotesBook(store:store);try book.reload()
        let original=try book.createFolder(name:"Archive desk",color:3,icon:4,description:"Keep original",cover:2)
        XCTAssertEqual(try version(store.url),6)
        let note=try book.save(id:nil,title:"Real note",body:"Bengali বসন্ত",folderId:original.id,assignFolder:true)
        try update(&book,original,parentId:nil,illustration:8,pinned:true,custom:nil)
        let decorated=try XCTUnwrap(book.folders.first{$0.id==original.id})
        XCTAssertEqual(decorated.art,original.art);XCTAssertEqual(decorated.cover,original.cover)
        XCTAssertEqual(decorated.icon,original.icon);XCTAssertEqual(decorated.color,original.color)
        XCTAssertEqual(decorated.description,original.description)
        XCTAssertEqual(try version(store.url),7)
        let child=try book.createFolder(name:"Child",color:2,icon:5,description:"Private local photo",parentId:original.id,customCover:photo)
        XCTAssertEqual(child.customCover,photo)
        XCTAssertEqual(orderedChildFolders(book.folders).first?.id,original.id)
        XCTAssertEqual(orderedChildFolders(book.folders,parentId:original.id),[child])
        XCTAssertEqual(folderDescendantIDs(book.folders,rootID:original.id),Set([child.id]))
        var reopened=NotesBook(store:store);try reopened.reload()
        XCTAssertEqual(reopened.folders,book.folders);XCTAssertEqual(reopened.notes,[note])
        try update(&reopened,child,parentId:nil,illustration:1,pinned:false,custom:nil)
        let moved=try XCTUnwrap(reopened.folders.first{$0.id==child.id})
        XCTAssertNil(moved.parentId);XCTAssertEqual(moved.paperIllustration,1)
        try update(&reopened,moved,parentId:nil,illustration:nil,pinned:false,custom:nil)
        try update(&reopened,decorated,parentId:nil,illustration:nil,pinned:false,custom:nil)
        XCTAssertEqual(try version(store.url),6)
        XCTAssertEqual(reopened.folders.first{$0.id==original.id},original)
        XCTAssertEqual(try store.read(),[note])
    }

    func testInvalidCyclesParentCoverAndNonemptyDeleteAreAtomic()throws{
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:dir)}
        let store=FileNotesStore(url:dir.appendingPathComponent("book.json"))
        var book=NotesBook(store:store);try book.reload()
        let p=try book.createFolder(name:"Parent",paperIllustration:0)
        let c=try book.createFolder(name:"Child",parentId:p.id)
        let bytes=try Data(contentsOf:store.url)
        XCTAssertThrowsError(try update(&book,p,parentId:c.id,illustration:0,pinned:false,custom:nil))
        XCTAssertThrowsError(try update(&book,p,parentId:p.id,illustration:0,pinned:false,custom:nil))
        XCTAssertThrowsError(try update(&book,c,parentId:"missing",illustration:nil,pinned:false,custom:nil))
        XCTAssertThrowsError(try update(&book,c,parentId:nil,illustration:9,pinned:false,custom:nil))
        XCTAssertThrowsError(try update(&book,c,parentId:nil,illustration:0,pinned:false,custom:photo))
        XCTAssertThrowsError(try book.deleteEmptyFolder(id:p.id))
        XCTAssertEqual(try Data(contentsOf:store.url),bytes)
        var stale=book
        let n=try book.save(id:nil,title:"Keep note",body:"Keep body",folderId:c.id,assignFolder:true)
        try book.setNoteMetadata(id:n.id,archived:true)
        let saved=try Data(contentsOf:store.url)
        XCTAssertThrowsError(try book.deleteEmptyFolder(id:c.id))
        XCTAssertThrowsError(try update(&stale,c,parentId:nil,illustration:nil,pinned:false,custom:nil))
        XCTAssertEqual(try Data(contentsOf:store.url),saved)
        let leaf=try book.createFolder(name:"Empty leaf")
        try book.deleteEmptyFolder(id:leaf.id)
        XCTAssertFalse(book.folders.contains{$0.id==leaf.id})
        XCTAssertEqual(book.notes.first?.id,n.id)
    }

    func testAllOldNotebookVersionsReadOnlyAndNormalEditV6()throws{
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:dir)}
        let store=FileNotesStore(url:dir.appendingPathComponent("book.json"))
        var book=NotesBook(store:store);try book.reload()
        let n=try book.save(id:nil,title:"Keep old title",body:"Exact old body")
        let full=try Data(contentsOf:store.url)
        for v in 1...6 {
            var root=try XCTUnwrap(JSONSerialization.jsonObject(with:full) as? [String:Any])
            root["version"]=v
            if v==1{root.removeValue(forKey:"folders")}
            if v<3{for key in ["tags","collections","recentSearches"]{root.removeValue(forKey:key)}}
            let raw=try JSONSerialization.data(withJSONObject:root,options:[.sortedKeys])
            try raw.write(to:store.url,options:.atomic)
            let old=try store.snapshot()
            XCTAssertEqual(old.notes,[n]);XCTAssertEqual(old.folders,NoteFolder.starters)
            XCTAssertTrue(old.folders.allSatisfy{!$0.hasPaperMetadata})
            XCTAssertNil(old.notes.first?.paperCoverIndex)
            XCTAssertEqual(try Data(contentsOf:store.url),raw)
            var reopened=NotesBook(store:store);try reopened.reload()
            _=try reopened.createFolder(name:"Normal folder")
            XCTAssertEqual(try version(store.url),6)
            XCTAssertEqual(try store.read(),[n])
        }
    }

    func testProtectiveVersionAndCorruptHierarchyFailClosed()throws{
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:dir)}
        let store=FileNotesStore(url:dir.appendingPathComponent("book.json"))
        var book=NotesBook(store:store);try book.reload()
        _=try book.createFolder(name:"Paper",paperIllustration:8,pinned:true)
        let full=try Data(contentsOf:store.url)
        for mutation in 0..<4 {
            var root=try XCTUnwrap(JSONSerialization.jsonObject(with:full) as? [String:Any])
            var folders=try XCTUnwrap(root["folders"] as? [[String:Any]])
            switch mutation {
            case 0:root["version"]=6
            case 1:folders[folders.count-1]["parentId"]="missing"
            case 2:folders[folders.count-1]["pinned"]="true"
            default:folders[folders.count-1]["paperIllustration"]=9
            }
            root["folders"]=folders
            let raw=try JSONSerialization.data(withJSONObject:root,options:[.sortedKeys])
            try raw.write(to:store.url,options:.atomic)
            XCTAssertThrowsError(try store.snapshot())
            XCTAssertThrowsError(try book.createFolder(name:"Never replace unreadable"))
            XCTAssertEqual(try Data(contentsOf:store.url),raw)
        }
    }

    func testPaperCoverCheckpointUndoCommitAndOriginalProtection()throws{
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:dir)}
        let store=FileNotesStore(url:dir.appendingPathComponent("book.json"))
        let drafts=EditorDraftStore(url:dir.appendingPathComponent("draft.json"))
        let handoffs=EditorMediaCheckpointStore(url:dir.appendingPathComponent("handoff.json"))
        var book=NotesBook(store:store);try book.reload()
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note);draft.title="Cover";draft.body="Keep exact content"
        XCTAssertTrue(draft.selectArtwork(19))
        let original=draft
        try drafts.save(draft,expected:nil)
        XCTAssertEqual(try version(drafts.url),4)
        XCTAssertTrue(draft.selectPaperCover(2));XCTAssertNil(draft.artworkIndex);XCTAssertNil(draft.customCover)
        XCTAssertFalse(draft.selectPaperCover(paperNoteCoverCount))
        let selected=draft
        var history=EditorHistory(original);history.replace(selected);history.undo()
        XCTAssertEqual(history.current,original);history.redo();XCTAssertEqual(history.current,selected)
        try drafts.save(selected,expected:original)
        XCTAssertEqual(try version(drafts.url),5);XCTAssertEqual(try drafts.read(),selected)
        let checkpoint=EditorMediaCheckpoint(kind:.cover,draft:selected,previousSavedDraft:original)
        try handoffs.save(checkpoint,expected:nil)
        XCTAssertEqual(try version(handoffs.url),4);XCTAssertEqual(try handoffs.read(),checkpoint)
        let note=try book.saveEditorDraft(selected)
        XCTAssertEqual(note.paperCoverIndex,2);XCTAssertEqual(try version(store.url),7)
        let bytes=try Data(contentsOf:store.url)
        XCTAssertEqual(try book.saveEditorDraft(selected),note)
        XCTAssertEqual(try Data(contentsOf:store.url),bytes)
        var stale=selected;XCTAssertTrue(stale.selectPaperCover(1))
        XCTAssertThrowsError(try book.saveEditorDraft(stale))
        var edit=EditorDraft(note:note,folderId:nil,kind:.note)
        XCTAssertEqual(edit.paperCoverIndex,2)
        XCTAssertTrue(edit.setCustomCover(photo));XCTAssertNil(edit.paperCoverIndex)
        try drafts.save(edit,expected:selected)
        XCTAssertEqual(try version(drafts.url),5) // original still carries Paper metadata
        let raw=try Data(contentsOf:drafts.url)
        var downgraded=try XCTUnwrap(JSONSerialization.jsonObject(with:raw) as? [String:Any])
        downgraded["version"]=4
        try JSONSerialization.data(withJSONObject:downgraded).write(to:drafts.url,options:.atomic)
        XCTAssertThrowsError(try drafts.read())
        try raw.write(to:drafts.url,options:.atomic)
        let reset=try book.saveEditorDraft(edit)
        XCTAssertNil(reset.paperCoverIndex);XCTAssertEqual(reset.customCover,photo)
        XCTAssertEqual(try version(store.url),10);XCTAssertEqual(reset.body,note.body)
        XCTAssertEqual(book.revisions.first?.note,note)
        XCTAssertEqual(reset.id,note.id)
    }
}

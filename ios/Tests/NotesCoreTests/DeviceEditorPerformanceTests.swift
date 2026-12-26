import Foundation
import XCTest
@testable import NotesCore

final class DeviceEditorPerformanceTests: XCTestCase {
    func testMeasuredLongFormattedNoteKeystrokeCore() {
        let line="A countryside paragraph with Bengali বাংলা and repeatable text.\n"
        let count=180
        let body=String(repeating:line,count:count)
        let width=line.utf16.count
        var runs:[RichRun]=[]
        for index in 0..<count {
            let start=index*width
            runs.append(RichRun(start:start,end:start+width,key:"align",value:index.isMultiple(of:2) ? "left":"center"))
            runs.append(RichRun(start:start,end:start+12,key:"bold",value:"true"))
            runs.append(RichRun(start:start+15,end:start+25,key:"color",value:"#F87171"))
        }
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note)
        draft.body=body
        draft.richRuns=RichTextCore.normalized(runs)
        draft.selection=NSRange(location:body.utf16.count-1,length:0)
        var history=EditorHistory(draft)
        var samples:[Double]=[]
        for _ in 0..<12 {
            let begin=DispatchTime.now().uptimeNanoseconds
            let pos=draft.selection.location
            let next=(draft.body as NSString).replacingCharacters(in:NSRange(location:pos,length:0),with:"x")
            draft.replaceText(next,replacing:NSRange(location:pos,length:0))
            history.replace(draft)
            samples.append(Double(DispatchTime.now().uptimeNanoseconds-begin)/1_000_000)
        }
        let sorted=samples.sorted()
        print("CORE_STRESS lengthUTF16=\(body.utf16.count) paragraphs=\(count) initialRuns=\(runs.count) edits=\(samples.count) medianMS=\(sorted[sorted.count/2]) maxMS=\(sorted.last!) totalMS=\(samples.reduce(0,+))")
        XCTAssertEqual(history.current.body.utf16.count,body.utf16.count+12)
        XCTAssertTrue(RichTextCore.valid(body:history.current.body,version:history.current.richVersion,runs:history.current.richRuns))
        XCTAssertTrue(RichTextCore.covers(history.current.richRuns,key:"bold",value:"true",range:NSRange(location:0,length:12)))
        history.undo();XCTAssertEqual(history.current.body.utf16.count,body.utf16.count+11)
    }

    func testHeadingAndBoldReturnStartsPlainParagraph() {
        for style in ["heading","bold"] {
            var draft=EditorDraft(note:nil,folderId:nil,kind:.note)
            draft.replaceText("Heading")
            draft.selection=NSRange(location:0,length:7)
            XCTAssertTrue(draft.applyCommand(key:style,value:style=="heading" ? "2":"true"))
            draft.selection=NSRange(location:7,length:0)
            draft.replaceText("Heading\n",replacing:NSRange(location:7,length:0))
            draft.replaceText("Heading\nPlain",replacing:NSRange(location:8,length:0))
            XCTAssertFalse(RichTextCore.covers(draft.richRuns,key:style,value:style=="heading" ? "2":"true",range:NSRange(location:8,length:5)),style)
            XCTAssertTrue(RichTextCore.covers(draft.richRuns,key:style,value:style=="heading" ? "2":"true",range:NSRange(location:0,length:7)),style)
        }
    }

    func testRealChecklistTaskReturnEmptyExitAndOrderedProsePersistExactly() throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? FileManager.default.removeItem(at:dir)}
        let store=FileNotesStore(url:dir.appendingPathComponent("notes.json"))
        var book=NotesBook(store:store);try book.reload()
        var draft=try book.makeEditorDraft(note:nil,folderId:nil,initialCollectionID:nil,kind:.checklist)
        draft.body="Before\n- [x] AlphaBeta\nAfter\n- [ ] Last"
        let task=draft.blocks[1]
        draft.selection=NSRange(location:task.textRange.location+5,length:4)
        draft.format(.bold)
        var history=EditorHistory(draft)
        let caret=try XCTUnwrap(draft.enterChecklistTask(1,selection:NSRange(location:5,length:0)))
        XCTAssertEqual(draft.blocks.map(\.text),["Before","Alpha","Beta","After","Last"])
        XCTAssertEqual(draft.blocks.map(\.checked),[nil,true,false,nil,false])
        XCTAssertEqual(caret,draft.blocks[2].textRange.location)
        XCTAssertTrue(RichTextCore.covers(draft.richRuns,key:"bold",value:"true",range:draft.blocks[2].textRange))
        history.replace(draft);history.undo()
        XCTAssertEqual(history.current.blocks[1].text,"AlphaBeta")
        history.redo();XCTAssertEqual(history.current.blocks[2].text,"Beta")
        _=draft.enterChecklistTask(2,selection:NSRange(location:4,length:0))
        XCTAssertEqual(draft.blocks[3].checked,false)
        XCTAssertEqual(draft.blocks[3].text,"")
        let proseCaret=try XCTUnwrap(draft.enterChecklistTask(3,selection:NSRange(location:0,length:0)))
        XCTAssertNil(draft.blocks[3].checked)
        XCTAssertEqual(proseCaret,draft.blocks[3].textRange.location)
        draft.editProseBlock(3,text:"- [ ] Literal, not task",replacing:NSRange(location:0,length:0))
        XCTAssertNil(draft.blocks[3].checked)
        XCTAssertEqual(draft.blocks[3].text,"- [ ] Literal, not task")
        let split=try XCTUnwrap(draft.enterChecklistProse(3,selection:NSRange(location:6,length:0)))
        XCTAssertNil(draft.blocks[3].checked);XCTAssertNil(draft.blocks[4].checked)
        XCTAssertEqual(split,draft.blocks[4].textRange.location)
        XCTAssertEqual(draft.blocks.suffix(2).map(\.text),["After","Last"])
        XCTAssertTrue(draft.validStructure)
        let saved=try book.saveEditorDraft(draft)
        var reopened=NotesBook(store:store);try reopened.reload()
        let loaded=try reopened.makeEditorDraft(note:reopened.notes.first,folderId:nil,initialCollectionID:nil,kind:.checklist)
        XCTAssertEqual(loaded.body,draft.body)
        XCTAssertEqual(loaded.richRuns,draft.richRuns)
        XCTAssertEqual(loaded.blocks,draft.blocks)
        XCTAssertEqual(saved.body,draft.body)
    }

    func testHeadingNormalTypingAfterReopenAndBeforeExistingSeparator() {
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note)
        draft.replaceText("Heading\nFollowing")
        draft.selection=NSRange(location:0,length:7)
        draft.format(.heading)
        draft.selection=NSRange(location:7,length:0)
        draft.replaceText("Heading\n\nFollowing",replacing:NSRange(location:7,length:0))
        draft.replaceText("Heading\nPlain\nFollowing",replacing:NSRange(location:8,length:0))
        XCTAssertFalse(RichTextCore.covers(draft.richRuns,key:"heading",value:"2",range:NSRange(location:8,length:5)))
        var trailing=EditorDraft(note:nil,folderId:nil,kind:.note)
        trailing.replaceText("Heading");trailing.selection=NSRange(location:0,length:7);trailing.format(.heading)
        trailing.selection=NSRange(location:7,length:0)
        trailing.replaceText("Heading\n",replacing:NSRange(location:7,length:0))
        let saved=Note(id:trailing.id,title:"Title",body:trailing.body,updatedAt:Date(),richVersion:1,richRuns:trailing.richRuns)
        var reopened=EditorDraft(note:saved,folderId:nil,kind:.note)
        reopened.selection=NSRange(location:8,length:0)
        reopened.replaceText("Heading\nPlain",replacing:NSRange(location:8,length:0))
        XCTAssertFalse(RichTextCore.covers(reopened.richRuns,key:"heading",value:"2",range:NSRange(location:8,length:5)))
    }

    func testExplicitEmptyTaskAndTrailingProseRemainIndependent() throws {
        var draft=EditorDraft(note:nil,folderId:nil,kind:.checklist)
        draft.addTask("First")
        _=draft.appendChecklistProse()
        let newCaret=try XCTUnwrap(draft.appendChecklistTask())
        XCTAssertEqual(draft.blocks.map(\.checked),[false,nil,false])
        XCTAssertEqual(newCaret,draft.blocks[2].textRange.location)
        _=draft.enterChecklistTask(2,selection:NSRange(location:0,length:0))
        XCTAssertEqual(draft.blocks.map(\.checked),[false,nil,nil])
        draft.editProseBlock(2,text:"Plain after tasks",replacing:NSRange(location:0,length:0))
        XCTAssertEqual(draft.blocks.map(\.text),["First","","Plain after tasks"])
    }

    func testOptimizedRangeProjectionMatchesSlowReferenceAcrossUnicodeEdits() {
        // Reproduce the old alignment/canonicalization algorithm in tests
        // only, checking the faster sweep gives identical span results.
        func slow(old:String,new:String,runs:[RichRun],start:Int,oldEnd:Int,newEnd:Int,typing:[String:String])->[RichRun] {
            let delta=newEnd-oldEnd
            var next:[RichRun]=[]
            for run in runs {
                if run.start<start {next.append(RichRun(start:run.start,end:min(run.end,start),key:run.key,value:run.value))}
                if run.end>oldEnd {next.append(RichRun(start:max(run.start,oldEnd)+delta,end:run.end+delta,key:run.key,value:run.value))}
            }
            if newEnd>start {
                var styles=RichTextCore.styles(at:start,body:old,runs:runs)
                for (key,value) in typing {
                    if value.isEmpty{styles.removeValue(forKey:key)}
                    else if let canonical=RichTextCore.canonicalValue(key:key,value:value){styles[key]=canonical}
                }
                for (key,value) in styles {
                    next=RichTextCore.apply(next,key:key,value:value,range:NSRange(location:start,length:newEnd-start))
                }
            }
            var aligned:[RichRun]=[]
            for run in RichTextCore.normalized(next) where run.start>=0 && run.end<=new.utf16.count && run.end>run.start {
                aligned=RichTextCore.apply(aligned,key:run.key,value:run.value,range:RichTextCore.clamped(run.range,in:new))
            }
            let source=new as NSString
            let block=aligned.filter{RichTextCore.paragraphKeys.contains($0.key)}
            var result=aligned.filter{!RichTextCore.paragraphKeys.contains($0.key)}
            var position=0
            while position<source.length {
                let paragraph=source.lineRange(for:NSRange(location:position,length:0)),end=NSMaxRange(paragraph)
                guard end>position else{break}
                for key in RichTextCore.paragraphKeys {
                    if let chosen=block.filter({$0.key==key && $0.start<end && $0.end>paragraph.location}).sorted(by:{$0.start<$1.start}).first {
                        result.append(RichRun(start:paragraph.location,end:end,key:key,value:chosen.value))
                    }
                }
                position=end
            }
            return RichTextCore.normalized(result)
        }
        let bodies=["aa aa\nBeta", "বাংলা 🌙\nCafé", "A👩🏽‍💻B\nCafe\u{301}","AB\nCD"]
        for body in bodies {
            let ns=body as NSString
            var runs:[RichRun]=[]
            var offset=0,index=0
            for scalar in body {
                let width=String(scalar).utf16.count
                runs.append(RichRun(start:offset,end:offset+width,key:"color",value:index.isMultiple(of:2) ? "#F87171":"#64748B"))
                offset+=width;index+=1
            }
            let paragraph=ns.lineRange(for:NSRange(location:0,length:0))
            runs.append(RichRun(start:paragraph.location,end:NSMaxRange(paragraph),key:"heading",value:"2"))
            runs=RichTextCore.normalized(runs)
            let boundaries=Array(body.indices.map{$0.utf16Offset(in:body)})+[body.utf16.count]
            for start in boundaries {
                let stop=boundaries.first(where:{$0>start}) ?? start
                for (length,replacement) in [(0,"x"),(0,"◌"),(0,"\u{301}"),(0,"\n"),(stop-start,""),(stop-start,"🌿")] {
                    let new=ns.replacingCharacters(in:NSRange(location:start,length:length),with:replacement)
                    let expected=slow(old:body,new:new,runs:runs,start:start,oldEnd:start+length,newEnd:start+replacement.utf16.count,typing:[:])
                    let actual=RichTextCore.replaceRange(old:body,new:new,runs:runs,start:start,oldEnd:start+length,newEnd:start+replacement.utf16.count)
                    XCTAssertEqual(actual,expected,"body=\(body) start=\(start) length=\(length) insert=\(replacement)")
                }
            }
        }
    }

    func testTrailingEmptyListExitRemainsPlainWhenSavedAndOtherTextEdited() {
        var draft=EditorDraft(note:nil,folderId:nil,kind:.note)
        draft.replaceText("List")
        draft.selection=NSRange(location:0,length:4);draft.format(.bullet)
        draft.selection=NSRange(location:4,length:0)
        draft.replaceText("List\n",replacing:NSRange(location:4,length:0))
        XCTAssertTrue(draft.handleBlockInput(range:draft.selection,replacement:"\n"))
        XCTAssertEqual(draft.body,"List\n")
        XCTAssertFalse(RichTextCore.covers(draft.richRuns,key:"list",value:"bullet",range:NSRange(location:4,length:1)))
        let saved=Note(id:draft.id,title:"Title",body:draft.body,updatedAt:Date(),richVersion:1,richRuns:draft.richRuns)
        var reopened=EditorDraft(note:saved,folderId:nil,kind:.note)
        reopened.selection=NSRange(location:2,length:0)
        reopened.replaceText("Lixst\n",replacing:NSRange(location:2,length:0))
        XCTAssertFalse(RichTextCore.covers(reopened.richRuns,key:"list",value:"bullet",range:NSRange(location:5,length:1)))
        reopened.selection=NSRange(location:6,length:0)
        reopened.replaceText("Lixst\nPlain",replacing:NSRange(location:6,length:0))
        XCTAssertFalse(RichTextCore.covers(reopened.richRuns,key:"list",value:"bullet",range:NSRange(location:6,length:5)))
        XCTAssertTrue(RichTextCore.covers(reopened.richRuns,key:"list",value:"bullet",range:NSRange(location:0,length:5)))
        // Code blocks retain genuine blank lines rather than consuming Return.
        var code=EditorDraft(note:nil,folderId:nil,kind:.note)
        code.replaceText("code")
        code.selection=NSRange(location:0,length:4);code.applyStyle(key:"code-block",value:"true")
        code.selection=NSRange(location:4,length:0)
        code.replaceText("code\n",replacing:NSRange(location:4,length:0))
        XCTAssertFalse(code.handleBlockInput(range:code.selection,replacement:"\n"))
    }
}

import XCTest
@testable import NotesCore
final class PaperCompanionUnicodeTests:XCTestCase{
 func testManualControlBoundaryAndGraphemePreview(){
  let bengali="ক্ষি",joined="👩‍🔬",nonJoin="ক্‌ষ"
  XCTAssertTrue(PaperDeskManual(label:bengali,value:joined,detail:nonJoin).valid)
  XCTAssertFalse(PaperDeskManual(label:"bad\nlabel").valid)
  XCTAssertFalse(PaperDeskManual(value:"bad\u{0085}value").valid)
  XCTAssertFalse(PaperDeskManual(detail:"bad\u{007f}detail").valid)
  XCTAssertTrue(PaperDeskManual(value:String(repeating:"x",count:200)).valid)
  XCTAssertFalse(PaperDeskManual(value:String(repeating:"x",count:201)).valid)
  XCTAssertFalse(PaperDeskManual(label:String(repeating:joined,count:13)).valid)
  let preserved=String(repeating:bengali+joined,count:100)
  XCTAssertEqual(preserved.count,200)
  XCTAssertEqual(paperCompanionExcerptText(preserved+joined),preserved)
  XCTAssertEqual(paperCompanionExcerptText("  "+bengali+"\n\t"+joined+"  "),bengali+" "+joined)
 }
}

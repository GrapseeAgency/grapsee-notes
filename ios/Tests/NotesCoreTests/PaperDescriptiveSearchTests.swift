import Foundation
import XCTest
@testable import NotesCore
final class PaperDescriptiveSearchTests:XCTestCase {
 private var base:URL{URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("App/PaperAssets")}
 func testExactSourceCoverFacetsAndIdentityBoundRank()throws{
  let data=try Data(contentsOf:base.appendingPathComponent("paper-asset-search-metadata-v1.json"))
  XCTAssertEqual(paperAssetSHA256(data),"624c53ee902e0209d7bcab91d40458dbb714af3645fa5431861b323744d265a5")
  let h=try PaperSearchHints.decode(data)
  let cv=h.rows.filter{$0.key.hasPrefix("covers:cv-")};XCTAssertEqual(cv.count,2000)
  let rows=cv.map{id,r in PaperHQCoverRow(id:id,title:r.terms.first ?? id,sha:r.sha,type:"webp",width:1800,height:2000,byteCount:1)}
  let byCategory=Dictionary(grouping:rows){PaperAssetCatalogStore.originalCategory($0,hints:h)}
  XCTAssertEqual(byCategory.keys.count,11)
  XCTAssertEqual(byCategory["Landscapes"]?.count,750)
  for name in ["Garden diary","At the desk","Café morning","Woodland friends","By the sea","Travellers’ club","Seasons & festivals","Moon & magic","After school","Little home"]{XCTAssertEqual(byCategory[name]?.count,125)}
  let garden=try XCTUnwrap(byCategory["Garden diary"]?.first)
  let stale=PaperHQCoverRow(id:garden.id,title:garden.title,sha:String(repeating:"0",count:64),type:garden.type,width:garden.width,height:garden.height,byteCount:garden.byteCount)
  XCTAssertEqual(PaperAssetCatalogStore.originalCategory(stale,hints:h),"covers")
  let other=try XCTUnwrap(h.rows["paper02:c01"])
  let sample=PaperHQCoverRow(id:"paper02:c01",title:other.terms[0],sha:other.sha,type:"png",width:1800,height:2000,byteCount:1)
  XCTAssertEqual(PaperAssetCatalogStore.originalCategory(sample,hints:h),"notebook-covers")
  let allowed=Set(byCategory["Garden diary"]!.map(\.id)),index=PaperAssetCatalogStore.coverOriginalSearch(rows,hints:h)
  let ranked=index.find("garden",role:"cover",category:nil).map(\.id).filter(allowed.contains)
  XCTAssertFalse(ranked.isEmpty);XCTAssertEqual(Set(ranked),allowed)
 }
 func testGroundedDhakaCoverIdentityAndCategory()throws{
  let data=try Data(contentsOf:base.appendingPathComponent("paper-asset-search-metadata-v1.json")),h=try PaperSearchHints.decode(data)
  let cover=PaperHQCoverRow(id:"paper18:gp18-c12",title:"On the roof in Dhaka",sha:"0f4d9a421e10d5fdf0a0edfefbb7652d2957f561bebcc2471f4d5ee1cec7d6fc",type:"png",width:1800,height:2000,byteCount:8104777)
  let hint=try XCTUnwrap(h.rows[cover.id]);XCTAssertEqual(hint.sha,cover.sha)
  XCTAssertEqual(hint.terms,["On the roof in Dhaka","Painted journeys","Covers","rooftop","Bangladesh"])
  XCTAssertEqual(hint.roles,Set(["cover"]));XCTAssertEqual(hint.category,"notebook-covers")
  let index=PaperAssetCatalogStore.coverOriginalSearch([cover],hints:h)
  XCTAssertEqual(index.find("rooftop in Bangladesh",role:"cover",category:nil).map(\.id),[cover.id])
  XCTAssertEqual(index.find("roof Bangladesh",role:"cover",category:"notebook-covers").map(\.id),[cover.id])
  XCTAssertEqual(index.find("rooftop Dhaka",role:"cover",category:nil).map(\.id),[cover.id])
  XCTAssertTrue(index.find("rooftop in Bangladesh",role:"sticker",category:nil).isEmpty)
  XCTAssertTrue(index.find("rooftop in Bangladesh",role:"cover",category:"stationery").isEmpty)
  XCTAssertTrue(index.find("rooftop in Nepal",role:"cover",category:nil).isEmpty)
  let stale=PaperHQCoverRow(id:cover.id,title:cover.title,sha:String(repeating:"0",count:64),type:cover.type,width:cover.width,height:cover.height,byteCount:cover.byteCount)
  XCTAssertTrue(PaperAssetCatalogStore.coverOriginalSearch([stale],hints:h).find("rooftop in Bangladesh",role:"cover",category:nil).isEmpty)
 }
 func testRealStarterDescriptionAndIdentityIsolation()throws{
  let data=try Data(contentsOf:base.appendingPathComponent("paper-asset-search-metadata-v1.json")),h=try PaperSearchHints.decode(data)
  XCTAssertEqual(h.rows.count,20851)
  let raw=try JSONSerialization.jsonObject(with:Data(contentsOf:base.appendingPathComponent("starter/manifest.json"))) as! [String:Any]
  let entries=try JSONDecoder().decode([PaperAssetEntry].self,from:JSONSerialization.data(withJSONObject:raw["entries"]!));let s=PaperAssetCatalogSnapshot(items:entries,packs:[],hints:h)
  let kitty=try XCTUnwrap(s.search("snowbaording kitty",role:"sticker").first)
  XCTAssertEqual(kitty.title,"Snowboarding kitten");XCTAssertEqual(s.search("স্নোবোর্ডিং বিড়াল",role:"sticker").first?.id,kitty.id)
  XCTAssertEqual(s.search("balcony cafe",role:"folder").map(\.id),s.search("CAFÉ balcony",role:"folder").map(\.id))
  XCTAssertFalse(s.search("balcony cafe",role:"folder").isEmpty);XCTAssertTrue(s.search("snowboarding kitten",role:"cover").isEmpty)
  XCTAssertTrue(s.search("qzxv wvvj").isEmpty)
  let a=PaperAssetEntry(id:kitty.id,title:"An untouched note",category:kitty.category,roles:kitty.roles,sourceSHA256:String(repeating:"a",count:64),sourceName:"Local handdrawn",sha256:kitty.sha256,width:kitty.width,height:kitty.height,byteCount:kitty.byteCount)
  XCTAssertTrue(PaperAssetCatalogSnapshot(items:[a],packs:[],hints:h).search("snowboarding").isEmpty)
  XCTAssertThrowsError(try PaperSearchHints.decode(Data("{\"version\":1,\"version\":1}".utf8)))
 }
}

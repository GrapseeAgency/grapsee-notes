import XCTest
@testable import NotesCore

final class AdvancedObjPreviewTests:XCTestCase{
    func testCubeSurfacesRealDepthAndProjection()throws{
        let mesh="""
        # local geometry
        v -1 -1 -1
        v 1 -1 -1
        v 1 1 -1
        v -1 1 -1
        v -1 -1 1
        v 1 -1 1
        v 1 1 1
        v -1 1 1
        f 1 2 3 4
        f 5 6 7 8
        f 1 2 6 5
        f 4 3 7 8
        f 1 4 8 5
        f 2 3 7 6
        """
        let a=try AdvancedObjPreview.render(Data(mesh.utf8),width:128,height:96)
        let b=try AdvancedObjPreview.render(Data(mesh.utf8),width:128,height:96,yaw:0,pitch:0)
        XCTAssertEqual(a.vertexCount,8);XCTAssertEqual(a.triangleCount,12)
        XCTAssertEqual(a.pixels.count,128*96);XCTAssertEqual(a.pixels[0],0)
        XCTAssertGreaterThan(a.pixels.filter{$0 != 0}.count,500)
        XCTAssertGreaterThan(Set(a.pixels.filter{$0 != 0}).count,1)
        XCTAssertNotEqual(a.pixels,b.pixels)
        XCTAssertEqual(a,try AdvancedObjPreview.render(Data(mesh.utf8),width:128,height:96))
    }
    func testRelativeIndicesAndRejectUnsupportedCompanions()throws{
        let vertices="v 0 0 0\nv 1 0 0\nv 0 1 0\n"
        let positive=try AdvancedObjPreview.render(Data((vertices+"f 1 2 3").utf8),width:64,height:64)
        XCTAssertEqual(positive,try AdvancedObjPreview.render(Data((vertices+"f -3 -2 -1").utf8),width:64,height:64))
        for invalid in ["mtllib ../../some-private-file", "usemtl wood", "vt 0 0", "f 1/1 2/2 3/3", "f 1 2 99", "f 1 1 2", "v nan 2 3", "v 1 2 3 4"]{
            XCTAssertThrowsError(try AdvancedObjPreview.render(Data((vertices+invalid+"\nf 1 2 3").utf8),width:64,height:64))
        }
        let concave="v 0 0 0\nv 2 0 0\nv 1 0.5 0\nv 2 2 0\nv 0 2 0\nf 1 2 3 4 5"
        XCTAssertThrowsError(try AdvancedObjPreview.render(Data(concave.utf8),width:64,height:64))
    }
}

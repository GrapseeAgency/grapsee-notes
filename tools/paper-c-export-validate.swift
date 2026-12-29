import Foundation
import PDFKit
import AppKit
import ImageIO

let dir=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
func require(_ ok:Bool,_ message:String){
    if !ok{FileHandle.standardError.write(Data((message+"\n").utf8));exit(1)}
}
func pdf(_ name:String,expect:[String],requireImage:Bool=false){
    let file=dir.appendingPathComponent(name)
    guard let document=PDFDocument(url:file),document.pageCount>0 else{require(false,"Actual PDFKit cannot decode "+name);return}
    let text=document.string ?? ""
    for value in expect{require(text.localizedCaseInsensitiveContains(value),"Actual export text missing "+value)}
    var chromatic=Set<UInt32>()
    for i in 0..<document.pageCount{
        guard let page=document.page(at:i),let tiff=page.thumbnail(of:NSSize(width:300,height:390),for:.mediaBox).tiffRepresentation,
              let bitmap=NSBitmapImageRep(data:tiff)else{require(false,"Actual PDF page cannot render");return}
        for y in stride(from:0,to:bitmap.pixelsHigh,by:2){
            for x in stride(from:0,to:bitmap.pixelsWide,by:2){
                guard let c=bitmap.colorAt(x:x,y:y)?.usingColorSpace(.deviceRGB)else{continue}
                let r=Int(max(0,min(1,c.redComponent))*255),g=Int(max(0,min(1,c.greenComponent))*255),b=Int(max(0,min(1,c.blueComponent))*255)
                if max(r,g,b)-min(r,g,b)>22{
                    chromatic.insert(UInt32((r/4)<<12 | (g/4)<<6 | b/4))
                }
            }
        }
    }
    // With cover off, actual multicolour artwork is the only dense
    // chromatic source; background and native text alone cannot meet this.
    if requireImage{require(chromatic.count>=100,"Real image page not rendered in PDF with cover disabled")}
    print(name,document.pageCount,"pages; genuine rendered chromatic colours",chromatic.count)
}
pdf("diagnostic-export-Product-Roadmap.pdf",expect:["Product Roadmap","January release","Before we ship"])
pdf("diagnostic-export-A-river-in-bloom.pdf",expect:["A river in bloom","Sailboat.png"],requireImage:true)
let pngURL=dir.appendingPathComponent("diagnostic-export-Product-Roadmap.png")
guard let src=CGImageSourceCreateWithURL(pngURL as CFURL,nil),let raster=CGImageSourceCreateImageAtIndex(src,0,nil) else{
    require(false,"Actual ImageIO cannot decode PNG");exit(1)
}
require(raster.width>100 && raster.height>100,"Actual PNG bounds invalid")
for ext in ["txt","md"]{
    let file=dir.appendingPathComponent("diagnostic-export-Product-Roadmap."+ext)
    guard let text=try? String(contentsOf:file,encoding:.utf8)else{require(false,"Actual text export not UTF-8");exit(1)}
    require(text.contains("Product Roadmap")&&text.contains("Before we ship"),"Actual note content missing "+ext)
    if ext=="md"{require(text.contains("- [x]")&&text.contains("- [ ]"),"Actual Markdown lost checklist semantics")}
}
print("Actual PDFKit/ImageIO validation PASS")

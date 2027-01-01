import Foundation
import UIKit
import CoreGraphics

// Bounded, offline editable SVG import and raster rendering. It accepts an intentional subset
// of SVG geometry; unsupported elements/attributes are rejected as a whole.
// No WebKit, network references, entities, scripting, CSS or remote assets.
enum DrawingSVGImport {
    enum Failure: Error {case unsupported,invalid,tooLarge}
    static func visualViewport(_ bytes:Data)throws->(Int,Int){
        let parser=try validatedParser(bytes,noteVisual:true)
        guard let size=parser.requestedSize ?? parser.viewBox?.size,size.width>=1,size.height>=1,size.width<=4096,size.height<=4096,
              size.width.rounded()==size.width,size.height.rounded()==size.height else{throw Failure.invalid}
        return (Int(size.width),Int(size.height))
    }
    static func pngData(_ data:Data)throws->Data {
        let delegate=try validatedParser(data)
        guard let viewBox=delegate.viewBox else{throw Failure.invalid}
        let maxSide:CGFloat=1600
        let outputSize=delegate.requestedSize ?? viewBox.size
        guard outputSize.width>0,outputSize.height>0,outputSize.width<=4096,outputSize.height<=4096 else{throw Failure.tooLarge}
        let scale=min(1,maxSide/max(outputSize.width,outputSize.height))
        let size=CGSize(width:max(1,(outputSize.width*scale).rounded()),height:max(1,(outputSize.height*scale).rounded()))
        let format=UIGraphicsImageRendererFormat();format.scale=1;format.opaque=false
        let image=UIGraphicsImageRenderer(size:size,format:format).image{renderer in
            let ctx=renderer.cgContext,fit=min(size.width/viewBox.width,size.height/viewBox.height)
            let sx=delegate.stretch ? size.width/viewBox.width:fit,sy=delegate.stretch ? size.height/viewBox.height:fit
            ctx.translateBy(x:(size.width-viewBox.width*sx)/2,y:(size.height-viewBox.height*sy)/2)
            ctx.scaleBy(x:sx,y:sy);ctx.translateBy(x:-viewBox.minX,y:-viewBox.minY)
            for node in delegate.nodes{
                ctx.saveGState();ctx.concatenate(node.style.transform)
                ctx.setAlpha(node.style.opacity);ctx.beginTransparencyLayer(auxiliaryInfo:nil)
                if let fill=node.style.fill{
                    ctx.setFillColor(fill.withAlphaComponent(node.style.fillOpacity).cgColor)
                    ctx.addPath(node.path);ctx.drawPath(using:node.style.evenOdd ? .eoFill:.fill)
                }
                if let stroke=node.style.stroke,node.style.strokeWidth>0{
                    ctx.setStrokeColor(stroke.withAlphaComponent(node.style.strokeOpacity).cgColor)
                    ctx.setLineDash(phase:0,lengths:node.style.dash);ctx.setLineWidth(node.style.strokeWidth);ctx.setLineCap(node.style.cap);ctx.setLineJoin(node.style.join)
                    ctx.addPath(node.path);ctx.strokePath()
                }
                ctx.endTransparencyLayer();ctx.restoreGState()
            }
        }
        guard let bytes=image.pngData() else{throw Failure.invalid}
        return bytes
    }

    private static func validatedParser(_ data:Data,noteVisual:Bool=false)throws->Parser {
        guard !data.isEmpty,data.count<=2*1024*1024,let utf8=String(data:data,encoding:.utf8) else{throw Failure.tooLarge}
        let check=utf8.lowercased()
        guard !check.contains("<!doctype"),!check.contains("<!entity"),!check.contains("<script"),!check.contains("<?xml-stylesheet") else{throw Failure.unsupported}
        let delegate=Parser(),parser=XMLParser(data:data)
        delegate.noteVisual=noteVisual
        parser.shouldProcessNamespaces=true;parser.shouldReportNamespacePrefixes=false;parser.shouldResolveExternalEntities=false
        parser.delegate=delegate
        guard parser.parse(),!delegate.bad,delegate.stack.isEmpty,let viewBox=delegate.viewBox,
              viewBox.width>0,viewBox.height>0 else{throw Failure.invalid}

        return delegate
    }

    // Editable import deliberately accepts only shapes whose geometry can be
    // represented by the document's real object model. Any accepted SVG with
    // unsupported paints, clipping, or unsupported stroke joins
    // is rendered only if the restricted raster parser supports it; never silently partially import.
    static func editableObjects(_ data:Data,canvasWidth:Int,canvasHeight:Int)throws->[DrawingObject]? {
        let parsed=try validatedParser(data)
        guard let viewBox=parsed.viewBox,canvasWidth>0,canvasHeight>0 else{throw Failure.invalid}
        let requested=parsed.requestedSize ?? viewBox.size
        guard requested.width>0,requested.height>0,requested.width<=4096,requested.height<=4096 else{throw Failure.tooLarge}
        let doc=CGSize(width:CGFloat(canvasWidth),height:CGFloat(canvasHeight))
        let outerScale=min(doc.width/requested.width,doc.height/requested.height)
        let outer=CGSize(width:requested.width*outerScale,height:requested.height*outerScale)
        let fit=min(outer.width/viewBox.width,outer.height/viewBox.height)
        let xOffset=(doc.width-viewBox.width*fit)/2-viewBox.minX*fit
        let yOffset=(doc.height-viewBox.height*fit)/2-viewBox.minY*fit
        let xs=parsed.stretch ? outer.width/viewBox.width:fit,ys=parsed.stretch ? outer.height/viewBox.height:fit
        let targetX=(doc.width-viewBox.width*xs)/2-viewBox.minX*xs,targetY=(doc.height-viewBox.height*ys)/2-viewBox.minY*ys
        let viewport=CGAffineTransform(a:xs/fit,b:0,c:0,d:ys/fit,tx:(targetX-xOffset)/fit,ty:(targetY-yOffset)/fit)
        var objects:[DrawingObject]=[];var totalNodes=0
        for node in parsed.nodes {
            let style=node.style
            let transform=style.transform.concatenating(viewport)
            // Group opacity and transforms must fit the editable model exactly.
            let filled=node.tag != "line" && style.fill != nil && style.opacity*style.fillOpacity>0
            let stroked=style.stroke != nil && style.strokeWidth>0 && style.opacity*style.strokeOpacity>0
            if !filled && !stroked{continue}
            do {let raw=node.curves
                let sx=hypot(transform.a,transform.b),sy=hypot(transform.c,transform.d)
                guard !stroked || min(sx,sy)>0.00001 else{return nil}
                let residual:AdvancedAffine?
                let anisotropic=stroked && (abs(sx-sy)>1e-6*max(sx,sy) || abs(transform.a*transform.c+transform.b*transform.d)>1e-6*sx*sy)
                if anisotropic{
                    let tx=(fit*transform.tx+xOffset-transform.a*xOffset-transform.c*yOffset)/doc.width
                    let ty=(fit*transform.ty+yOffset-transform.b*xOffset-transform.d*yOffset)/doc.height
                    let a=AdvancedAffine(a:transform.a,b:transform.b*doc.width/doc.height,c:transform.c*doc.height/doc.width,d:transform.d,tx:tx,ty:ty)
                    guard a.isValid else{return nil};residual=a
                }else{residual=nil}
                func mapped(_ p:GeometryPoint)->GeometryPoint{
                    let v=CGPoint(x:p.x,y:p.y).applying(anisotropic ? .identity:transform)
                    return .init(x:(v.x*fit+xOffset)/doc.width,y:(v.y*fit+yOffset)/doc.height)
                }
                let region=GeometryRegion(contours:raw.contours.map{path in .init(nodes:path.nodes.map{n in .init(point:mapped(n.point),incoming:n.incoming.map(mapped),outgoing:n.outgoing.map(mapped),mode:n.mode)},closed:path.closed)})
                totalNodes+=region.contours.reduce(0){$0+$1.nodes.count}
                guard region.isValid(normalized:true),totalNodes<=100000 else{throw Failure.tooLarge}
                let scale=Double(anisotropic ? fit:fit*sqrt(sx*sy)),sw=stroked ? Double(style.strokeWidth)*scale:1.0
                let fill=filled ? style.fill.flatMap(hexColour):nil,stroke=stroked ? style.stroke.flatMap(hexColour):nil
                guard (!filled || fill != nil),(!stroked || stroke != nil),!(filled && stroked && style.opacity != 1) else{return nil}
                let paint=AdvancedVectorStyle(fillColor:fill,strokeColor:stroke,strokeWidth:sw,opacity:Double(style.opacity),lineCap:style.cap == .butt ? "butt":style.cap == .square ? "square":"round",lineJoin:style.join == .miter ? "miter":style.join == .bevel ? "bevel":"round",dash:stroked ? style.dash.map{Double($0)*scale}:[],shapeLabel:style.label ?? "Path",fillOpacity:Double(style.fillOpacity),strokeOpacity:Double(style.strokeOpacity),fillRule:style.evenOdd ? nil:"nonzero")
                guard paint.isValid else{return nil}
                func addVector(_ region:GeometryRegion,_ paint:AdvancedVectorStyle)throws{
                    var object=try AdvancedVector.mark(region,style:paint);object.advancedAffine=residual;objects.append(object)
                }
                if filled && region.contours.contains(where:{!$0.closed}){
                    let paths=try region.contours.map{path -> GeometryPath in var c=path.nodes.count==2 ? try DrawingGeometry.insertNode(path:path,segment:0,t:0.5):path;c.closed=true;return c}
                    var f=paint;f.strokeColor=nil;try addVector(.init(contours:paths),f)
                    if stroked {var strokeOnly=paint;strokeOnly.fillColor=nil;try addVector(region,strokeOnly)}
                }else{try addVector(region,paint)}
                guard objects.count<=1000 else{throw Failure.tooLarge};continue
            }
        }
        guard !objects.isEmpty,objects.allSatisfy({$0.isValid}) else{return nil}
        return objects
    }
    private static func hexColour(_ color:UIColor)->String?{
        var r:CGFloat=0,g:CGFloat=0,b:CGFloat=0,a:CGFloat=0
        guard color.getRed(&r,green:&g,blue:&b,alpha:&a),a>=0.999 else{return nil}
        return String(format:"#%02X%02X%02X",Int((r*255).rounded()),Int((g*255).rounded()),Int((b*255).rounded()))
    }
    private struct Style {
        var fill:UIColor? = .black
        var stroke:UIColor?
        var strokeWidth:CGFloat=1
        var opacity:CGFloat=1
        var fillOpacity:CGFloat=1
        var strokeOpacity:CGFloat=1
        var cap:CGLineCap = .butt
        var join:CGLineJoin = .miter
        var dash:[CGFloat]=[]
        var label:String?
        var evenOdd=false
        var transform=CGAffineTransform.identity
    }
    private struct Node {let path:CGPath;let style:Style;let tag:String;let curves:GeometryRegion}
    private final class Parser:NSObject,XMLParserDelegate {
        var bad=false
        var noteVisual=false
        var stack:[Style]=[]
        var tags:[String]=[]
        var nodes:[Node]=[]
        var viewBox:CGRect?
        var requestedSize:CGSize?
        var stretch=false
        var elementCount=0
        private let common:Set<String>=["aria-label","style","stroke-dasharray","fill","stroke","stroke-width","opacity","fill-opacity","stroke-opacity","stroke-linecap","stroke-linejoin","fill-rule","transform","id"]
        private func fail(_ parser:XMLParser){bad=true;parser.abortParsing()}
        func parser(_ parser:XMLParser,foundCharacters string:String){
            if tags.last != "title" && !string.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty{fail(parser)}
        }
        func parser(_ parser:XMLParser,resolveExternalEntityName name:String,systemID:String?)->Data?{fail(parser);return nil}
        func parser(_ parser:XMLParser,didStartElement elementName:String,namespaceURI:String?,qualifiedName qName:String?,attributes attrs:[String:String]){
            guard !bad else{return}
            elementCount+=1
            guard tags.count<16,elementCount<=500,namespaceURI==nil || namespaceURI=="" || namespaceURI=="http://www.w3.org/2000/svg" else{fail(parser);return}
            let tag=elementName
            if noteVisual && !["svg","g","path","line","polyline","polygon","rect","circle","ellipse"].contains(tag){fail(parser);return}
            let specific:Set<String>
            switch tag{
            case "svg":specific=["width","height","viewBox","xmlns","version","preserveAspectRatio"]
            case "title","defs":specific=[]
            case "g":specific=[]
            case "rect":specific=["x","y","width","height","rx","ry"]
            case "circle":specific=["cx","cy","r"]
            case "ellipse":specific=["cx","cy","rx","ry"]
            case "line":specific=["x1","y1","x2","y2"]
            case "polyline","polygon":specific=["points"]
            case "path":specific=["d"]
            default:fail(parser);return
            }
            guard Set(attrs.keys).isSubset(of:common.union(specific)),
                  tags.isEmpty ? tag=="svg":tag != "svg",
                  tags.isEmpty || tags.last=="svg" || tags.last=="g" else{fail(parser);return}
            do{
                var attrs=attrs
                if let inline=attrs.removeValue(forKey:"style"){
                    for entry in inline.split(separator:";"){
                        let pair=entry.split(separator:":",maxSplits:1).map{$0.trimmingCharacters(in:.whitespacesAndNewlines)}
                        guard pair.count==2 else{throw Failure.invalid}
                        if tag=="g" && pair[0]=="mix-blend-mode" && pair[1]=="normal"{continue}
                        let permitted:Set<String>=["fill","stroke","stroke-width","opacity","fill-opacity","stroke-opacity","stroke-linecap","stroke-linejoin","fill-rule","stroke-dasharray"]
                        guard permitted.contains(pair[0])else{throw Failure.unsupported};attrs[pair[0]]=pair[1]
                    }
                }
                if let ratio=attrs["preserveAspectRatio"]{guard ratio=="xMidYMid meet" || ratio=="none" else{throw Failure.unsupported};stretch=ratio=="none"}
                if (tag=="svg" || tag=="g"),let raw=attrs["opacity"],try DrawingSVGImport.length(raw) != 1{throw Failure.unsupported}
                var style=try apply(attrs,to:stack.last ?? Style())
                if let label=(attrs["aria-label"] ?? attrs["id"])?.trimmingCharacters(in:.whitespacesAndNewlines),!label.isEmpty{style.label=String(label.prefix(120))}
                if tag=="svg"{
                    let width=try attrs["width"].map{try DrawingSVGImport.length($0)},height=try attrs["height"].map{try DrawingSVGImport.length($0)}
                    if let width,let height {guard width>0,height>0 else{throw Failure.invalid};requestedSize=CGSize(width:width,height:height)}
                    if let raw=attrs["viewBox"]{
                        let values=try DrawingSVGImport.numbers(raw)
                        guard values.count==4,values[2]>0,values[3]>0 else{throw Failure.invalid}
                        viewBox=CGRect(x:values[0],y:values[1],width:values[2],height:values[3])
                    }else if let requestedSize{viewBox=CGRect(origin:.zero,size:requestedSize)}
                    else{throw Failure.invalid}
                }else if !["g","defs","title"].contains(tag){
                    if let curves=try geometry(tag,attrs){
                        let path=DrawingStudioRenderer.advancedVectorPath(curves,size:CGSize(width:1,height:1))
                        nodes.append(Node(path:path,style:style,tag:tag,curves:curves))
                    }
                }
                stack.append(style);tags.append(tag)
            }catch{fail(parser)}
        }
        func parser(_ parser:XMLParser,didEndElement elementName:String,namespaceURI:String?,qualifiedName qName:String?){
            guard tags.last==elementName,!stack.isEmpty else{fail(parser);return}
            tags.removeLast();stack.removeLast()
        }
        private func geometry(_ tag:String,_ attrs:[String:String])throws->GeometryRegion?{
            func n(_ key:String,_ fallback:Double=0)throws->Double{try attrs[key].map{Double(try DrawingSVGImport.length($0))} ?? fallback}
            switch tag{
            case "rect":
                let x=try n("x"),y=try n("y"),w=try n("width"),h=try n("height"),rx=try n("rx",n("ry")),ry=try n("ry",rx)
                guard w>=0,h>=0,rx>=0,ry>=0 else{throw Failure.invalid};guard w>0,h>0 else{return nil}
                return try EditableSvgCurves.rectangle(x:x,y:y,width:w,height:h,rx:rx,ry:ry)
            case "circle","ellipse":
                let x=try n("cx"),y=try n("cy"),rx=try n(tag=="circle" ? "r":"rx"),ry=try n(tag=="circle" ? "r":"ry")
                guard rx>=0,ry>=0 else{throw Failure.invalid};guard rx>0,ry>0 else{return nil}
                return try EditableSvgCurves.ellipse(x:x,y:y,rx:rx,ry:ry)
            case "line":return try EditableSvgCurves.parse("M \(n("x1")) \(n("y1")) L \(n("x2")) \(n("y2"))")
            case "polyline","polygon":
                guard let raw=attrs["points"] else{throw Failure.invalid};let pts=try DrawingSVGImport.numbers(raw)
                guard pts.count>=4,pts.count%2==0,pts.count<=4096 else{throw Failure.invalid}
                return try EditableSvgCurves.parse("M "+pts.map{String(Double($0))}.joined(separator:" ")+(tag=="polygon" ? " Z":""))
            case "path":return try EditableSvgCurves.parse(attrs["d"] ?? "")
            default:throw Failure.invalid
            }
        }
        private func apply(_ attrs:[String:String],to base:Style)throws->Style{
            var style=base
            if let fill=attrs["fill"]{style.fill=try DrawingSVGImport.colour(fill)}
            if let stroke=attrs["stroke"]{style.stroke=try DrawingSVGImport.colour(stroke)}
            if let width=attrs["stroke-width"]{style.strokeWidth=try DrawingSVGImport.length(width);guard style.strokeWidth>=0 else{throw Failure.invalid}}
            func alpha(_ s:String)throws->CGFloat{let value=try DrawingSVGImport.length(s);guard (0...1).contains(value)else{throw Failure.invalid};return value}
            if let opacity=attrs["opacity"]{style.opacity *= try alpha(opacity)}
            if let opacity=attrs["fill-opacity"]{style.fillOpacity=try alpha(opacity)}
            if let opacity=attrs["stroke-opacity"]{style.strokeOpacity=try alpha(opacity)}
            if let dash=attrs["stroke-dasharray"]{
                if dash=="none"{style.dash=[]}else{
                    let values=try DrawingSVGImport.numbers(dash);let d=values.count%2==0 ? values:values+values
                    guard !d.isEmpty,d.count<=16,d.allSatisfy({(0.1...2048).contains($0)})else{throw Failure.unsupported};style.dash=d
                }
            }
            if let cap=attrs["stroke-linecap"]{guard ["butt","round","square"].contains(cap)else{throw Failure.unsupported};style.cap=cap=="round" ? .round:cap=="square" ? .square:.butt}
            if let join=attrs["stroke-linejoin"]{guard ["miter","round","bevel"].contains(join)else{throw Failure.unsupported};style.join=join=="round" ? .round:join=="bevel" ? .bevel:.miter}
            if let fillRule=attrs["fill-rule"]{guard ["nonzero","evenodd"].contains(fillRule)else{throw Failure.unsupported};style.evenOdd=fillRule=="evenodd"}
            if let transform=attrs["transform"]{style.transform=try DrawingSVGImport.parseTransform(transform).concatenating(style.transform)}
            return style
        }
    }
    private static let numberPattern="[-+]?(?:[0-9]+(?:\\.[0-9]*)?|\\.[0-9]+)(?:[eE][-+]?[0-9]+)?"
    private static func number(_ raw:String)throws->CGFloat{
        guard let x=Double(raw),x.isFinite,abs(x)<=1_000_000 else{throw Failure.invalid};return CGFloat(x)
    }
    private static func length(_ raw:String)throws->CGFloat{
        var s=raw.trimmingCharacters(in:.whitespacesAndNewlines);if s.hasSuffix("px"){s=String(s.dropLast(2))}
        return try number(s)
    }
    private static func tokens(_ source:String,pattern:String)throws->[String]{
        let re=try NSRegularExpression(pattern:pattern),ns=source as NSString
        let matches=re.matches(in:source,range:NSRange(location:0,length:ns.length))
        guard matches.count<=50000 else{throw Failure.tooLarge}
        var from=0;var output:[String]=[]
        let separators=CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn:","))
        for match in matches{
            let gap=ns.substring(with:NSRange(location:from,length:match.range.location-from))
            guard gap.trimmingCharacters(in:separators).isEmpty else{throw Failure.invalid}
            output.append(ns.substring(with:match.range));from=NSMaxRange(match.range)
        }
        guard ns.substring(from:from).trimmingCharacters(in:separators).isEmpty else{throw Failure.invalid}
        return output
    }
    private static func numbers(_ raw:String)throws->[CGFloat]{try tokens(raw,pattern:numberPattern).map{try number($0)}}
    private static func colour(_ raw:String)throws->UIColor?{
        let value=raw.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        if value=="none" || value=="transparent"{return nil}
        let names:[String:UInt32]=["cyan":0x00FFFF,"magenta":0xFF00FF,"black":0x000000,"white":0xFFFFFF,"red":0xFF0000,"green":0x008000,"blue":0x0000FF,"yellow":0xFFFF00,"orange":0xFFA500,"purple":0x800080,"gray":0x808080,"grey":0x808080,"brown":0xA52A2A,"navy":0x000080,"olive":0x808000,"teal":0x008080,"pink":0xFFC0CB,"gold":0xFFD700,"lime":0x00FF00,"aqua":0x00FFFF,"maroon":0x800000,"silver":0xC0C0C0]
        let hex:UInt32
        if let named=names[value]{hex=named}
        else if value.hasPrefix("#"){
            let body=String(value.dropFirst())
            guard body.count==3 || body.count==6,body.allSatisfy({$0.isHexDigit}) else{throw Failure.invalid}
            let expanded=body.count==3 ? body.map{String(repeating:String($0),count:2)}.joined():body
            guard let parsed=UInt32(expanded,radix:16)else{throw Failure.invalid};hex=parsed
        }else if value.hasPrefix("rgb("),value.hasSuffix(")"){
            let vals=try numbers(String(value.dropFirst(4).dropLast()))
            guard vals.count==3,vals.allSatisfy({(0...255).contains($0)})else{throw Failure.invalid}
            return UIColor(red:vals[0]/255,green:vals[1]/255,blue:vals[2]/255,alpha:1)
        }else{throw Failure.unsupported}
        return UIColor(red:CGFloat((hex>>16)&255)/255,green:CGFloat((hex>>8)&255)/255,blue:CGFloat(hex&255)/255,alpha:1)
    }
    private static func parseTransform(_ raw:String)throws->CGAffineTransform{
        let parts=try tokens(raw,pattern:"[A-Za-z]+\\s*\\([^()]*\\)")
        guard parts.count<=16 else{throw Failure.tooLarge}
        var t=CGAffineTransform.identity
        for part in parts{
            guard let start=part.firstIndex(of:"(")else{throw Failure.invalid}
            let name=part[..<start].trimmingCharacters(in:.whitespaces)
            let vals=try numbers(String(part[part.index(after:start)..<part.index(before:part.endIndex)]))
            let next:CGAffineTransform
            switch name{
            case "translate":guard vals.count==1||vals.count==2 else{throw Failure.invalid};next=CGAffineTransform(translationX:vals[0],y:vals.count==2 ? vals[1]:0)
            case "scale":guard vals.count==1||vals.count==2 else{throw Failure.invalid};next=CGAffineTransform(scaleX:vals[0],y:vals.count==2 ? vals[1]:vals[0])
            case "rotate":guard vals.count==1||vals.count==3 else{throw Failure.invalid}
                if vals.count==3{next=CGAffineTransform(translationX:vals[1],y:vals[2]).rotated(by:vals[0] * .pi/180).translatedBy(x:-vals[1],y:-vals[2])}
                else{next=CGAffineTransform(rotationAngle:vals[0] * .pi/180)}
            case "skewX","skewY":
                guard vals.count==1 else{throw Failure.invalid};let k=tan(vals[0].truncatingRemainder(dividingBy:360) * .pi/180)
                guard k.isFinite,abs(k)<=1e6 else{throw Failure.invalid}
                next=CGAffineTransform(a:1,b:name=="skewY" ? k:0,c:name=="skewX" ? k:0,d:1,tx:0,ty:0)
            case "matrix":guard vals.count==6 else{throw Failure.invalid};next=CGAffineTransform(a:vals[0],b:vals[1],c:vals[2],d:vals[3],tx:vals[4],ty:vals[5])
            default:throw Failure.unsupported
            }
            t=next.concatenating(t)
            guard [t.a,t.b,t.c,t.d,t.tx,t.ty].allSatisfy({$0.isFinite && abs($0)<=1_000_000})else{throw Failure.invalid}
        }
        return t
    }

}

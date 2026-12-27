import Foundation
import UIKit
import CoreGraphics

// Bounded, local basic-SVG raster import. It accepts an intentional subset
// of SVG geometry; unsupported elements/attributes are rejected as a whole.
// No WebKit, network references, entities, scripting, CSS or remote assets.
enum DrawingSVGImport {
    enum Failure: Error {case unsupported,invalid,tooLarge}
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
            ctx.translateBy(x:(size.width-viewBox.width*fit)/2,y:(size.height-viewBox.height*fit)/2)
            ctx.scaleBy(x:fit,y:fit);ctx.translateBy(x:-viewBox.minX,y:-viewBox.minY)
            for node in delegate.nodes{
                ctx.saveGState();ctx.concatenate(node.style.transform)
                if let fill=node.style.fill{
                    ctx.setFillColor(fill.withAlphaComponent(node.style.opacity*node.style.fillOpacity).cgColor)
                    ctx.addPath(node.path);ctx.drawPath(using:node.style.evenOdd ? .eoFill:.fill)
                }
                if let stroke=node.style.stroke,node.style.strokeWidth>0{
                    ctx.setStrokeColor(stroke.withAlphaComponent(node.style.opacity*node.style.strokeOpacity).cgColor)
                    ctx.setLineWidth(node.style.strokeWidth);ctx.setLineCap(node.style.cap);ctx.setLineJoin(node.style.join)
                    ctx.addPath(node.path);ctx.strokePath()
                }
                ctx.restoreGState()
            }
        }
        guard let bytes=image.pngData() else{throw Failure.invalid}
        return bytes
    }

    private static func validatedParser(_ data:Data)throws->Parser {
        guard !data.isEmpty,data.count<=2*1024*1024,let utf8=String(data:data,encoding:.utf8) else{throw Failure.tooLarge}
        let check=utf8.lowercased()
        guard !check.contains("<!doctype"),!check.contains("<!entity"),!check.contains("<script"),!check.contains("<?xml-stylesheet") else{throw Failure.unsupported}
        let delegate=Parser(),parser=XMLParser(data:data)
        parser.shouldProcessNamespaces=true;parser.shouldReportNamespacePrefixes=false;parser.shouldResolveExternalEntities=false
        parser.delegate=delegate
        guard parser.parse(),!delegate.bad,delegate.stack.isEmpty,let viewBox=delegate.viewBox,
              viewBox.width>0,viewBox.height>0 else{throw Failure.invalid}

        return delegate
    }

    // Editable import deliberately accepts only shapes whose geometry can be
    // represented by the document's real object model. Any accepted SVG with
    // curves, complex fills, clipped geometry or unsupported stroke joins
    // is rasterized as a whole using pngData (never partially imported).
    static func editableObjects(_ data:Data,canvasWidth:Int,canvasHeight:Int)throws->[DrawingObject]? {
        let parsed=try validatedParser(data)
        guard let viewBox=parsed.viewBox,canvasWidth>0,canvasHeight>0 else{throw Failure.invalid}
        let requested=parsed.requestedSize ?? viewBox.size
        guard requested.width>0,requested.height>0,requested.width<=4096,requested.height<=4096 else{throw Failure.tooLarge}
        let doc=CGSize(width:CGFloat(canvasWidth),height:CGFloat(canvasHeight))
        let outerScale=min(doc.width*0.7/requested.width,doc.height*0.7/requested.height)
        let outer=CGSize(width:requested.width*outerScale,height:requested.height*outerScale)
        let fit=min(outer.width/viewBox.width,outer.height/viewBox.height)
        let xOffset=(doc.width-viewBox.width*fit)/2-viewBox.minX*fit
        let yOffset=(doc.height-viewBox.height*fit)/2-viewBox.minY*fit
        func point(_ p:CGPoint,_ transform:CGAffineTransform)->DrawingPoint? {
            let mapped=p.applying(transform)
            guard mapped.x.isFinite,mapped.y.isFinite,viewBox.insetBy(dx:-0.00001,dy:-0.00001).contains(mapped) else{return nil}
            return DrawingPoint(x:Double(min(1,max(0,(mapped.x*fit+xOffset)/doc.width))),
                                y:Double(min(1,max(0,(mapped.y*fit+yOffset)/doc.height))))
        }
        var objects:[DrawingObject]=[]
        for node in parsed.nodes {
            let style=node.style
            let transform=style.transform
            // Group opacity and transforms must fit the editable model exactly.
            let filled=node.tag != "line" && style.fill != nil && style.opacity*style.fillOpacity>0
            let stroked=style.stroke != nil && style.strokeWidth>0 && style.opacity*style.strokeOpacity>0
            if !filled && !stroked{continue}
            let bounds=node.path.boundingBoxOfPath.applying(transform)
            let axisAligned=abs(transform.b)<0.000001 && abs(transform.c)<0.000001 && transform.a>0 && transform.d>0
            guard axisAligned else{return nil}
            let strokeScale=fit*transform.a
            let strokeSize=Double(style.strokeWidth*strokeScale)
            if stroked && (abs(transform.a-transform.d)>0.000001 || !(0.5...512).contains(strokeSize)){return nil}
            let margin=stroked ? style.strokeWidth*max(transform.a,transform.d)/2:0
            let padded=bounds.insetBy(dx:-margin,dy:-margin)
            guard viewBox.insetBy(dx:-0.00001,dy:-0.00001).contains(padded) else{return nil}
            switch node.tag{
            case "rect","circle","ellipse":
                if node.tag=="rect",node.rounded{return nil}
                if stroked && node.tag=="rect" && style.join != .round{return nil}
                let raw=node.path.boundingBoxOfPath
                guard raw.width>0,raw.height>0,
                      let start=point(CGPoint(x:raw.minX,y:raw.minY),transform),
                      let finish=point(CGPoint(x:raw.maxX,y:raw.maxY),transform) else{return nil}
                let shape=node.tag=="rect" ? "rectangle":"ellipse"
                if filled,let fill=style.fill,let hex=hexColour(fill){
                    objects.append(DrawingObject(kind:"fill",toolId:"fill.solid",points:[start,finish],color:hex,size:1,
                                                 opacity:Double(style.opacity*style.fillOpacity),smoothing:0,shape:shape))
                }else if filled{return nil}
                if stroked,let stroke=style.stroke,let hex=hexColour(stroke){
                    objects.append(DrawingObject(kind:"shape",toolId:"shape."+shape,points:[start,finish],color:hex,size:strokeSize,
                                                 opacity:Double(style.opacity*style.strokeOpacity),smoothing:0,shape:shape))
                }else if stroked{return nil}
            case "line","polyline","polygon","path":
                guard !filled,stroked,style.cap == .round,style.join == .round,
                      let stroke=style.stroke,let hex=hexColour(stroke),
                      let vertices=straightVertices(node.path) else{return nil}
                let mapped=vertices.compactMap{point($0,transform)}
                guard mapped.count==vertices.count,mapped.count>=2,mapped.count<=20_000 else{return nil}
                objects.append(DrawingObject(kind:"path",toolId:"path.polyline",points:mapped,color:hex,size:strokeSize,
                                             opacity:Double(style.opacity*style.strokeOpacity),smoothing:0))
            default:return nil
            }
            guard objects.count<=1000 else{throw Failure.tooLarge}
        }
        guard !objects.isEmpty,objects.allSatisfy({$0.isValid}) else{return nil}
        return objects
    }
    private static func hexColour(_ color:UIColor)->String?{
        var r:CGFloat=0,g:CGFloat=0,b:CGFloat=0,a:CGFloat=0
        guard color.getRed(&r,green:&g,blue:&b,alpha:&a),a>=0.999 else{return nil}
        return String(format:"#%02X%02X%02X",Int((r*255).rounded()),Int((g*255).rounded()),Int((b*255).rounded()))
    }
    private static func straightVertices(_ path:CGPath)->[CGPoint]?{
        var points:[CGPoint]=[],valid=true
        path.applyWithBlock{element in
            guard valid else{return}
            let item=element.pointee
            switch item.type{
            case .moveToPoint:
                guard points.isEmpty else{valid=false;return};points.append(item.points[0])
            case .addLineToPoint:
                guard !points.isEmpty else{valid=false;return};points.append(item.points[0])
            case .closeSubpath:
                guard let first=points.first else{valid=false;return};points.append(first)
            case .addQuadCurveToPoint,.addCurveToPoint:valid=false
            @unknown default:valid=false
            }
        }
        return valid ? points:nil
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
        var evenOdd=false
        var transform=CGAffineTransform.identity
    }
    private struct Node {let path:CGPath;let style:Style;let tag:String;let rounded:Bool}
    private final class Parser:NSObject,XMLParserDelegate {
        var bad=false
        var stack:[Style]=[]
        var tags:[String]=[]
        var nodes:[Node]=[]
        var viewBox:CGRect?
        var requestedSize:CGSize?
        var elementCount=0
        private let common:Set<String>=["fill","stroke","stroke-width","opacity","fill-opacity","stroke-opacity","stroke-linecap","stroke-linejoin","fill-rule","transform","id"]
        private func fail(_ parser:XMLParser){bad=true;parser.abortParsing()}
        func parser(_ parser:XMLParser,foundCharacters string:String){
            if !string.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty{fail(parser)}
        }
        func parser(_ parser:XMLParser,resolveExternalEntityName name:String,systemID:String?)->Data?{fail(parser);return nil}
        func parser(_ parser:XMLParser,didStartElement elementName:String,namespaceURI:String?,qualifiedName qName:String?,attributes attrs:[String:String]){
            guard !bad else{return}
            elementCount+=1
            guard tags.count<16,elementCount<=500,namespaceURI==nil || namespaceURI=="" || namespaceURI=="http://www.w3.org/2000/svg" else{fail(parser);return}
            let tag=elementName
            let specific:Set<String>
            switch tag{
            case "svg":specific=["width","height","viewBox","xmlns","version"]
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
                if (tag=="svg" || tag=="g"),let raw=attrs["opacity"],try DrawingSVGImport.length(raw) != 1{throw Failure.unsupported}
                let style=try apply(attrs,to:stack.last ?? Style())
                if tag=="svg"{
                    let width=try attrs["width"].map{try DrawingSVGImport.length($0)},height=try attrs["height"].map{try DrawingSVGImport.length($0)}
                    if let width,let height {guard width>0,height>0 else{throw Failure.invalid};requestedSize=CGSize(width:width,height:height)}
                    if let raw=attrs["viewBox"]{
                        let values=try DrawingSVGImport.numbers(raw)
                        guard values.count==4,values[2]>0,values[3]>0 else{throw Failure.invalid}
                        viewBox=CGRect(x:values[0],y:values[1],width:values[2],height:values[3])
                    }else if let requestedSize{viewBox=CGRect(origin:.zero,size:requestedSize)}
                    else{throw Failure.invalid}
                }else if tag != "g"{
                    let rounded:Bool
                    if tag=="rect"{
                        let rx=try attrs["rx"].map{try DrawingSVGImport.length($0)} ?? 0
                        let ry=try attrs["ry"].map{try DrawingSVGImport.length($0)} ?? 0
                        rounded=rx>0 || ry>0
                    }else{rounded=false}
                    nodes.append(Node(path:try geometry(tag,attrs),style:style,tag:tag,rounded:rounded))
                }
                stack.append(style);tags.append(tag)
            }catch{fail(parser)}
        }
        func parser(_ parser:XMLParser,didEndElement elementName:String,namespaceURI:String?,qualifiedName qName:String?){
            guard tags.last==elementName,!stack.isEmpty else{fail(parser);return}
            tags.removeLast();stack.removeLast()
        }
        private func geometry(_ tag:String,_ attrs:[String:String])throws->CGPath{
            func n(_ key:String,_ fallback:CGFloat=0)throws->CGFloat{try attrs[key].map{try DrawingSVGImport.length($0)} ?? fallback}
            let path=CGMutablePath()
            switch tag{
            case "rect":
                let x=try n("x"),y=try n("y"),w=try n("width"),h=try n("height")
                guard w>0,h>0 else{throw Failure.invalid}
                let rx=try n("rx",n("ry")),ry=try n("ry",n("rx"))
                let rect=CGRect(x:x,y:y,width:w,height:h)
                if rx>0 || ry>0{path.addRoundedRect(in:rect,cornerWidth:min(w/2,max(rx,0)),cornerHeight:min(h/2,max(ry,0)))}
                else{path.addRect(rect)}
            case "circle","ellipse":
                let x=try n("cx"),y=try n("cy")
                let rx=try n(tag=="circle" ? "r":"rx"),ry=try n(tag=="circle" ? "r":"ry")
                guard rx>0,ry>0 else{throw Failure.invalid};path.addEllipse(in:CGRect(x:x-rx,y:y-ry,width:2*rx,height:2*ry))
            case "line":
                path.move(to:CGPoint(x:try n("x1"),y:try n("y1")));path.addLine(to:CGPoint(x:try n("x2"),y:try n("y2")))
            case "polyline","polygon":
                guard let raw=attrs["points"] else{throw Failure.invalid}
                let pts=try DrawingSVGImport.numbers(raw);guard pts.count>=4,pts.count%2==0,pts.count<=40000 else{throw Failure.invalid}
                path.move(to:CGPoint(x:pts[0],y:pts[1]))
                for i in stride(from:2,to:pts.count,by:2){path.addLine(to:CGPoint(x:pts[i],y:pts[i+1]))}
                if tag=="polygon"{path.closeSubpath()}
            case "path":
                guard let raw=attrs["d"] else{throw Failure.invalid};return try DrawingSVGImport.parsePath(raw)
            default:throw Failure.unsupported
            }
            return path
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
            if let cap=attrs["stroke-linecap"]{guard ["butt","round","square"].contains(cap)else{throw Failure.unsupported};style.cap=cap=="round" ? .round:cap=="square" ? .square:.butt}
            if let join=attrs["stroke-linejoin"]{guard ["miter","round","bevel"].contains(join)else{throw Failure.unsupported};style.join=join=="round" ? .round:join=="bevel" ? .bevel:.miter}
            if let fillRule=attrs["fill-rule"]{guard ["nonzero","evenodd"].contains(fillRule)else{throw Failure.unsupported};style.evenOdd=fillRule=="evenodd"}
            if let transform=attrs["transform"]{style.transform=style.transform.concatenating(try DrawingSVGImport.parseTransform(transform))}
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
        if value=="none"{return nil}
        let names:[String:UInt32]=["black":0x000000,"white":0xFFFFFF,"red":0xFF0000,"green":0x008000,"blue":0x0000FF,"yellow":0xFFFF00,"orange":0xFFA500,"purple":0x800080,"gray":0x808080,"grey":0x808080,"brown":0xA52A2A,"navy":0x000080,"olive":0x808000,"teal":0x008080,"pink":0xFFC0CB,"gold":0xFFD700,"lime":0x00FF00,"aqua":0x00FFFF,"maroon":0x800000,"silver":0xC0C0C0]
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
            case "matrix":guard vals.count==6 else{throw Failure.invalid};next=CGAffineTransform(a:vals[0],b:vals[1],c:vals[2],d:vals[3],tx:vals[4],ty:vals[5])
            default:throw Failure.unsupported
            }
            t=t.concatenating(next)
            guard [t.a,t.b,t.c,t.d,t.tx,t.ty].allSatisfy({$0.isFinite && abs($0)<=1_000_000})else{throw Failure.invalid}
        }
        return t
    }
    private static func parsePath(_ raw:String)throws->CGPath{
        let values=try tokens(raw,pattern:numberPattern+"|[A-Za-z]")
        guard !values.isEmpty else{throw Failure.invalid}
        var i=0,command:Character=" ",current=CGPoint.zero,subpath=CGPoint.zero,lastCubic:CGPoint?,lastQuad:CGPoint?
        var started=false
        let p=CGMutablePath()
        func isLetter(_ token:String)->Bool{token.count==1 && token.first?.isLetter==true}
        func nextNumber()throws->CGFloat{guard i<values.count,!isLetter(values[i])else{throw Failure.invalid};defer{i+=1};return try number(values[i])}
        func readPoint(_ relative:Bool)throws->CGPoint{let x=try nextNumber(),y=try nextNumber();return CGPoint(x:x+(relative ? current.x:0),y:y+(relative ? current.y:0))}
        while i<values.count{
            if isLetter(values[i]){command=values[i].first!;i+=1}
            else if command==" " || command.lowercased()=="z"{throw Failure.invalid}
            let relative=command.isLowercase,op=command.uppercased()
            guard started || op=="M" else{throw Failure.invalid}
            let old=current
            switch op{
            case "M":let point=try readPoint(relative);p.move(to:point);current=point;subpath=point;started=true;command=relative ? "l":"L";lastCubic=nil;lastQuad=nil
            case "L":let point=try readPoint(relative);p.addLine(to:point);current=point;lastCubic=nil;lastQuad=nil
            case "H":let x=try nextNumber();current=CGPoint(x:x+(relative ? current.x:0),y:current.y);p.addLine(to:current);lastCubic=nil;lastQuad=nil
            case "V":let y=try nextNumber();current=CGPoint(x:current.x,y:y+(relative ? current.y:0));p.addLine(to:current);lastCubic=nil;lastQuad=nil
            case "C":
                let a=try readPoint(relative),b=try readPoint(relative),end=try readPoint(relative)
                p.addCurve(to:end,control1:a,control2:b);current=end;lastCubic=b;lastQuad=nil
            case "S":
                let a=lastCubic.map{CGPoint(x:2*old.x-$0.x,y:2*old.y-$0.y)} ?? old
                let b=try readPoint(relative),end=try readPoint(relative)
                p.addCurve(to:end,control1:a,control2:b);current=end;lastCubic=b;lastQuad=nil
            case "Q":
                let a=try readPoint(relative),end=try readPoint(relative)
                p.addQuadCurve(to:end,control:a);current=end;lastQuad=a;lastCubic=nil
            case "T":
                let a=lastQuad.map{CGPoint(x:2*old.x-$0.x,y:2*old.y-$0.y)} ?? old
                let end=try readPoint(relative);p.addQuadCurve(to:end,control:a);current=end;lastQuad=a;lastCubic=nil
            case "Z":p.closeSubpath();current=subpath;lastQuad=nil;lastCubic=nil
            default:throw Failure.unsupported
            }
            guard current.x.isFinite,current.y.isFinite,abs(current.x)<=1_000_000,abs(current.y)<=1_000_000 else{throw Failure.invalid}
        }
        guard started else{throw Failure.invalid};return p
    }
}

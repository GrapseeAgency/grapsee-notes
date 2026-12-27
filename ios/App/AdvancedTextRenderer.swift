import UIKit
import CoreText
import CoreGraphics
/// Actual bundled variable font descriptors and native glyph paths.
enum AdvancedTextRenderer{
    private static let fonts=NSCache<NSString,UIFont>()
    static func uiFont(family:String,weight:Int,italic:Bool,size:CGFloat)->UIFont?{
        let key="\(family)/\(weight)/\(italic)/\(size)" as NSString;if let font=fonts.object(forKey:key){return font}
        let result:UIFont
        switch family{
        case "cormorant-garamond","fraunces":
            let stem=family=="fraunces" ? "Fraunces":"CormorantGaramond",file=stem+(italic ? "-Italic":"-Roman")
            guard let url=Bundle.main.url(forResource:file,withExtension:"ttf",subdirectory:"AdvancedFonts") ?? Bundle.main.url(forResource:file,withExtension:"ttf") else{return nil}
            CTFontManagerRegisterFontsForURL(url as CFURL,.process,nil)
            guard let descriptors=CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],let d=descriptors.first else{return nil}
            let original=CTFontCreateWithFontDescriptor(d,size,nil);let name=CTFontCopyPostScriptName(original) as String
            let actual=family=="fraunces" ? min(900,max(100,weight)):min(700,max(300,weight))
            let attrs:[UIFontDescriptor.AttributeName:Any]=[.name:name,UIFontDescriptor.AttributeName(rawValue:kCTFontVariationAttribute as String):[NSNumber(value:0x77676874):NSNumber(value:actual)]]
            result=UIFont(descriptor:UIFontDescriptor(fontAttributes:attrs),size:size)
        case "serif","system-serif","sans","system-sans","mono","system-mono":
            let weights:[UIFont.Weight]=[.ultraLight,.thin,.light,.regular,.medium,.semibold,.bold,.heavy,.black];let w=weights[min(8,max(0,(weight-100)/100))]
            var font=(family=="mono" || family=="system-mono") ? UIFont.monospacedSystemFont(ofSize:size,weight:w):UIFont.systemFont(ofSize:size,weight:w)
            if family=="serif" || family=="system-serif",let d=font.fontDescriptor.withDesign(.serif){font=UIFont(descriptor:d,size:size)}
            if italic,let d=font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(.traitItalic)){font=UIFont(descriptor:d,size:size)};result=font
        default:return nil
        }
        fonts.setObject(result,forKey:key);return result
    }
    private static func ctFont(_ style:AdvancedTextStyle)->CTFont?{
        let size=CGFloat(style.fontSize)
        if style.family=="cormorant-garamond" || style.family=="fraunces"{
            let stem=style.family=="fraunces" ? "Fraunces":"CormorantGaramond",file=stem+(style.italic ? "-Italic":"-Roman")
            guard let url=Bundle.main.url(forResource:file,withExtension:"ttf",subdirectory:"AdvancedFonts") ?? Bundle.main.url(forResource:file,withExtension:"ttf") else{return nil}
            CTFontManagerRegisterFontsForURL(url as CFURL,.process,nil)
            guard let ds=CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],let d=ds.first else{return nil}
            let actual=style.family=="fraunces" ? min(900,max(100,style.weight)):min(700,max(300,style.weight))
            let attrs=[kCTFontVariationAttribute as String:[NSNumber(value:0x77676874):NSNumber(value:actual)]] as CFDictionary
            return CTFontCreateWithFontDescriptor(CTFontDescriptorCreateCopyWithAttributes(d,attrs),size,nil)
        }
        guard let f=uiFont(family:style.family,weight:style.weight,italic:style.italic,size:size)else{return nil};return CTFontCreateWithName(f.fontName as CFString,size,nil)
    }
    private static func color(_ hex:String,alpha:CGFloat=1)->UIColor{let v=UInt32(hex.dropFirst(),radix:16) ?? 0xffffff;return UIColor(red:CGFloat((v>>16)&255)/255,green:CGFloat((v>>8)&255)/255,blue:CGFloat(v&255)/255,alpha:alpha)}
    static func draw(_ object:DrawingObject,context ctx:CGContext,size s:CGSize){
        guard let style=object.advancedText,let anchor=object.points.first else{return};let x=CGFloat(anchor.x)*s.width,y=CGFloat(anchor.y)*s.height,fs=CGFloat(style.fontSize)
        let font=ctFont(style) ?? CTFontCreateWithName("Georgia" as CFString,fs,nil);let path=CGMutablePath();let text=style.rendered(object.text)
        ctx.saveGState();defer{ctx.restoreGState()};ctx.translateBy(x:x,y:y);ctx.rotate(by:CGFloat(object.rotation*Double.pi/180));ctx.scaleBy(x:CGFloat(object.scaleX),y:CGFloat(object.scaleY));ctx.concatenate(CGAffineTransform(a:1,b:CGFloat(object.skewY),c:CGFloat(object.skewX),d:1,tx:0,ty:0));ctx.translateBy(x:-x,y:-y)
        var decorations=[(CGPoint,CGPoint)]()
        for (index,value) in text.components(separatedBy:.newlines).enumerated(){
            guard !value.isEmpty else{continue};let attrs:[NSAttributedString.Key:Any]=[NSAttributedString.Key(kCTFontAttributeName as String):font,.kern:style.tracking]
            let line=CTLineCreateWithAttributedString(NSAttributedString(string:value,attributes:attrs));let lineWidth=CGFloat(CTLineGetTypographicBounds(line,nil,nil,nil));let baseline=y+CGFloat(index)*fs*CGFloat(style.lineHeight)
            let left=x-(style.alignment=="center" ? lineWidth/2:style.alignment=="right" ? lineWidth:0)
            var samples:[GeometryPoint]?=nil
            if let contour=object.advancedTextPath?.contours.first,let physical=try? DrawingGeometry.transform(path:contour,scaleX:Double(s.width),scaleY:Double(s.height)),let points=try? DrawingGeometry.flatten(path:physical,tolerance:0.35){samples=points.map{GeometryPoint(x:$0.x,y:$0.y+Double(index)*style.fontSize*style.lineHeight)}}
            else if style.warp != "none",abs(style.warpAmount)>0.00001{let amplitude=style.warpAmount*style.fontSize*2;samples=(0...96).map{i in let t=Double(i)/96;return GeometryPoint(x:Double(left)+t*Double(max(1,lineWidth)),y:Double(baseline)-amplitude*(style.warp=="arc" ? 4*t*(1-t):sin(2*Double.pi*t)))}}
            var distances:[Double]=[0];if let samples,samples.count>1{for i in 1..<samples.count{distances.append(distances.last!+hypot(samples[i].x-samples[i-1].x,samples[i].y-samples[i-1].y))}}
            let length=distances.last ?? 0,fit=length>0 ? min(1,length/Double(max(1,lineWidth))):1.0
            let offset=style.alignment=="center" ? max(0,(length-Double(lineWidth)*fit)/2):style.alignment=="right" ? max(0,length-Double(lineWidth)*fit):0
            func position(_ distance:Double)->(CGPoint,CGFloat){guard let points=samples,points.count>1,length>0 else{return(CGPoint(x:left+CGFloat(distance),y:baseline),0)};let q=min(length,max(0,distance*fit+offset));let i=min(points.count-1,max(1,distances.firstIndex(where:{$0>=q}) ?? points.count-1));let a=points[i-1],b=points[i],d=max(1e-9,distances[i]-distances[i-1]),t=(q-distances[i-1])/d;return(CGPoint(x:a.x+(b.x-a.x)*t,y:a.y+(b.y-a.y)*t),CGFloat(atan2(b.y-a.y,b.x-a.x)))}
            let runs=CTLineGetGlyphRuns(line) as NSArray
            for case let run as CTRun in runs{
                let count=CTRunGetGlyphCount(run);guard count>0 else{continue};var glyphs=[CGGlyph](repeating:0,count:count),positions=[CGPoint](repeating:.zero,count:count);CTRunGetGlyphs(run,CFRange(location:0,length:0),&glyphs);CTRunGetPositions(run,CFRange(location:0,length:0),&positions)
                let attributes=CTRunGetAttributes(run) as NSDictionary;let runFont=(attributes[kCTFontAttributeName] as? CTFont) ?? font
                for i in 0..<count{let pos=positions[i],(location,angle)=position(Double(pos.x));let matrix=CGAffineTransform(translationX:location.x,y:location.y).rotated(by:angle).scaledBy(x:CGFloat(fit),y:-1).translatedBy(x:0,y:pos.y)
                    if let glyph=CTFontCreatePathForGlyph(runFont,glyphs[i],nil){path.addPath(glyph,transform:matrix)}else{
                        ctx.saveGState();ctx.concatenate(matrix);ctx.setFillColor(color(style.fillColor,alpha:CGFloat(style.fillOpacity*object.opacity)).cgColor);var g=glyphs[i],q=CGPoint.zero;CTFontDrawGlyphs(runFont,&g,&q,1,ctx);ctx.restoreGState()
                    }
                }
            }
            if style.underline || style.strike{let a=position(0).0,b=position(Double(lineWidth)).0;for shift in [style.underline ? fs*0.15:0,style.strike ? -fs*0.32:0] where shift != 0{decorations.append((CGPoint(x:a.x,y:a.y+shift),CGPoint(x:b.x,y:b.y+shift)))}}
        }
        let alpha=CGFloat(object.opacity),amount=CGFloat(style.effectAmount),fill=color(style.fillColor,alpha:alpha*CGFloat(style.fillOpacity)),effect=color(style.effectColor,alpha:alpha)
        if amount>0,style.effect=="emboss"{for (dx,shade) in [(-fs*amount*0.045,UIColor.white),(fs*amount*0.045,effect)]{ctx.saveGState();ctx.translateBy(x:dx,y:dx);ctx.setFillColor(shade.withAlphaComponent(alpha*amount*0.75).cgColor);ctx.addPath(path);ctx.fillPath();ctx.restoreGState()}}
        if amount>0,style.effect=="outline"{ctx.setStrokeColor(effect.cgColor);ctx.setLineWidth(max(0.5,fs*amount*0.17));ctx.setLineJoin(.round);ctx.addPath(path);ctx.strokePath()}
        if let stroke=style.strokeColor,style.strokeWidth>0{ctx.setStrokeColor(color(stroke,alpha:alpha).cgColor);ctx.setLineWidth(CGFloat(style.strokeWidth));ctx.setLineJoin(.round);ctx.addPath(path);ctx.strokePath()}
        ctx.saveGState();if amount>0,style.effect=="shadow"{ctx.setShadow(offset:CGSize(width:fs*amount*0.14,height:fs*amount*0.16),blur:fs*amount*0.22,color:effect.cgColor)};if amount>0,style.effect=="glow"{ctx.setShadow(offset:.zero,blur:fs*amount*0.35,color:effect.cgColor)};ctx.setFillColor(fill.cgColor);ctx.addPath(path);ctx.fillPath();ctx.restoreGState()
        if amount>0,style.effect=="texture",let tile=DrawingStudioRenderer.advancedPaperTile(surfaceId:"canvas",backgroundHex:style.fillColor),let cg=tile.cgImage{ctx.saveGState();ctx.addPath(path);ctx.clip();ctx.setAlpha(alpha*CGFloat(style.fillOpacity)*amount);let rect=path.boundingBoxOfPath;ctx.draw(cg,in:CGRect(x:rect.minX,y:rect.minY,width:CGFloat(cg.width),height:CGFloat(cg.height)),byTiling:true);ctx.restoreGState()}
        ctx.setStrokeColor(fill.cgColor);ctx.setLineWidth(max(0.5,fs*0.045));for (a,b) in decorations{ctx.move(to:a);ctx.addLine(to:b);ctx.strokePath()}
    }
}

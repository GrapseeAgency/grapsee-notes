import Foundation
import CoreGraphics
import UIKit

/// Render the actual persisted graph with attached connectors, node paths and user labels.
enum AdvancedDiagramMedia{
    private static let routeCache=DiagramRouteCache()
    private static func color(_ hex:String,_ opacity:Double)->UIColor{
        let value=UInt32(hex.dropFirst(),radix:16) ?? 0
        return UIColor(red:CGFloat((value>>16)&255)/255,green:CGFloat((value>>8)&255)/255,blue:CGFloat(value&255)/255,alpha:CGFloat(opacity))
    }
    static func path(_ geometry:GeometryPath)->CGPath{
        let p=CGMutablePath(),nodes=geometry.nodes
        func point(_ v:GeometryPoint)->CGPoint{CGPoint(x:CGFloat(v.x),y:CGFloat(v.y))}
        p.move(to:point(nodes[0].point))
        for i in 0..<(nodes.count-(geometry.closed ? 0:1)){
            let a=nodes[i],b=nodes[(i+1)%nodes.count]
            if a.outgoing==nil,b.incoming==nil{p.addLine(to:point(b.point))}
            else{p.addCurve(to:point(b.point),control1:point(a.outgoing ?? a.point),control2:point(b.incoming ?? b.point))}
        }
        if geometry.closed{p.closeSubpath()};return p
    }
    private static func family(_ value:String)->String{
        switch value{case "Fraunces":return "fraunces";case "system-serif":return "serif";case "system-sans","system":return "sans";case "system-mono":return "mono";default:return value}
    }
    private static func font(_ style:AdvancedDiagramStyle,size:CGFloat)->UIFont?{
        let f=family(style.fontFamily),weight=style.bold ? 700:400
        if let selected=DrawingStudioRenderer.advancedUIFont(family:f,weight:weight,italic:style.italic,size:size){return selected}
        guard ["serif","sans","mono"].contains(f)else{return nil}
        let base=f=="mono" ? UIFont.monospacedSystemFont(ofSize:size,weight:style.bold ? .bold:.regular):UIFont.systemFont(ofSize:size,weight:style.bold ? .bold:.regular)
        let descriptor=f=="serif" ? (base.fontDescriptor.withDesign(.serif) ?? base.fontDescriptor):base.fontDescriptor
        var traits: UIFontDescriptor.SymbolicTraits=[]
        if style.bold{traits.insert(.traitBold)};if style.italic{traits.insert(.traitItalic)}
        return UIFont(descriptor:descriptor.withSymbolicTraits(traits) ?? descriptor,size:size)
    }
    static func isFontAvailable(_ style:AdvancedDiagramStyle)->Bool{font(style,size:24) != nil}
    /// Returns false only for invalid setup or unavailable named font. No hidden sample art.
    @discardableResult static func draw(context:CGContext,layer:DrawingLayer,size:CGSize,sourceWidth:Int?=nil)->Bool{
        guard let graph=layer.advancedDiagramGraph else{return true}
        let base=layer.advancedDiagramStyle ?? AdvancedDiagramStyle()
        guard graph.isValid(normalized:true),base.isValid,size.width.isFinite,size.height.isFinite,size.width>0,size.height>0 else{return false}
        let w=max(1,min(4096,Int(size.width.rounded()))),h=max(1,min(4096,Int(size.height.rounded())))
        guard let physical=try? AdvancedDiagramState.physical(graph:graph,width:w,height:h)else{return false}
        let scale=Double(size.width)/Double(max(1,sourceWidth ?? w)),radius=base.cornerRadius*scale
        context.saveGState();defer{context.restoreGState()}
        context.setLineCap(.round);context.setLineJoin(.round)
        let routed=routeCache.resolve(graph:physical,width:w,height:h,radius:radius,radiusScale:scale)
        for (i,edge) in physical.edges.enumerated(){
            guard let connector=routed.paths[i]else{continue}
            let style=edge.paint?.resolve(base) ?? base
            context.setStrokeColor(color(style.strokeColor,style.opacity).cgColor)
            context.setLineWidth(CGFloat(max(0.5,style.connectorWidth*scale)))
            context.setLineDash(phase:0,lengths:edge.style=="dashed" ? [CGFloat(max(2,6*scale)),CGFloat(max(2,4*scale))]:[])
            context.addPath(path(connector));context.strokePath();context.setLineDash(phase:0,lengths:[])
            if let arrows=try? DrawingDiagramLayout.arrowheads(path:connector,edge:edge,size:max(6,12*scale)){
                for arrow in arrows{context.addPath(path(arrow));context.strokePath()}
            }
        }
        var fontsAvailable=true
        UIGraphicsPushContext(context);defer{UIGraphicsPopContext()}
        for node in physical.nodes{
            let style=node.paint?.resolve(base) ?? base
            let stroke=color(style.strokeColor,style.opacity),fill=color(style.fillColor,style.opacity),text=color(style.textColor,style.opacity)
            let chosen=font(style,size:CGFloat(max(1,style.fontSize*scale))),fallback=UIFont.systemFont(ofSize:CGFloat(max(1,style.fontSize*scale)))
            let paragraph=NSMutableParagraphStyle();paragraph.alignment=style.textAlign=="left" ? .left:style.textAlign=="right" ? .right:.center;paragraph.lineBreakMode = .byTruncatingTail
            var attributes:[NSAttributedString.Key:Any]=[.font:chosen ?? fallback,.foregroundColor:text,.paragraphStyle:paragraph]
            if style.underline{attributes[.underlineStyle]=NSUnderlineStyle.single.rawValue}
            if chosen==nil{fontsAvailable=false}
            guard let geometry=try? DrawingDiagramLayout.nodePath(node:node,cornerRadius:radius,radiusScale:scale)else{continue};let shape=path(geometry)
            context.saveGState()
            if style.shadow{context.setShadow(offset:CGSize(width:CGFloat(2*scale),height:CGFloat(3*scale)),blur:CGFloat(max(1,3*scale)),color:UIColor(white:0,alpha:CGFloat(style.opacity*0.37)).cgColor)}
            context.setFillColor(fill.cgColor);context.addPath(shape);context.fillPath();context.restoreGState()
            context.setStrokeColor(stroke.cgColor);context.setLineWidth(CGFloat(max(0.5,style.strokeWidth*scale)));context.addPath(shape);context.strokePath()
            let r=CGRect(x:CGFloat(node.rect.x),y:CGFloat(node.rect.y),width:CGFloat(node.rect.width),height:CGFloat(node.rect.height))
            let padding=CGFloat(max(2,style.strokeWidth*scale+4*scale)),inner=r.insetBy(dx:padding,dy:padding)
            if !node.title.isEmpty,inner.width>0,inner.height>0{
                let title=NSAttributedString(string:node.title,attributes:attributes)
                let bounds=title.boundingRect(with:inner.size,options:[.usesLineFragmentOrigin,.usesFontLeading],context:nil)
                let height=min(inner.height,ceil(max(1,bounds.height))),label=CGRect(x:inner.minX,y:inner.midY-height/2,width:inner.width,height:height)
                context.saveGState();context.addPath(shape);context.clip();title.draw(with:label,options:[.usesLineFragmentOrigin,.usesFontLeading,.truncatesLastVisibleLine],context:nil);context.restoreGState()
            }
        }
        return fontsAvailable
    }
}

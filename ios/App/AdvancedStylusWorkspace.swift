import Foundation
import SwiftUI
import UIKit

private enum InputWorkspaceTab:String,CaseIterable,Identifiable{
    case stylus,gestures,canvas,palm,advanced
    var id:String{rawValue}
    var title:String{switch self{case .stylus:return "Stylus & Pen";case .gestures:return "Gestures";case .canvas:return "Canvas Interaction";case .palm:return "Palm Rejection";case .advanced:return "Advanced"}}
    var subtitle:String{switch self{case .stylus:return "Pressure, tilt, calibration";case .gestures:return "Touch and pen shortcuts";case .canvas:return "Pan, zoom, rotate, navigate";case .palm:return "Avoid unintended touches";case .advanced:return "Application input settings"}}
    var icon:String{switch self{case .stylus:return "pencil.tip";case .gestures:return "hand.tap";case .canvas:return "arrow.up.and.down.and.arrow.left.and.right";case .palm:return "hand.raised";case .advanced:return "slider.horizontal.3"}}
}
private struct StylusReceipt:Equatable{
    let pencil:Bool,pressure:Double?,tilt:Double?,x:Double,y:Double
}

/// Real app-level settings. Public iOS touch events can report Pencil force and
/// altitude when observed, but not an arbitrary hardware brand/battery or OS
/// calibration. The inspector deliberately never invents those states.
@MainActor
struct AdvancedStylusWorkspace:View{
    var modern=ModernStudioAppearance()
    @Binding var engine:DrawingEngine
    @Environment(\.advancedLayoutVisibility) private var layout
    let metrics:AdvancedMetrics
    let onPageChange:(AdvancedDrawingPage)->Void
    let onClose:()->Void
    let onPaperMore:()->Void
    let paperZoom:Double
    let paperFullTools:Bool
    @Environment(\.grapseePaperEnabled) private var paper
    @Environment(\.colorScheme) private var scheme
    @State private var paperMore=false
    @State private var paperResetPad=0
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    @State private var tab:InputWorkspaceTab = .stylus
    @State private var sample:StylusReceipt?
    @State private var lastCalibration:StylusReceipt?
    @State private var offsetSamples:[CGPoint]=[]
    @State private var calibrating=false
    @State private var message=""
    @State private var showCurve=true
    private var settings:AdvancedInputSettings{engine.document.advancedInputSettings ?? AdvancedInputSettings()}
    var body:some View{
        ZStack{
            if paper && !paperFullTools{paperStylusPage}else{
            VStack(spacing:metrics.gap){
                hero
                HStack(alignment:.top,spacing:metrics.gap){
                    if layout.left{navigation.frame(width:metrics.x(252))}
                    ScrollView(.vertical,showsIndicators:true){VStack(spacing:metrics.gap){
                        profile
                        if tab == .stylus || tab == .advanced{HStack(alignment:.top,spacing:metrics.gap){pressurePanel;if layout.right{tiltPanel}}}
                        if tab == .stylus || tab == .gestures || tab == .palm || tab == .canvas{HStack(alignment:.top,spacing:metrics.gap){palmPanel;if layout.right{gesturePanel}}}
                        if layout.bottom && (tab == .stylus || tab == .advanced){calibrationPanel}
                        if tab == .canvas{canvasPanel}
                    }.padding(.bottom,6)}
                }.frame(maxHeight:.infinity)
            }.background(modern.background).foregroundStyle(modern.ink)
            }
            if !message.isEmpty{VStack{Spacer();Text(message).font(.caption).padding(10).modifier(ModernStudioPlate(radius:10)).padding(8).accessibilityIdentifier("advanced-stylus-feedback")}.allowsHitTesting(false)}
        }
    }
    private var paperStylusPage:some View{
        PaperAdvancedColumns(engine:$engine,page:.stylus,onPage:onPageChange,onClose:onClose,onMore:onPaperMore,showLeft:layout.left,showRight:layout.right,center:{
            PaperModernZoom(value:paperZoom){paperPressureWorkspace}
        },inspector:{
            ScrollView(.vertical,showsIndicators:false){
                VStack(alignment:.leading,spacing:3){
                    PaperAdvancedSegments(items:[InputWorkspaceTab.stylus,.gestures],selection:tab == .stylus ? .stylus:.gestures,
                        title:{$0 == .stylus ? "Stylus":"Gestures"},id:{"advanced-stylus-tab-"+$0.rawValue},choose:{tab=$0})
                    if tab == .stylus{
                        Toggle("Pressure sensitivity",isOn:Binding(get:{settings.pressureEnabled != false},set:{value in update{$0.pressureEnabled=value}}))
                            .font(GrapseePaperTypography.font(13)).tint(p.primaryFill).frame(minHeight:44).accessibilityIdentifier("paper-stylus-pressure-enabled")
                        Toggle("Tilt shading",isOn:Binding(get:{settings.tiltEnabled != false},set:{value in update{$0.tiltEnabled=value}}))
                            .font(GrapseePaperTypography.font(13)).tint(p.primaryFill).frame(minHeight:44).accessibilityIdentifier("advanced-stylus-tilt-enabled")
                        Toggle("Palm rejection",isOn:binding(\.palmRejection)).font(GrapseePaperTypography.font(13)).tint(p.primaryFill).frame(minHeight:44)
                            .accessibilityIdentifier("advanced-stylus-palm-rejection")
                        PaperAdvancedMenu(title:"Double tap",items:["none","eraser","undo","redo"],selection:settings.pencilDoubleTap ?? "none",
                            label:{$0=="none" ? "Off":$0.capitalized},id:"paper-stylus-double-tap",choose:{value in update{$0.pencilDoubleTap=value}})
                        PaperAdvancedMenu(title:"Drawing hand",items:["right","left"],selection:settings.drawingHand ?? "right",
                            label:{$0.capitalized},id:"paper-stylus-hand",choose:{value in update{$0.drawingHand=value}})
                        PaperCopy(value:"Double tap uses supported Apple Pencil hardware. Drawing hand swaps workspace panels.",size:11,color:p.secondary)
                        DisclosureGroup(isExpanded:$paperMore){
                            pressurePanel;tiltPanel;calibrationPanel
                        }label:{PaperCopy(value:"More stylus settings",size:13,bold:true,color:p.secondary).frame(minHeight:44)}
                    }else{
                        gesturePanel
                        palmPanel
                        canvasPanel
                    }
                }.padding(.horizontal,18).padding(.vertical,15)
            }.accessibilityIdentifier("paper-stylus-inspector")
        })
    }
    private var paperPressureWorkspace:some View{
        GeometryReader{geo in
            VStack(alignment:.leading,spacing:0){
                HStack{
                    PaperCopy(value:"Pressure curve",size:16,bold:true,color:p.text)
                    Spacer()
                    Button("Reset"){
                        update{$0.pressureCurve=[0,1.0/3,2.0/3,1]}
                        sample=nil;paperResetPad+=1
                    }.font(GrapseePaperTypography.font(12.5,bold:true)).foregroundStyle(p.action)
                        .frame(minHeight:44).contentShape(Rectangle()).accessibilityIdentifier("paper-stylus-curve-reset")
                }
                HStack(alignment:.top,spacing:14){
                    VStack(spacing:5){
                        PressureCurveGraph(points:settings.pressureCurve,onChange:{points in update{$0.pressureCurve=points}},paperPalette:p)
                            .frame(maxWidth:.infinity,maxHeight:.infinity)
                            .background(p.fill,in:RoundedRectangle(cornerRadius:6)).accessibilityIdentifier("advanced-stylus-pressure-curve")
                        HStack{PaperCopy(value:"Light",size:11.5,color:p.secondary);Spacer();PaperCopy(value:"Firm",size:11.5,color:p.secondary)}
                    }.frame(width:max(105,(geo.size.width-52)*0.54))
                    VStack(spacing:5){
                        StylusSamplePad(calibrating:false,settings:settings,onSample:{sample=$0},paperDark:p.dark)
                            .id(paperResetPad).frame(maxWidth:.infinity,maxHeight:.infinity)
                            .clipShape(RoundedRectangle(cornerRadius:11)).accessibilityIdentifier("advanced-stylus-test-pad")
                        PaperCopy(value:"Test area",size:11.5,bold:true,color:p.text)
                    }.frame(maxWidth:.infinity)
                }.frame(maxHeight:.infinity)
                if let sample{
                    profileObserved(sample).font(.caption2)
                    profileReading(sample)
                }else{
                    PaperCopy(value:"Draw here to inspect actual pressure and tilt.",size:11,color:p.secondary)
                }
            }.padding(.horizontal,17).padding(.bottom,7)
                .background(p.surface,in:RoundedRectangle(cornerRadius:5)).padding(.horizontal,13).padding(.vertical,12)
        }
    }
    private var hero:some View{
        HStack(spacing:metrics.gap){
            Image(systemName:"pencil.tip").font(.system(size:metrics.font(42,floor:22))).foregroundStyle(modern.highlight).frame(width:max(51,metrics.x(80)),height:max(48,metrics.x(72))).modifier(ModernStudioPlate(radius:14))
            VStack(alignment:.leading,spacing:4){Text("Stylus & Gesture Settings").font(.system(size:metrics.font(35,floor:23),weight:.semibold,design:.serif)).lineLimit(1);Text("Fine-tune your pen, gestures and drawing experience").font(.system(size:metrics.font(19,floor:12))).foregroundStyle(modern.secondary).lineLimit(2)}
            Spacer(minLength:0)
            if !modern.enabled{Image("advanced_modern_stylus_night").resizable().scaledToFill().frame(width:metrics.x(580),height:max(67,metrics.x(105))).clipped().accessibilityHidden(true).allowsHitTesting(false)}
        }.padding(7).modifier(ModernStudioPlate(radius:14))
    }
    private var navigation:some View{
        ModernStudioPanel(metrics:metrics,id:"advanced-stylus-navigation",padding:10){
            VStack(spacing:6){ForEach(InputWorkspaceTab.allCases){section in
                Button{tab=section}label:{HStack(spacing:7){Image(systemName:section.icon).font(.system(size:metrics.font(28,floor:16))).foregroundStyle(modern.highlight);VStack(alignment:.leading,spacing:3){Text(section.title).font(.system(size:metrics.font(19,floor:12),weight:.semibold));Text(section.subtitle).font(.system(size:metrics.font(14,floor:10))).foregroundStyle(modern.secondary).lineLimit(2)};Spacer(minLength:1)}.padding(7).frame(minHeight:metrics.hit(64)).background{if tab==section{Color.clear.modifier(ModernStudioPlate(selected:true,radius:12))}}.contentShape(Rectangle())}.accessibilityIdentifier("advanced-stylus-tab-"+section.rawValue)
            };Spacer(minLength:5);if !modern.enabled{Image("advanced_modern_stylus_lantern").resizable().scaledToFit().frame(maxHeight:metrics.x(197)).accessibilityHidden(true).allowsHitTesting(false)}}
        }
    }
    private var profile:some View{
        ModernStudioSection(title:"Stylus Profile",subtitle:"Application input profile · offline",icon:"pencil.tip",metrics:metrics){
            HStack(alignment:.center,spacing:metrics.gap){
                profileDetails
                if !modern.enabled{profileArtwork}
            }
        }
    }
    private var profileDetails:some View{
        VStack(alignment:.leading,spacing:6){
            Label("Grapsee custom input settings",systemImage:"slider.horizontal.3").font(.headline)
            if let sample{
                profileObserved(sample)
                profileReading(sample)
            }else{
                Text("No input sample yet. Draw on the test pad to inspect actual touch or Pencil events.")
                    .font(.caption).foregroundStyle(modern.secondary)
            }
            Text("Accessory connection, charge and hardware calibration are managed by iOS.")
                .font(.caption2).foregroundStyle(modern.secondary)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    private func profileObserved(_ sample:StylusReceipt)->some View{
        let title:String=sample.pencil ? "Apple Pencil input observed":"Touch input observed"
        let icon:String=sample.pencil ? "applepencil":"hand.tap"
        return Label(title,systemImage:icon).font(.caption).foregroundStyle(modern.highlight)
            .accessibilityIdentifier("advanced-stylus-input-observed")
    }
    private func profileReading(_ sample:StylusReceipt)->some View{
        let pressure:String=sample.pressure.map{String(format:"%.0f%%",$0*100)} ?? "Unavailable"
        let tilt:String=sample.tilt.map{String(format:"%.0f°",$0*90)} ?? "Unavailable"
        let reading:String="Pressure: "+pressure+" · Tilt: "+tilt
        return Text(reading).font(.caption).foregroundStyle(modern.secondary)
    }
    private var profileArtwork:some View{
        Image("advanced_modern_stylus_pen").resizable().scaledToFill()
            .frame(width:metrics.x(410),height:max(70,metrics.x(128))).clipped()
            .accessibilityHidden(true).allowsHitTesting(false)
    }
    private var pressurePanel:some View{
        ModernStudioSection(title:"Pressure Sensitivity",subtitle:"Control pressure response for actual strokes",icon:"waveform.path",metrics:metrics){
            HStack(alignment:.top,spacing:metrics.gap){
                PressureCurveGraph(points:settings.pressureCurve,onChange:{points in update{$0.pressureCurve=points}}).frame(height:max(94,metrics.x(145))).modifier(ModernStudioPlate(radius:9)).accessibilityIdentifier("advanced-stylus-pressure-curve")
                VStack(spacing:6){
                    ModernStudioMenu(title:"Response",values:["Linear","Soft","Firm","Custom"],selection:curveName,label:{$0},metrics:metrics,id:"advanced-stylus-curve-mode"){name in
                        switch name{case "Linear":update{$0.pressureCurve=[0,1.0/3,2.0/3,1]};case "Soft":update{$0.pressureCurve=[0,0.5,0.85,1]};case "Firm":update{$0.pressureCurve=[0,0.15,0.48,1]};default:showCurve=true}
                    }
                    ModernStudioValue(title:"Sensitivity",value:binding(\.pressureSensitivity),range:0.25...2,step:0.01,metrics:metrics,id:"advanced-stylus-pressure-sensitivity",scale:100)
                    ModernStudioValue(title:"Minimum pressure",value:binding(\.minimumPressure),range:0...1,step:0.01,metrics:metrics,id:"advanced-stylus-min-pressure",scale:100)
                }.frame(maxWidth:.infinity)
            }
            if showCurve{
                HStack(spacing:5){ForEach([1,2],id:\.self){index in
                    ModernStudioValue(title:"Point \(index)",value:curveBinding(index),range:0...1,step:0.01,metrics:metrics,id:"advanced-stylus-curve-point-\(index)",scale:100)
                }}
            }
        }
    }
    private var curveName:String{let p=settings.pressureCurve;guard p.count==4 else{return "Custom"};if abs(p[1]-1.0/3)<0.01 && abs(p[2]-2.0/3)<0.01{return "Linear"};if p==[0,0.5,0.85,1]{return "Soft"};if p==[0,0.15,0.48,1]{return "Firm"};return "Custom"}
    private func curveBinding(_ index:Int)->Binding<Double>{Binding(get:{settings.pressureCurve.indices.contains(index) ? settings.pressureCurve[index]:Double(index)/3},set:{value in update{next in guard next.pressureCurve.count==4 else{return};next.pressureCurve[index]=min(next.pressureCurve[index+1],max(next.pressureCurve[index-1],value))}})}
    private var tiltPanel:some View{
        ModernStudioSection(title:"Tilt & Angle",subtitle:"Real altitude mapping when supported by the input",icon:"angle",metrics:metrics){
            ModernStudioToggle(title:"Enable stylus tilt",value:Binding(get:{settings.tiltEnabled != false},set:{value in update{$0.tiltEnabled=value}}),id:"advanced-stylus-tilt-enabled")
            HStack(spacing:metrics.gap){
                TiltAngleDiagram(tilt:sample?.tilt,range:settings.tiltRange).frame(height:max(93,metrics.x(142))).modifier(ModernStudioPlate(radius:9))
                VStack(spacing:8){ModernStudioValue(title:"Tilt sensitivity",value:binding(\.tiltSensitivity),range:0.25...2,step:0.01,metrics:metrics,id:"advanced-stylus-tilt-sensitivity",scale:100);ModernStudioValue(title:"Tilt range",value:binding(\.tiltRange),range:0.1...1,step:0.01,metrics:metrics,id:"advanced-stylus-tilt-range",scale:90,suffix:"°")}
            }
        }
    }
    private var palmPanel:some View{
        ModernStudioSection(title:"Palm Rejection",subtitle:"Avoid unintended touches during drawing",icon:"hand.raised",metrics:metrics){
            HStack(spacing:metrics.gap){
                StylusSamplePad(calibrating:false,settings:settings,onSample:{sample=$0},paperDark:modern.enabled ? p.dark:nil).frame(height:max(86,metrics.x(125))).modifier(ModernStudioPlate(radius:10)).accessibilityIdentifier("advanced-stylus-test-pad")
                VStack(alignment:.leading,spacing:6){ModernStudioToggle(title:"Enable palm rejection",value:binding(\.palmRejection),id:"advanced-stylus-palm-rejection");ModernStudioToggle(title:"Allow finger drawing",value:binding(\.fingerDrawing),id:"advanced-stylus-finger-drawing");ModernStudioToggle(title:"Allow two-finger pan",value:binding(\.twoFingerPan),id:"advanced-stylus-two-finger-pan")}
            }
            Text("Use iOS Pencil/touch filtering; hardware palm classification remains managed by the operating system.").font(.caption2).foregroundStyle(modern.secondary)
        }
    }
    private var gesturePanel:some View{
        ModernStudioSection(title:"Gesture Mappings",subtitle:"Real touch and pen shortcuts",icon:"hand.tap",metrics:metrics){
            ModernStudioToggle(title:"Two-finger pan",value:binding(\.twoFingerPan),id:"advanced-gesture-pan")
            ModernStudioToggle(title:"Pinch to zoom",value:binding(\.pinchZoom),id:"advanced-gesture-pinch")
            ModernStudioToggle(title:"Rotate canvas (two fingers)",value:binding(\.twoFingerRotate),id:"advanced-gesture-rotate")
            ModernStudioMenu(title:"Two-finger tap",values:["none","undo","redo","fit"],selection:settings.twoFingerTap,label:{$0.capitalized},metrics:metrics,id:"advanced-gesture-two-tap"){value in update{$0.twoFingerTap=value}}
            ModernStudioMenu(title:"Three-finger tap",values:["none","undo","redo","fit"],selection:settings.threeFingerTap,label:{$0.capitalized},metrics:metrics,id:"advanced-gesture-three-tap"){value in update{$0.threeFingerTap=value}}
            ModernStudioMenu(title:"Three-finger swipe",values:["none","undo","redo","switch-tool"],selection:settings.threeFingerSwipe ?? "none",label:{$0.replacingOccurrences(of:"-",with:" ").capitalized},metrics:metrics,id:"advanced-gesture-three-swipe"){value in update{$0.threeFingerSwipe=value}}
        }
    }
    private var canvasPanel:some View{
        ModernStudioSection(title:"Canvas Interaction",subtitle:"Navigation gestures apply to the actual drawing view",icon:"square.dashed",metrics:metrics){
            ModernStudioToggle(title:"Pinch zoom",value:binding(\.pinchZoom),id:"advanced-canvas-gesture-zoom")
            ModernStudioToggle(title:"Two-finger pan",value:binding(\.twoFingerPan),id:"advanced-canvas-gesture-pan")
            ModernStudioToggle(title:"Rotate with two fingers",value:binding(\.twoFingerRotate),id:"advanced-canvas-gesture-rotate")
            StylusSamplePad(calibrating:false,settings:settings,onSample:{sample=$0},paperDark:modern.enabled ? p.dark:nil).frame(height:100).modifier(ModernStudioPlate(radius:10))
        }
    }
    private var calibrationPanel:some View{
        ModernStudioSection(title:"Stylus Calibration",subtitle:"Calibrate the application's document-coordinate offset; no hardware change",icon:"scope",metrics:metrics){
            HStack(spacing:metrics.gap){
                StylusSamplePad(calibrating:true,settings:settings,target:target,onSample:{receipt in sample=receipt;lastCalibration=receipt;if calibrating{applyCalibration(receipt)}},paperDark:modern.enabled ? p.dark:nil).frame(width:max(90,metrics.x(150)),height:max(88,metrics.x(122))).modifier(ModernStudioPlate(radius:12)).accessibilityIdentifier("advanced-stylus-calibration-pad")
                VStack(spacing:6){ModernStudioButton(title:calibrating ? "Target \(min(3,offsetSamples.count+1)) of 3":"Calibrate Input",icon:"scope",metrics:metrics,selected:calibrating,id:"advanced-stylus-calibrate"){offsetSamples=[];calibrating.toggle()};ModernStudioButton(title:"Reset offset",icon:"arrow.counterclockwise",metrics:metrics,id:"advanced-stylus-calibration-reset"){update{$0.offsetX=0;$0.offsetY=0};lastCalibration=nil;offsetSamples=[];calibrating=false}}
                VStack(alignment:.leading,spacing:5){
                    Text("Application offset").font(.headline)
                    Text(String(format:"X %.2f px · Y %.2f px",settings.offsetX,settings.offsetY)).font(.caption).accessibilityIdentifier("advanced-stylus-calibration-value")
                    if lastCalibration != nil{Text("Input sample captured").font(.caption2).foregroundStyle(modern.highlight)}
                    ModernStudioValue(title:"X offset",value:binding(\.offsetX),range:-64...64,step:0.5,metrics:metrics,id:"advanced-stylus-offset-x",suffix:" px")
                    ModernStudioValue(title:"Y offset",value:binding(\.offsetY),range:-64...64,step:0.5,metrics:metrics,id:"advanced-stylus-offset-y",suffix:" px")
                }.frame(maxWidth:.infinity,alignment:.leading)
            }
            ModernStudioButton(title:"Reset application input settings",icon:"arrow.counterclockwise",metrics:metrics,id:"advanced-stylus-reset"){if !engine.setAdvancedInputSettings(AdvancedInputSettings()){toast("Settings could not be reset")}else{toast("Application input settings reset")}}
        }
    }
    private let targets=[CGPoint(x:0.30,y:0.34),CGPoint(x:0.68,y:0.35),CGPoint(x:0.50,y:0.68)]
    private var target:CGPoint{calibrating ? targets[min(offsetSamples.count,targets.count-1)] : CGPoint(x:0.5,y:0.5)}
    private func applyCalibration(_ receipt:StylusReceipt){
        guard receipt.pencil else{toast("Use Apple Pencil for calibration. Touch does not change the stylus offset.");return}
        let dx=(Double(target.x)-receipt.x)*Double(engine.document.width),dy=(Double(target.y)-receipt.y)*Double(engine.document.height)
        guard abs(dx)<=64,abs(dy)<=64 else{toast("Tap nearer the highlighted target; this sample was not kept.");return}
        offsetSamples.append(.init(x:dx,y:dy))
        guard offsetSamples.count==targets.count else{return}
        let xs=offsetSamples.map(\.x).sorted(),ys=offsetSamples.map(\.y).sorted()
        guard xs.last!-xs.first!<=40,ys.last!-ys.first!<=40 else{offsetSamples=[];toast("Samples varied too much. Try the three targets again; your old offset is unchanged.");return}
        update{$0.offsetX=Double(xs[1]);$0.offsetY=Double(ys[1])};offsetSamples=[];calibrating=false
        toast("Three-point application offset saved. Hardware calibration was not changed.")
    }

    private func binding<T>(_ path:WritableKeyPath<AdvancedInputSettings,T>)->Binding<T>{Binding(get:{settings[keyPath:path]},set:{value in update{$0[keyPath:path]=value}})}
    private func update(_ change:(inout AdvancedInputSettings)->Void){var next=settings;change(&next);if !engine.setAdvancedInputSettings(next){toast(engine.lastError ?? "Input setting could not be applied")}}
    private func toast(_ value:String){message=value;Task{@MainActor in try? await Task.sleep(nanoseconds:2_400_000_000);if message==value{message=""}}}
}

private struct PressureCurveGraph:View{
    var modern=ModernStudioAppearance()
    let points:[Double]
    let onChange:([Double])->Void
    var paperPalette:GrapseePaperPalette?=nil
    @State private var dragging:Int?
    var body:some View{GeometryReader{g in
        let valid=points.count==4 ? points:[0,1.0/3,2.0/3,1]
        Canvas{context,size in
            let margin:CGFloat=10,w=max(1,size.width-2*margin),h=max(1,size.height-2*margin)
            var grid=Path();for i in 0...6{let x=margin+w*CGFloat(i)/6,y=margin+h*CGFloat(i)/6;grid.move(to:CGPoint(x:x,y:margin));grid.addLine(to:CGPoint(x:x,y:margin+h));grid.move(to:CGPoint(x:margin,y:y));grid.addLine(to:CGPoint(x:margin+w,y:y))};context.stroke(grid,with:.color((paperPalette?.divider ?? modern.border).opacity(0.65)),lineWidth:0.5)
            let nodes=valid.enumerated().map{CGPoint(x:margin+w*CGFloat($0.offset)/3,y:margin+h*CGFloat(1-$0.element))}
            var curve=Path();curve.move(to:nodes[0]);for point in nodes.dropFirst(){curve.addLine(to:point)};context.stroke(curve,with:.color(paperPalette?.action ?? modern.highlight),style:StrokeStyle(lineWidth:2.5,lineCap:.round,lineJoin:.round))
            for p in nodes{context.fill(Path(ellipseIn:CGRect(x:p.x-4,y:p.y-4,width:8,height:8)),with:.color(paperPalette?.action ?? modern.highlight))}
        }.contentShape(Rectangle()).gesture(DragGesture(minimumDistance:0).onChanged{value in
            let w=max(1,g.size.width-20),h=max(1,g.size.height-20)
            let index=dragging ?? min(2,max(1,Int(((value.startLocation.x-10)/w*3).rounded())));dragging=index
            var next=valid;let y=Double(1-(value.location.y-10)/h);next[index]=max(next[index-1],min(next[index+1],y));onChange(next)
        }.onEnded{_ in dragging=nil})
    }}
}
private struct TiltAngleDiagram:View{
    var modern=ModernStudioAppearance()
    let tilt:Double?
    let range:Double
    var body:some View{Canvas{context,size in
        let start=CGPoint(x:size.width*0.18,y:size.height*0.82),radius=min(size.width,size.height)*0.67
        let angle=CGFloat(1-min(1,max(0,tilt ?? range)))*CGFloat.pi/2
        var axes=Path();axes.move(to:CGPoint(x:start.x,y:start.y-radius));axes.addLine(to:start);axes.addLine(to:CGPoint(x:start.x+radius,y:start.y));context.stroke(axes,with:.color(modern.secondary),lineWidth:0.8)
        let end=CGPoint(x:start.x+cos(angle)*radius,y:start.y-sin(angle)*radius)
        var line=Path();line.move(to:start);line.addLine(to:end);context.stroke(line,with:.color(modern.highlight),lineWidth:2.5)
        context.fill(Path(ellipseIn:CGRect(x:end.x-4,y:end.y-4,width:8,height:8)),with:.color(modern.highlight))
        context.draw(Text(tilt==nil ? "Range preview":String(format:"%.0f°",(tilt ?? 0)*90)).font(.caption2).foregroundColor(modern.secondary),at:CGPoint(x:size.width*0.53,y:size.height*0.16))
    }.accessibilityHidden(true)}
}
private struct StylusSamplePad:UIViewRepresentable{
    let calibrating:Bool
    let settings:AdvancedInputSettings
    var target=CGPoint(x:0.5,y:0.5)
    let onSample:(StylusReceipt)->Void
    var paperDark:Bool?=nil
    func makeUIView(context:Context)->Pad{let view=Pad();view.calibrating=calibrating;view.settings=settings;view.target=target;view.onSample=onSample;view.paperDark=paperDark;return view}
    func updateUIView(_ view:Pad,context:Context){view.calibrating=calibrating;view.settings=settings;view.target=target;view.onSample=onSample;view.paperDark=paperDark;view.setNeedsDisplay()}
    final class Pad:UIView{
        var calibrating=false
        var onSample:((StylusReceipt)->Void)?
        var settings=AdvancedInputSettings()
        var paperDark:Bool?{didSet{
            if let paperDark{backgroundColor=paperDark ? UIColor(red:0.16,green:0.12,blue:0.19,alpha:1):UIColor(red:0.95,green:0.93,blue:0.95,alpha:1)}
            else{backgroundColor=UIColor(red:0.05,green:0.045,blue:0.08,alpha:1)}
        }}
        var target=CGPoint(x:0.5,y:0.5)
        private var trace:[(point:CGPoint,width:CGFloat)]=[]
        override init(frame:CGRect){super.init(frame:frame);isMultipleTouchEnabled=false;backgroundColor=UIColor(red:0.05,green:0.045,blue:0.08,alpha:1);isAccessibilityElement=true;accessibilityLabel="Real stylus touch test pad"}
        required init?(coder:NSCoder){nil}
        override func touchesBegan(_ touches:Set<UITouch>,with event:UIEvent?){trace=[];capture(touches)}
        override func touchesMoved(_ touches:Set<UITouch>,with event:UIEvent?){if !calibrating,let touch=touches.first{captureSamples(event?.coalescedTouches(for:touch) ?? [touch])}}
        override func touchesEnded(_ touches:Set<UITouch>,with event:UIEvent?){if !calibrating,let touch=touches.first{captureSamples(event?.coalescedTouches(for:touch) ?? [touch])}}
        private func capture(_ touches:Set<UITouch>){captureSamples(Array(touches))}
        private func captureSamples(_ samples:[UITouch]){guard bounds.width>0,bounds.height>0 else{return};for (i,touch) in samples.enumerated() {let point=touch.preciseLocation(in:self);let isPencil=touch.type == .pencil
            let pressure:Double?=isPencil && touch.maximumPossibleForce>0 ? Double(touch.force/touch.maximumPossibleForce):nil
            let tilt:Double?=isPencil ? min(1,max(0,1-Double(touch.altitudeAngle/(.pi/2)))):nil
            let raw=DrawingPoint(x:0.5,y:0.5,pressure:pressure ?? 1,tilt:tilt ?? 0)
            let mapped=settings.calibrated(raw,width:1,height:1,stylus:isPencil)
            let weight=CGFloat(isPencil ? 0.75+7*mapped.pressure+mapped.tilt*2:3)
            trace.append((point,weight));if trace.count>384{trace.removeFirst(trace.count-384)}
            if i==samples.count-1 {onSample?(StylusReceipt(pencil:isPencil,pressure:pressure,tilt:tilt,x:Double(min(1,max(0,point.x/bounds.width))),y:Double(min(1,max(0,point.y/bounds.height)))))}};setNeedsDisplay()
        }
        override func draw(_ rect:CGRect){guard let c=UIGraphicsGetCurrentContext()else{return};let color=paperDark==false ? UIColor(red:0.42,green:0.14,blue:0.85,alpha:1):UIColor(red:0.77,green:0.48,blue:1,alpha:1);c.setStrokeColor(color.cgColor);c.setLineWidth(1)
            if calibrating{let center=CGPoint(x:bounds.width*target.x,y:bounds.height*target.y);for radius:CGFloat in [5,14,27,39]{c.strokeEllipse(in:CGRect(x:center.x-radius,y:center.y-radius,width:radius*2,height:radius*2))};c.move(to:CGPoint(x:center.x-46,y:center.y));c.addLine(to:CGPoint(x:center.x+46,y:center.y));c.move(to:CGPoint(x:center.x,y:center.y-46));c.addLine(to:CGPoint(x:center.x,y:center.y+46));c.strokePath()}
            if let first=trace.first {
                c.setLineCap(.round);c.setFillColor(color.cgColor)
                for (a,b) in zip(trace,trace.dropFirst()) {c.setLineWidth((a.width+b.width)/2);c.move(to:a.point);c.addLine(to:b.point);c.strokePath()}
                if trace.count==1{let r=first.width/2;c.fillEllipse(in:CGRect(x:first.point.x-r,y:first.point.y-r,width:2*r,height:2*r))}
            }
        }
    }
}

import Foundation
import SwiftUI
import UIKit
import ImageIO

private enum AnimationInspectorTab:String,CaseIterable,Identifiable{
    case animation,properties,effects
    var id:String{rawValue}
    var title:String{rawValue.capitalized}
}
private struct AnimationTarget:Identifiable,Hashable{
    let id:String,kind:String,name:String,icon:String
}
private struct AnimationPreviewRequest:Equatable{
    let document:DrawingDocument,animation:AdvancedAnimationState,sceneId:String,timeMs:Int,onion:Bool,paper:Bool
    var frameName:String?{
        guard let scene=animation.scenes.first(where:{$0.id==sceneId})else{return nil}
        let id=scene.frameAt(timeMs)
        return document.frames.first(where:{$0.id==id})?.name
    }
}

/// Only actual bounded native PNG output may advertise a rendered preview.
/// Eagerly decode the original renderer bytes, without changing dimensions,
/// orientation or pixels. Called off-main; the resulting CGImage is immutable.
enum PaperNativePreviewPixels{
    static func decode(_ bytes:Data,maximumSide:Int)->CGImage?{
        guard (1...768).contains(maximumSide),!bytes.isEmpty,bytes.count<=4*1024*1024,
              bytes.starts(with:[137,80,78,71,13,10,26,10]),
              let source=CGImageSourceCreateWithData(bytes as CFData,[kCGImageSourceShouldCache:false] as CFDictionary),
              CGImageSourceGetCount(source)==1,
              let props=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
              let w=props[kCGImagePropertyPixelWidth] as? NSNumber,let h=props[kCGImagePropertyPixelHeight] as? NSNumber,
              (1...(maximumSide+1)).contains(w.intValue),(1...(maximumSide+1)).contains(h.intValue),
              let image=CGImageSourceCreateImageAtIndex(source,0,[kCGImageSourceShouldCache:true,kCGImageSourceShouldCacheImmediately:true] as CFDictionary),
              image.width==w.intValue,image.height==h.intValue else{return nil}
        return image
    }
}

private struct TimingEditContext{
    enum Destination{case keyDraft,selectedKeys,motionDraft}
    let destination:Destination
    let sceneId:String
    let original:AdvancedAnimationState
    let selection:Set<AdvancedTimelineKeyRef>
}
private struct TimelineDragSession{
    let sceneId:String,state:AdvancedAnimationState,trackId:String,start:Int,key:AdvancedTimelineKeyRef?,originalSelection:Set<AdvancedTimelineKeyRef>
}
private struct PhysicsBakeRequest:Equatable,Sendable{
    let state:AdvancedAnimationState,sceneId:String,targetId:String,targetKind:String,channel:String
    let startMs,endMs:Int,settings:AdvancedPhysicsMotionSettings,replaceExisting:Bool
}
private struct PhysicsBakePreview:Sendable{
    let request:PhysicsBakeRequest,state:AdvancedAnimationState,keys:[AdvancedAnimationKeyframe]
}

/// Reference 16: real document frames, editable scene/track/keyframe state,
/// explicit playback and native rendered previews. No fictitious scene artwork.
@MainActor
struct AdvancedAnimationWorkspace:View{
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
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    @State private var tab:AnimationInspectorTab = .animation
    @State private var timeMs=0
    @State private var playing=false
    @State private var showOnion=true
    @State private var target:AnimationTarget?
    @State private var channel=AdvancedAnimationChannel.translationX
    @State private var keyValue=0.0
    @State private var easing="ease-in-out"
    @State private var keyCurve=AdvancedTimingCurve.easeInOut
    @State private var motionEasing="linear"
    @State private var motionCurve=AdvancedTimingCurve.easeInOut
    @State private var timingEditor:TimingEditContext?
    @State private var timingDraft=AdvancedTimingCurve.easeInOut
    @State private var timingError=""
    @State private var sceneName=""
    @State private var sceneDuration=5000
    @State private var addingScene=false
    @State private var editingScene=false
    @State private var motionEditor=false
    @State private var physicsEditor=false
    @State private var physicsSettings=AdvancedPhysicsMotionSettings()
    @State private var physicsChannel="translation-y"
    @State private var physicsStart=0
    @State private var physicsEnd=5000
    @State private var physicsReplace=false
    @State private var physicsWorking=false
    @State private var physicsPreview:PhysicsBakePreview?
    @State private var physicsError=""
    @State private var motionSegments:[AdvancedMotionSegment]=[]
    @State private var motionSegmentIndex=0
    @State private var editingMotionId:String?
    @FocusState private var sceneNameFocused:Bool
    // Timeline selection/clipboard live in this workstation, never in the artwork or OS pasteboard.
    @State private var pickedKeys=Set<AdvancedTimelineKeyRef>()
    @State private var keyClipboard:AdvancedTimelineClipboard?
    @State private var multiKeyMode=false
    @State private var keyEditor=false
    @State private var rangeStart=0
    @State private var rangeEnd=0
    @State private var moveMs=0
    @State private var retimeAnchor=0
    @State private var retimeFactor=1.0
    @State private var rangeAllTracks=false
    @State private var chosenRangeTracks=Set<String>()
    @State private var dragSession:TimelineDragSession?
    @State private var dragCandidate:AdvancedTimelineEdit?
    @State private var dragError:String?
    @State private var dragDelta=0
    @State private var lastDragPreviewTime:TimeInterval = 0
    @State private var clipEditor=false
    @State private var clipFrameId=""
    @State private var clipStart=0
    @State private var clipDuration=1000
    @State private var motionStartX=0.0
    @State private var motionStartY=0.0
    @State private var motionEndX=0.3
    @State private var motionEndY=0.0
    @State private var motionC1X=0.1
    @State private var motionC1Y = -0.15
    @State private var motionC2X=0.2
    @State private var motionC2Y = -0.15
    @State private var motionStart=0
    @State private var motionEnd=1000
    @State private var message=""
    @State private var preview:UIImage?
    @State private var previewFailed=false
    @State private var previewRequestToken=0
    @State private var pendingPreview:AnimationPreviewRequest?
    @State private var previewWorker:Task<Void,Never>?
    @State private var renderedFrameMs:Int?
    @State private var paperRenderedRequest:AnimationPreviewRequest?
    @State private var paperFailedRequest:AnimationPreviewRequest?
    private struct PaperOnionDrag{
        let document:DrawingDocument
        let original:AdvancedAnimationState
        let previous:Bool
        var value:Double
    }
    @State private var paperOnionDrag:PaperOnionDrag?
    private var animation:AdvancedAnimationState?{engine.document.advancedAnimationState}
    private var scene:AdvancedAnimationScene?{animation?.activeScene}
    private var duration:Int{scene?.durationMs ?? 1000}
    private var fps:Int{animation?.fps ?? 24}
    private var displayedFrame:DrawingFrame{let id=scene?.frameAt(timeMs) ?? engine.document.activeFrameId;return engine.document.frames.first{$0.id==id} ?? engine.document.activeFrame}
    private var targets:[AnimationTarget]{displayedFrame.layers.flatMap{layer in [AnimationTarget(id:layer.id,kind:"layer",name:layer.name,icon:"square.3.layers.3d")]+layer.objects.filter{$0.kind != "erase" && $0.shape != "region-cut"}.map{item in AnimationTarget(id:item.id,kind:"object",name:objectName(item),icon:objectIcon(item))}}}
    private var selectedTrack:AdvancedAnimationTrack?{scene?.tracks.first{$0.targetId==target?.id && $0.targetKind==target?.kind && $0.channel==channel.rawValue}}
    private var request:AnimationPreviewRequest?{
        guard let animation=dragCandidate?.state ?? paperOnionPreviewState ?? self.animation,let scene else{return nil}
        // Bounded playback preview requests are intentionally coarser than
        // the export sample plan. Final export retains exact scene timing.
        let t=playing ? min(scene.durationMs,Int((Double(timeMs)/1000*Double(min(12,fps))).rounded(.down)*1000/Double(min(12,fps)))):timeMs
        return .init(document:engine.document,animation:animation,sceneId:scene.id,timeMs:t,onion:showOnion && !playing,paper:paper)
    }
    var body:some View{
        ZStack{
            if paper && !paperFullTools{paperAnimationPage}else{
            HStack(spacing:metrics.gap){
                if layout.left{sceneAndLayers.frame(width:metrics.x(313))}
                VStack(spacing:metrics.gap){viewport.frame(maxHeight:.infinity);if layout.bottom{timeline.frame(height:max(135,metrics.height*0.41))}}.frame(maxWidth:.infinity,maxHeight:.infinity)
                if layout.right{inspector.frame(width:metrics.x(383))}
            }.background(modern.background).foregroundStyle(modern.ink)
            }
            if addingScene || editingScene{sceneOverlay}
            if motionEditor{motionOverlay}
            if physicsEditor{physicsOverlay}
            if clipEditor{clipOverlay}
            if keyEditor{keyEditOverlay}
            if let context=timingEditor{timingOverlay(context)}
            if !message.isEmpty{VStack{Spacer();Text(message).font(.caption).padding(10).modifier(ModernStudioPlate(radius:10)).padding(8).accessibilityIdentifier("advanced-animation-feedback")}.allowsHitTesting(false)}
        }
        .onAppear{timeMs=animation?.playheadMs ?? 0;syncTarget()}
        .onChange(of:scene?.id){_ in playing=false;timeMs=0;clearDrag();pickedKeys=[];keyEditor=false;timingEditor=nil;syncTarget()}
        .onChange(of:animation){newValue in
            // Undo, scene switches or deletion must not leave stale transferable references.
            if let session=dragSession,session.state != newValue{clearDrag()}
            let valid=newValue?.activeScene?.tracks.flatMap{t in t.keyframes.map{AdvancedTimelineKeyRef(trackId:t.id,timeMs:$0.timeMs)}} ?? []
            pickedKeys.formIntersection(Set(valid))
        }
        .onChange(of:channel){_ in syncKeyValue()}
        .onChange(of:target){_ in syncKeyValue()}
        .onChange(of:displayedFrame.id){_ in if !playing{syncTarget()}}
        .task(id:playing){await playbackLoop()}
        .onChange(of:request){value in enqueuePreview(value)}
        .onAppear{enqueuePreview(request)}
        .onChange(of:paperFullTools){_ in paperOnionDrag=nil}
        .onDisappear{
            previewRequestToken &+= 1;previewWorker?.cancel();previewWorker=nil;pendingPreview=nil
            if paper{preview=nil;paperRenderedRequest=nil;paperFailedRequest=nil;previewFailed=false}
            playing=false;clearDrag();paperOnionDrag=nil
        }
    }
    private var paperFrameSlots:[(frameId:String,start:Int)]{
        if let scene{return scene.clips.map{(frameId:$0.frameId,start:$0.startMs)}}
        var t=0;return engine.document.frames.map{frame in defer{t+=frame.durationMs};return (frame.id,t)}
    }
    private var paperCurrentFrame:Int{
        if scene != nil{return max(0,paperFrameSlots.lastIndex(where:{$0.start<=timeMs}) ?? 0)}
        return paperFrameSlots.firstIndex(where:{$0.frameId==engine.document.activeFrameId}) ?? 0
    }
    private var paperAnimationPage:some View{
        PaperAdvancedColumns(engine:$engine,page:.animation,onPage:onPageChange,onClose:onClose,onMore:onPaperMore,showLeft:layout.left,showRight:layout.right,center:{
            VStack(spacing:0){
                PaperModernZoom(value:paperZoom){paperAnimationPreview}
                    .frame(maxHeight:.infinity)
                if layout.bottom{paperPlayback;paperFrameStrip}
            }.padding(.horizontal,10).padding(.vertical,4)
        },inspector:{
            ScrollView(.vertical,showsIndicators:false){
                VStack(alignment:.leading,spacing:0){
                    HStack{
                        PaperCopy(value:"Playback",size:16.5,bold:true,color:p.text)
                        Spacer()
                        paperAnimationButton("Repeat","Toggle repeat playback","paper-animation-loop",selected:animation?.loopPlayback==true,disabled:animation==nil){
                            if var next=animation{next.loopPlayback=next.loopPlayback != true;commit(next)}
                        }
                    }
                    if animation != nil{
                        PaperAdvancedMenu(title:"Frame rate",items:AdvancedAnimationState.allowedFps,selection:fps,label:{"\($0) fps"},id:"advanced-animation-fps",choose:{value in if let next=animation?.settingFps(value){commit(next)}})
                        PaperAdvancedMenu(title:"Loop",items:[false,true],selection:animation?.loopPlayback==true,label:{$0 ? "Forever":"Once"},id:"paper-animation-loop-menu",choose:{value in
                            if var next=animation{next.loopPlayback=value;commit(next)}
                        })
                        PaperAdvancedToggle(title:"Onion skin",value:$showOnion,id:"advanced-animation-onion-enabled")
                        if (animation?.onionPrevious ?? 0)>0{
                            paperOnionSlider(title:"Previous frame",previous:true,id:"advanced-animation-onion-opacity")
                        }
                        if (animation?.onionNext ?? 0)>0{
                            paperOnionSlider(title:"Next frame",previous:false,id:"paper-animation-next-onion-opacity")
                        }
                        PaperAdvancedPrimary(title:"Export animation",id:"advanced-animation-export"){playing=false;onPageChange(.importExport)}
                    }else{
                        PaperCopy(value:"Create a real timeline from your artwork.",size:13,color:p.secondary)
                        PaperAdvancedPrimary(title:"Create timeline",id:"advanced-animation-add-scene-bottom"){beginScene()}
                    }
                    DisclosureGroup(isExpanded:$paperMore){
                        sceneAndLayers.frame(minHeight:360)
                        timeline.frame(minHeight:280)
                        inspector.frame(minHeight:280)
                    }label:{PaperCopy(value:"More animation tools",size:13,bold:true,color:p.secondary).frame(minHeight:44)}
                    .accessibilityIdentifier("paper-animation-more")
                }.padding(.horizontal,18).padding(.vertical,15)
            }.accessibilityIdentifier("advanced-animation-inspector")
        })
    }
    private var paperAnimationPreview:some View{
        GeometryReader{geo in
            let aspect=CGFloat(engine.document.width)/CGFloat(engine.document.height)
            let width=min(geo.size.width*0.86,max(1,geo.size.height-4)*aspect)
            let height=width/max(0.01,aspect)
            ZStack{
                p.surface
                if let preview,let rendered=paperRenderedRequest,let current=request,
                   rendered==current || (playing && samePlaybackSource(rendered,current)){
                    // At rest, an older render may never appear as the newly
                    // selected frame. Active playback may display a coalesced
                    // actual earlier sample, identified by its exact render time.
                    Image(uiImage:preview).resizable().scaledToFit()
                        .accessibilityLabel("Rendered animation frame")
                        .accessibilityValue("\(rendered.timeMs) milliseconds"+(rendered.frameName.map{"; "+$0} ?? ""))
                        .accessibilityIdentifier(rendered==current ? "paper-animation-rendered-frame":"paper-animation-sampled-frame")
                }else if previewFailed && paperFailedRequest==request{
                    PaperCopy(value:"Animation preview exceeds supported render limits.",size:13,color:p.secondary)
                        .accessibilityIdentifier("paper-animation-preview-failure")
                }else if animation==nil{
                    AnimationFrameThumbnail(document:engine.document,id:engine.document.activeFrameId).scaledToFit()
                }else{ProgressView("Rendering actual frame…")}
            }.frame(width:max(1,width),height:max(1,height)).clipShape(RoundedRectangle(cornerRadius:5))
                .frame(maxWidth:.infinity,maxHeight:.infinity)
        }.accessibilityElement(children:.contain)
            .accessibilityIdentifier("advanced-animation-frame-preview")
    }
    private func paperAnimationButton(_ glyph:String,_ title:String,_ id:String,selected:Bool=false,disabled:Bool=false,action:@escaping()->Void)->some View{
        Button(action:action){
            Group{
                if glyph=="Pause"{Image(systemName:"pause.fill").font(.system(size:17)).foregroundStyle(p.action)}
                else{GrapseePaperIcon(name:glyph,size:17,color:selected ? p.action:p.text)}
            }.frame(width:44,height:44).contentShape(Rectangle())
        }.disabled(disabled).opacity(disabled ? 0.45:1).accessibilityLabel(title).accessibilityIdentifier(id).accessibilityAddTraits(selected ? .isSelected:[])
    }
    private var paperPlayback:some View{
        HStack(spacing:0){
            paperAnimationButton("SkipBack","Previous frame","advanced-animation-previous",disabled:paperCurrentFrame<=0){paperSeekFrame(paperCurrentFrame-1)}
            paperAnimationButton(playing ? "Pause":"Play",playing ? "Pause":"Play","advanced-animation-play",selected:true,disabled:animation==nil){if timeMs>=duration{timeMs=0};playing.toggle()}
            paperAnimationButton("SkipForward","Next frame","advanced-animation-next",disabled:paperCurrentFrame+1>=paperFrameSlots.count){paperSeekFrame(paperCurrentFrame+1)}
            Spacer(minLength:1)
            PaperCopy(value:"Frame \(paperCurrentFrame+1) of \(paperFrameSlots.count)",size:12.3,bold:true,color:p.text)
                .lineLimit(1).minimumScaleFactor(0.75).accessibilityIdentifier("paper-animation-frame-counter")
            Spacer(minLength:1)
            paperAnimationButton("CopyPlus","Duplicate current frame","paper-animation-copy-frame"){paperAppendFrame(duplicate:true)}
            paperAnimationButton("Plus","Add frame","paper-animation-add-frame"){paperAppendFrame(duplicate:false)}
        }
    }
    private var paperFrameStrip:some View{
        GeometryReader{geo in
            let count=max(1,min(8,paperFrameSlots.count))
            let spacing:CGFloat=3
            let width=min(65,max(44,(geo.size.width-4-CGFloat(count-1)*spacing)/CGFloat(count)))
            ScrollView(.horizontal,showsIndicators:false){
                LazyHStack(spacing:spacing){
                    ForEach(Array(paperFrameSlots.enumerated()),id:\.offset){item in
                        PaperAnimationFrameTile(document:engine.document,frameID:item.element.frameId,index:item.offset+1,
                            width:width,selected:item.offset==paperCurrentFrame,onChoose:{paperSeekFrame(item.offset)})
                    }
                }.padding(.horizontal,2)
            }.accessibilityIdentifier("paper-animation-frame-strip")
        }.frame(height:65)
    }
    private func paperSeekFrame(_ index:Int){
        guard paperFrameSlots.indices.contains(index)else{return}
        playing=false
        let slot=paperFrameSlots[index]
        if scene != nil{seek(slot.start);_ = engine.seekAdvancedAnimation(slot.start)}else{_ = engine.selectFrame(slot.frameId)}
    }
    private func paperAppendFrame(duplicate:Bool){
        playing=false
        let source=paperFrameSlots.indices.contains(paperCurrentFrame) ? paperFrameSlots[paperCurrentFrame].frameId:engine.document.activeFrameId
        guard engine.appendAdvancedAnimationFrame(duplicate:duplicate,sourceFrameID:source) else{toast(engine.lastError ?? "The frame could not be appended");return}
        if let start=scene?.clips.last?.startMs{seek(start)}
        syncTarget()
    }
    private var sceneAndLayers:some View{
        VStack(spacing:metrics.gap){
            ModernStudioPanel(metrics:metrics,id:"advanced-animation-scenes",padding:10){
                VStack(spacing:6){
                    HStack{Label("Scene Timeline",systemImage:"film").font(.headline);Spacer();ModernStudioIcon(icon:"plus",label:"Add scene",id:"advanced-animation-add-scene",metrics:metrics){beginScene()}}
                    ScrollView(.vertical,showsIndicators:true){VStack(spacing:5){
                        ForEach(animation?.scenes ?? []){item in sceneRow(item)}
                        if animation==nil{Text("Create a scene from your current real drawing frame.").font(.caption).foregroundStyle(modern.secondary)}
                    }}
                    ModernStudioButton(title:animation==nil ? "Create Timeline":"Add Scene",icon:"plus",metrics:metrics,selected:true,id:"advanced-animation-add-scene-bottom"){beginScene()}
                }
            }.frame(maxHeight:metrics.height*0.38)
            ModernStudioPanel(metrics:metrics,id:"advanced-animation-layer-panel",padding:10){
                VStack(spacing:5){
                    HStack{Label("Layers & Objects",systemImage:"square.3.layers.3d").font(.headline);Spacer();Text("\(displayedFrame.layers.count)").font(.caption)}
                    ModernStudioRule()
                    ScrollView(.vertical,showsIndicators:true){VStack(spacing:4){ForEach(targets){item in targetRow(item)}}}
                    ModernStudioButton(title:"Drawing Layers",icon:"square.3.layers.3d",metrics:metrics,id:"advanced-animation-open-layers"){onPageChange(.layers)}
                }
            }
        }
    }
    private func sceneRow(_ item:AdvancedAnimationScene)->some View{
        HStack(spacing:5){
            Button{if let next=animation?.selectingScene(item.id){commit(next);timeMs=0;syncTarget()}}label:{
                HStack(spacing:5){AnimationFrameThumbnail(document:engine.document,id:item.clips.first?.frameId ?? engine.document.activeFrameId).frame(width:max(40,metrics.x(69)),height:max(35,metrics.x(54)));VStack(alignment:.leading,spacing:3){Text(item.name).font(.system(size:metrics.font(17,floor:11),weight:.medium)).lineLimit(1);Text(String(format:"%.2f s",Double(item.durationMs)/1000)).font(.caption2)};Spacer(minLength:1)}.padding(4).contentShape(Rectangle())
            }.accessibilityIdentifier("advanced-animation-scene-"+item.id)
            Menu{
                Button("Rename or set duration"){if let next=animation?.selectingScene(item.id){commit(next)};sceneName=item.name;sceneDuration=item.durationMs;editingScene=true;playing=false}
                Button("Move earlier"){reorderScene(item.id,delta:-1)}
                Button("Move later"){reorderScene(item.id,delta:1)}
                Button("Delete scene",role:.destructive){if let next=animation?.removingScene(item.id){commit(next)}else{toast("Keep at least one scene")}}
            }label:{Image(systemName:"ellipsis").frame(width:28,height:33)}.accessibilityIdentifier("advanced-animation-scene-menu-"+item.id)
        }.padding(3).modifier(ModernStudioPlate(selected:scene?.id==item.id,radius:9))
    }
    private func targetRow(_ item:AnimationTarget)->some View{
        let layer=displayedFrame.layers.first{$0.id==item.id}
        return Button{target=item;syncKeyValue()}label:{HStack(spacing:5){Image(systemName:layer?.visible==false ? "eye.slash":item.icon).foregroundStyle(modern.highlight);Text(item.name).font(.system(size:metrics.font(17,floor:11))).lineLimit(1);Spacer(minLength:1);if layer?.locked==true{Image(systemName:"lock.fill").foregroundStyle(modern.secondary)};if target==item{Image(systemName:"checkmark.circle.fill").foregroundStyle(modern.highlight)}}.padding(6).padding(.leading,item.kind=="object" ? 12:0).frame(minHeight:metrics.hit(42)).modifier(ModernStudioPlate(selected:target==item,radius:7)).contentShape(Rectangle())}.accessibilityIdentifier("advanced-animation-target-"+item.id)
    }
    private var viewport:some View{
        ModernStudioPanel(metrics:metrics,id:"advanced-animation-viewport",padding:5){
            VStack(spacing:4){
                ZStack{
                    modern.background
                    if let preview{Image(uiImage:preview).resizable().scaledToFit().accessibilityLabel("Rendered animation frame at \(renderedFrameMs ?? 0) milliseconds")}
                    else if previewFailed{Text("Animation preview cannot be rendered within supported limits.").font(.caption).foregroundStyle(modern.secondary)}
                    else if animation==nil{AnimationFrameThumbnail(document:engine.document,id:engine.document.activeFrameId).scaledToFit()}
                    else{ProgressView("Rendering actual frame…").font(.caption)}
                }.clipShape(RoundedRectangle(cornerRadius:10)).frame(maxWidth:.infinity,maxHeight:.infinity).accessibilityIdentifier("advanced-animation-frame-preview")
                if playing,let renderedFrameMs{Text("Preview sample "+timecode(renderedFrameMs)+" · full timing retained on export").font(.caption2).foregroundStyle(modern.secondary)}
                playbackBar
            }
        }
    }
    private var playbackBar:some View{
        HStack(spacing:5){
            ModernStudioIcon(icon:"backward.end.fill",label:"First frame",id:"advanced-animation-first",metrics:metrics){playing=false;seek(0)}
            ModernStudioIcon(icon:"backward.frame.fill",label:"Previous frame",id:"advanced-animation-previous",metrics:metrics){playing=false;seek(timeMs-max(1,1000/fps))}
            ModernStudioIcon(icon:playing ? "pause.fill":"play.fill",label:playing ? "Pause":"Play",id:"advanced-animation-play",metrics:metrics,selected:true,disabled:animation==nil){if timeMs>=duration{timeMs=0};playing.toggle()}
            ModernStudioIcon(icon:"forward.frame.fill",label:"Next frame",id:"advanced-animation-next",metrics:metrics){playing=false;seek(timeMs+max(1,1000/fps))}
            ModernStudioIcon(icon:"forward.end.fill",label:"Last frame",id:"advanced-animation-last",metrics:metrics){playing=false;seek(duration)}
            Text(timecode(timeMs)+" / "+timecode(duration)).font(.system(size:metrics.font(16,floor:10),design:.monospaced)).lineLimit(1).minimumScaleFactor(0.62).accessibilityIdentifier("advanced-animation-timecode")
            Spacer(minLength:0)
            ModernStudioMenu(title:"",values:AdvancedAnimationState.allowedFps,selection:fps,label:{"\($0) FPS"},metrics:metrics,id:"advanced-animation-fps"){value in if let next=animation?.settingFps(value){commit(next)}}.frame(width:max(67,metrics.x(103)))
        }
    }
    private var timeline:some View{
        ModernStudioPanel(metrics:metrics,id:"advanced-animation-timeline",padding:7){
            VStack(spacing:5){
                HStack(spacing:5){
                    ScrollView(.horizontal,showsIndicators:false){HStack(spacing:5){
                    ModernStudioIcon(icon:"slider.horizontal.3",label:"Edit selected keys and ranges",id:"advanced-animation-key-editor",metrics:metrics,disabled:animation==nil){openKeyEditor()}
                    ModernStudioIcon(icon:"checkmark.circle",label:"Select multiple keys",id:"advanced-animation-key-multi",metrics:metrics,selected:multiKeyMode,disabled:animation==nil){multiKeyMode.toggle()}
                    ModernStudioIcon(icon:"plus.diamond",label:"Add keyframe",id:"advanced-animation-key-add",metrics:metrics,disabled:target==nil || animation==nil){putKey()}
                    ModernStudioIcon(icon:"doc.on.doc",label:"Sample property at playhead",id:"advanced-animation-key-duplicate",metrics:metrics,disabled:selectedTrack==nil){if let selectedTrack{keyValue=selectedTrack.valueAt(timeMs);putKey()}}
                    ModernStudioIcon(icon:"trash",label:"Delete keyframe",id:"advanced-animation-key-delete",metrics:metrics,disabled:selectedTrack==nil && pickedKeys.isEmpty){if pickedKeys.isEmpty{deleteKey()}else{removePicked(cut:false)}}
                    ModernStudioIcon(icon:"point.topleft.down.curvedto.point.bottomright.up",label:"Motion path",id:"advanced-animation-motion-open",metrics:metrics,disabled:target==nil || animation==nil){beginMotion()}
                    ModernStudioIcon(icon:"waveform.path",label:"Physics motion",id:"advanced-animation-physics-open",metrics:metrics,disabled:target==nil || animation==nil){beginPhysics()}
                    ModernStudioIcon(icon:"film",label:"Frame clips",id:"advanced-animation-clips-open",metrics:metrics,disabled:animation==nil){clipFrameId=engine.document.activeFrameId;clipStart=timeMs;clipDuration=max(40,min(1000,duration-timeMs));clipEditor=true;playing=false}
                    }}
                    Spacer(minLength:0)
                    VStack(alignment:.trailing){Text("\(scene?.tracks.count ?? 0) tracks").font(.caption);if !pickedKeys.isEmpty{Text("\(pickedKeys.count) selected").font(.caption2).foregroundStyle(modern.highlight).accessibilityIdentifier("advanced-animation-selected-count")}}
                }
                if let reason=dragError{Text(reason).font(.caption2).foregroundStyle(modern.highlight).accessibilityIdentifier("advanced-animation-drag-conflict")}
                else if dragCandidate != nil{Text(String(format:"%+d ms · release to move",dragDelta)).font(.caption2.monospacedDigit()).foregroundStyle(modern.highlight).accessibilityIdentifier("advanced-animation-drag-offset")}
                Slider(value:Binding(get:{Double(timeMs)},set:{value in playing=false;seek(Int(value))}),in:0...Double(max(1,duration)),step:1).tint(modern.accent).accessibilityIdentifier("advanced-animation-playhead")
                ScrollView(.vertical,showsIndicators:true){VStack(spacing:4){
                    if let scene{
                        HStack(spacing:5){
                            Color.clear.frame(width:max(76,metrics.x(160)),height:1).accessibilityHidden(true)
                            TimelineScale(duration:scene.durationMs,timeMs:timeMs).frame(maxWidth:.infinity).frame(height:23)
                        }
                        ForEach(scene.tracks){track in
                            HStack(spacing:5){
                                Text(trackName(track)).font(.system(size:metrics.font(15,floor:10))).frame(width:max(76,metrics.x(160)),alignment:.leading).lineLimit(1)
                                TimelineTrackStrip(track:track,previewTrack:dragCandidate?.state.activeScene?.tracks.first{$0.id==track.id},duration:scene.durationMs,timeMs:timeMs,selected:dragCandidate?.selection ?? pickedKeys,onBegin:{at,tolerance in startStrip(track,at:at,tolerance:tolerance)},onMove:{at in moveStrip(at:at)},onFinish:{at,moved in finishStrip(at:at,moved:moved)},onCancel:clearDrag).frame(height:max(35,metrics.x(42))).modifier(ModernStudioPlate(selected:track.id==selectedTrack?.id,radius:5))
                            }.accessibilityIdentifier("advanced-animation-track-"+track.id)
                        }
                        if scene.tracks.isEmpty{Text("Select a layer or object, choose a property, then add real keyframes.").font(.caption).foregroundStyle(modern.secondary)}
                        ForEach(scene.motionPaths){path in Text("Motion path · \(path.segments.count) segments · \(timecode(path.startMs))–\(timecode(path.endMs))").font(.caption).foregroundStyle(modern.highlight).accessibilityIdentifier("advanced-animation-motion-"+path.id)}
                    }
                }}
            }
        }
    }
    private var keyEditOverlay:some View{
        ModernAnimationOverlay(title:"Timeline keys",metrics:metrics,onClose:{keyEditor=false}){
            Text("\(pickedKeys.count) selected · \(keyClipboard?.entries.count ?? 0) copied").font(.caption).accessibilityIdentifier("advanced-animation-clipboard-count")
            Text("Tap a diamond to select. Drag it to move the selection. Empty space scrubs. Edits never overwrite an occupied key.").font(.caption).foregroundStyle(modern.secondary)
            ModernStudioToggle(title:"Add or remove keys from selection",value:$multiKeyMode,id:"advanced-animation-key-multi-toggle")
            HStack{
                ModernStudioButton(title:"Copy",icon:"doc.on.doc",metrics:metrics,id:"advanced-animation-key-copy",disabled:pickedKeys.isEmpty){copyPicked()}
                ModernStudioButton(title:"Cut",icon:"scissors",metrics:metrics,id:"advanced-animation-key-cut",disabled:pickedKeys.isEmpty){removePicked(cut:true)}
                ModernStudioButton(title:"Paste here",icon:"doc.on.clipboard",metrics:metrics,id:"advanced-animation-key-paste",disabled:keyClipboard==nil){pasteKeys()}
            }
            ModernStudioButton(title:"Edit outgoing curve",icon:"waveform.path",metrics:metrics,id:"advanced-animation-key-curve",disabled:pickedKeys.isEmpty){openTiming(.selectedKeys)}
            ModernStudioButton(title:"Delete selected keys",icon:"trash",metrics:metrics,id:"advanced-animation-key-remove-selection",disabled:pickedKeys.isEmpty){removePicked(cut:false)}
            ModernStudioRule();Text("Select an inclusive range").font(.subheadline.bold())
            HStack{integerField("From (ms)",$rangeStart,id:"advanced-animation-range-start");integerField("Through (ms)",$rangeEnd,id:"advanced-animation-range-end")}
            ModernStudioToggle(title:"All tracks in scene",value:$rangeAllTracks,id:"advanced-animation-range-all-tracks")
            if !rangeAllTracks,let scene{
                ForEach(scene.tracks){t in Button{if chosenRangeTracks.contains(t.id){chosenRangeTracks.remove(t.id)}else{chosenRangeTracks.insert(t.id)}}label:{Label(trackName(t),systemImage:chosenRangeTracks.contains(t.id) ? "checkmark.square.fill":"square")}.accessibilityIdentifier("advanced-animation-range-track-"+t.id)}
            }
            HStack{
                ModernStudioButton(title:"Select range",icon:"rectangle.dashed",metrics:metrics,id:"advanced-animation-select-range"){selectRange()}
                ModernStudioButton(title:"Clear selection",metrics:metrics,id:"advanced-animation-clear-keys",disabled:pickedKeys.isEmpty){pickedKeys=[]}
            }
            ModernStudioRule();Text("Move or stretch selection").font(.subheadline.bold())
            integerField("Offset (ms)",$moveMs,id:"advanced-animation-key-offset",signed:true)
            ModernStudioButton(title:"Move selected",icon:"arrow.left.and.right",metrics:metrics,id:"advanced-animation-key-move",disabled:pickedKeys.isEmpty || moveMs==0){editPicked{try AdvancedTimelineEditing.move($0,sceneId:$1,selection:pickedKeys,deltaMs:moveMs)}}
            HStack{integerField("Anchor (ms)",$retimeAnchor,id:"advanced-animation-retime-anchor");numberField("Factor",$retimeFactor,id:"advanced-animation-retime-factor")}
            ModernStudioButton(title:"Apply retime",icon:"arrow.up.left.and.arrow.down.right",metrics:metrics,id:"advanced-animation-key-retime",disabled:pickedKeys.isEmpty || retimeFactor==1){editPicked{try AdvancedTimelineEditing.scale($0,sceneId:$1,selection:pickedKeys,anchorMs:retimeAnchor,factor:retimeFactor)}}
            if let t=selectedTrack{
                ModernStudioRule();Text("Keys on "+trackName(t)).font(.subheadline.bold())
                // Also supports VoiceOver and close/dense marks without requiring a precise drag.
                LazyVStack(alignment:.leading){
                    ForEach(t.keyframes,id:\.timeMs){k in
                        let ref=AdvancedTimelineKeyRef(trackId:t.id,timeMs:k.timeMs)
                        Button{toggleKey(ref,track:t,keepGroup:false)}label:{Label("\(k.timeMs) ms · \(String(format:"%.2f",k.value)) · \(pretty(k.easing))",systemImage:pickedKeys.contains(ref) ? "diamond.fill":"diamond").padding(.vertical,6)}
                        .accessibilityIdentifier("advanced-animation-key-entry-"+t.id+"-"+String(k.timeMs))
                    }
                }
            }
        }
    }
    private func openKeyEditor(){
        playing=false;clearDrag();rangeStart=pickedKeys.map(\.timeMs).min() ?? 0;rangeEnd=pickedKeys.map(\.timeMs).max() ?? duration
        chosenRangeTracks=Set(pickedKeys.map(\.trackId));if chosenRangeTracks.isEmpty,let t=selectedTrack{chosenRangeTracks=[t.id]}
        rangeAllTracks=false;moveMs=0;retimeAnchor=pickedKeys.map(\.timeMs).min() ?? timeMs;retimeFactor=1;keyEditor=true
    }
    private func clearDrag(){dragSession=nil;dragCandidate=nil;dragError=nil;dragDelta=0;lastDragPreviewTime=0}
    private func startStrip(_ t:AdvancedAnimationTrack,at:Int,tolerance:Int){
        guard let state=animation,let scene else{return}
        playing=false;clearDrag()
        let key=AdvancedTimelineEditing.nearest(track:t,timeMs:at,toleranceMs:tolerance)
        dragSession = .init(sceneId:scene.id,state:state,trackId:t.id,start:at,key:key,originalSelection:pickedKeys)
        selectTrack(t);seek(key?.timeMs ?? at)
    }
    private func selectionForDrag(_ session:TimelineDragSession,_ key:AdvancedTimelineKeyRef)->Set<AdvancedTimelineKeyRef>{
        if session.originalSelection.contains(key){return session.originalSelection}
        return multiKeyMode ? session.originalSelection.union([key]):[key]
    }
    private func moveStrip(at:Int,finalSample:Bool=false){
        guard let s=dragSession,s.sceneId==scene?.id,s.state==animation else{clearDrag();return}
        guard let key=s.key else{seek(at);return}
        let delta=at-s.start;guard delta != dragDelta else{return}
        // Avoid validating and re-rendering hundreds of keys for every individual 120 Hz touch.
        // Release always evaluates the exact final position even between preview ticks.
        let now=ProcessInfo.processInfo.systemUptime
        guard finalSample || now-lastDragPreviewTime>=1.0/30.0 else{return}
        lastDragPreviewTime=now;dragDelta=delta
        let selected=selectionForDrag(s,key)
        do{
            dragCandidate=try AdvancedTimelineEditing.move(s.state,sceneId:s.sceneId,selection:selected,deltaMs:delta)
            dragError=nil;seek(key.timeMs+delta)
        }catch{dragCandidate=nil;dragError=error.localizedDescription}
    }
    private func finishStrip(at:Int,moved:Bool){
        guard let s=dragSession,s.sceneId==scene?.id,s.state==animation,let t=scene?.tracks.first(where:{$0.id==s.trackId})else{clearDrag();return}
        guard let key=s.key else{seek(at);clearDrag();return}
        if !moved{clearDrag();toggleKey(key,track:t,keepGroup:false);return}
        moveStrip(at:at,finalSample:true)
        let result=dragCandidate,problem=dragError;clearDrag()
        if let problem{seek(key.timeMs);toast(problem);return}
        if let result,applyEdit(result){seek(key.timeMs+(at-s.start))}
    }
    private func toggleKey(_ k:AdvancedTimelineKeyRef,track:AdvancedAnimationTrack,keepGroup:Bool){
        if multiKeyMode{if pickedKeys.contains(k){pickedKeys.remove(k)}else if pickedKeys.count<AdvancedTimelineEditing.maximumSelection{pickedKeys.insert(k)}else{toast("Select at most \(AdvancedTimelineEditing.maximumSelection) keys at once.")}}
        else if !keepGroup || !pickedKeys.contains(k){pickedKeys=[k]}
        selectTrack(track);seek(k.timeMs);readTiming(track.keyframes.first{$0.timeMs==k.timeMs})
    }
    private func selectRange(){guard let state=animation,let scene else{return};do{
        let ids=rangeAllTracks ? Set(scene.tracks.map(\.id)):chosenRangeTracks
        pickedKeys=try AdvancedTimelineEditing.range(state,sceneId:scene.id,trackIds:ids,startMs:rangeStart,endMs:rangeEnd)
        if pickedKeys.isEmpty{toast("No keyframes in that range.")}
    }catch{toast(error.localizedDescription)}}
    private func copyPicked(){guard let state=animation,let scene else{return};do{keyClipboard=try AdvancedTimelineEditing.copy(state,sceneId:scene.id,selection:pickedKeys)}catch{toast(error.localizedDescription)}}
    private func removePicked(cut:Bool){guard let state=animation,let scene else{return};do{
        let copy=cut ? try AdvancedTimelineEditing.copy(state,sceneId:scene.id,selection:pickedKeys):nil
        let edit=try AdvancedTimelineEditing.remove(state,sceneId:scene.id,selection:pickedKeys)
        if applyEdit(edit),let copy{keyClipboard=copy}
    }catch{toast(error.localizedDescription)}}
    private func pasteKeys(){guard let clip=keyClipboard else{return};editPicked{state,sceneId in try AdvancedTimelineEditing.paste(state,sceneId:sceneId,clipboard:clip,atMs:timeMs)}}
    private func editPicked(_ transform:(AdvancedAnimationState,String)throws->AdvancedTimelineEdit){guard let state=animation,let scene else{return};do{_ = applyEdit(try transform(state,scene.id))}catch{toast(error.localizedDescription)}}
    @discardableResult private func applyEdit(_ edit:AdvancedTimelineEdit)->Bool{
        playing=false
        // Selection is ephemeral. Only one validated engine transaction reaches Undo.
        if edit.state != animation{
            let next=edit.state.seeking(min(timeMs,edit.state.activeScene?.durationMs ?? 0)) ?? edit.state
            guard engine.setAdvancedAnimationState(next)else{toast(engine.lastError ?? "No timeline change");return false}
        }
        pickedKeys=edit.selection;syncKeyValue();return true
    }
    private var inspector:some View{
        ModernStudioPanel(metrics:metrics,id:"advanced-animation-inspector",padding:9){
            VStack(spacing:5){
                HStack(spacing:3){ForEach(AnimationInspectorTab.allCases){item in ModernStudioButton(title:item.title,metrics:metrics,selected:tab==item,id:"advanced-animation-tab-"+item.rawValue){tab=item}}}
                ModernStudioRule()
                ScrollView(.vertical,showsIndicators:true){VStack(spacing:7){
                    switch tab{case .animation:onionPanel;keyPanel;easingPanel;propertyPanel;case .properties:propertyPanel;keyPanel;case .effects:easingPanel;ModernStudioButton(title:"Image effects",icon:"sparkles",metrics:metrics,id:"advanced-animation-effects"){onPageChange(.effects)}}
                    ModernStudioButton(title:"Physics Motion",icon:"waveform.path",metrics:metrics,id:"advanced-animation-physics-inspector",disabled:target==nil || animation==nil){beginPhysics()}
                    ModernStudioButton(title:"Export Animation",icon:"square.and.arrow.up",metrics:metrics,selected:true,id:"advanced-animation-export",disabled:animation==nil){playing=false;onPageChange(.importExport)}
                }}
            }
        }
    }
    private var onionPanel:some View{
        ModernStudioSection(title:"Onion Skin",icon:"circle.lefthalf.filled",metrics:metrics){
            ModernStudioToggle(title:"Show previous/next frames",value:$showOnion,id:"advanced-animation-onion-enabled")
            ModernStudioValue(title:"Previous Frames",value:Binding(get:{Double(animation?.onionPrevious ?? 1)},set:{value in setOnion(previous:Int(value))}),range:0...8,step:1,metrics:metrics,id:"advanced-animation-onion-previous",suffix:"")
            ModernStudioValue(title:"Next Frames",value:Binding(get:{Double(animation?.onionNext ?? 1)},set:{value in setOnion(next:Int(value))}),range:0...8,step:1,metrics:metrics,id:"advanced-animation-onion-next",suffix:"")
            if paper{
                paperOnionSlider(title:"Previous opacity",previous:true,id:"paper-animation-onion-previous-detail")
                paperOnionSlider(title:"Next opacity",previous:false,id:"paper-animation-onion-next-detail")
            }else{
                ModernStudioValue(title:"Opacity",value:Binding(get:{animation?.onionOpacity ?? 0.4},set:{value in setOnion(opacity:value)}),range:0...1,step:0.01,metrics:metrics,id:"advanced-animation-onion-opacity",scale:100)
            }
        }
    }
    private var keyPanel:some View{
        ModernStudioSection(title:"Keyframe",icon:"diamond",metrics:metrics){
            HStack(spacing:3){
                ModernStudioIcon(icon:"diamond",label:"Set keyframe",id:"advanced-animation-key-set",metrics:metrics,disabled:target==nil){putKey()}
                ModernStudioIcon(icon:"plus.diamond",label:"Add keyframe",id:"advanced-animation-key-add-inspector",metrics:metrics,disabled:target==nil){putKey()}
                ModernStudioIcon(icon:"backward.end",label:"Previous keyframe",id:"advanced-animation-key-prev",metrics:metrics){if let t=selectedTrack?.keyframes.last(where:{$0.timeMs<timeMs})?.timeMs{seek(t)}}
                ModernStudioIcon(icon:"forward.end",label:"Next keyframe",id:"advanced-animation-key-next",metrics:metrics){if let t=selectedTrack?.keyframes.first(where:{$0.timeMs>timeMs})?.timeMs{seek(t)}}
                ModernStudioIcon(icon:"trash",label:"Delete keyframe",id:"advanced-animation-key-delete-inspector",metrics:metrics){deleteKey()}
            }
        }
    }
    private var easingPanel:some View{
        ModernStudioSection(title:"Easing / Interpolation",icon:"waveform.path",metrics:metrics){
            ModernStudioMenu(title:"",values:AdvancedAnimationEasing.editableIds,selection:easing,label:pretty,metrics:metrics,id:"advanced-animation-easing"){ mode in
                if mode=="custom"{openTiming(.keyDraft)}else{easing=mode}
            }
            ModernStudioButton(title:pickedKeys.isEmpty ? "Edit custom timing" : "Edit selected key timing",icon:"waveform.path",metrics:metrics,id:"advanced-animation-edit-curve",disabled:scene==nil){openTiming(pickedKeys.isEmpty ? .keyDraft:.selectedKeys)}
            EasingCurvePreview(easing:easing,curve:easing=="custom" ? keyCurve:nil).frame(height:max(45,metrics.x(75))).modifier(ModernStudioPlate(radius:8))
        }
    }
    private var propertyPanel:some View{
        ModernStudioSection(title:"Transform (Selected)",icon:"scope",metrics:metrics){
            Text(target?.name ?? "Select an actual layer or object").font(.caption).foregroundStyle(modern.secondary)
            ModernStudioMenu(title:"Property",values:AdvancedAnimationChannel.allCases,selection:channel,label:{pretty($0.rawValue)},metrics:metrics,id:"advanced-animation-channel"){channel=$0;syncKeyValue()}
            let scale=channel == .translationX ? Double(engine.document.width):channel == .translationY ? Double(engine.document.height):channel == .scaleX || channel == .scaleY || channel == .opacity ? 100:1
            let suffix=channel == .translationX || channel == .translationY ? "px":channel == .rotation ? "°":"%"
            HStack{Text("Value").font(.caption);TextField("Value",value:Binding(get:{keyValue*scale},set:{value in if value.isFinite{keyValue=value/scale}}),format:.number.precision(.fractionLength(0...3)).grouping(.never)).keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing).accessibilityIdentifier("advanced-animation-key-value");Text(suffix)}.padding(6).modifier(ModernStudioPlate(radius:8))
            Text("At \(timecode(timeMs)) · normalized motion on this drawing").font(.caption2).foregroundStyle(modern.secondary)
            ModernStudioButton(title:"Add / Update Keyframe",icon:"plus.diamond",metrics:metrics,selected:true,id:"advanced-animation-key-apply",disabled:target==nil || animation==nil){putKey()}
        }
    }
    private var sceneOverlay:some View{
        ModernAnimationOverlay(title:editingScene ? "Edit Scene":"Add Scene",metrics:metrics,onClose:{addingScene=false;editingScene=false}){
            TextField("Scene name",text:$sceneName).textFieldStyle(.roundedBorder).focused($sceneNameFocused).submitLabel(.done).onSubmit{sceneNameFocused=false}.accessibilityIdentifier("advanced-animation-scene-name")
            integerField("Duration (ms)",$sceneDuration,id:"advanced-animation-scene-duration")
            Text("The scene contains the actual active drawing frame. Additional frame clips can be added in the timeline.").font(.caption).foregroundStyle(modern.secondary)
            ModernStudioButton(title:editingScene ? "Apply Scene":"Create Scene",icon:"checkmark",metrics:metrics,selected:true,id:"advanced-animation-scene-confirm"){saveScene()}
        }
    }
    private var physicsRequest:PhysicsBakeRequest?{
        guard let animation,let scene,let target else{return nil}
        return PhysicsBakeRequest(state:animation,sceneId:scene.id,targetId:target.id,targetKind:target.kind,channel:physicsChannel,startMs:physicsStart,endMs:physicsEnd,settings:physicsSettings,replaceExisting:physicsReplace)
    }
    private var physicsCurrentPreview:PhysicsBakePreview?{
        guard let preview=physicsPreview,preview.request==physicsRequest else{return nil}
        return preview
    }
    private var physicsOverlay:some View{
        ModernAnimationOverlay(title:"Physics Motion",metrics:metrics,onClose:closePhysics){
            Text("Bake exact gravity/bounce or damped-spring movement into editable X/Y translation keys. Nothing changes until Apply.").font(.caption)
            Text(target?.name ?? "No selected target").font(.headline)
            ModernStudioMenu(title:"Motion",values:["gravity-bounce","damped-spring"],selection:physicsSettings.kind,label:{$0=="gravity-bounce" ? "Gravity & bounce":"Damped spring"},metrics:metrics,id:"advanced-animation-physics-kind"){physicsSettings.kind=$0}
            ModernStudioMenu(title:"Axis",values:["translation-x","translation-y"],selection:physicsChannel,label:{$0=="translation-x" ? "X · canvas width":"Y · canvas height"},metrics:metrics,id:"advanced-animation-physics-axis"){physicsChannel=$0}
            Text("Positions are relative to the selected canvas dimension (−3…3). Velocity uses dimensions/sec (−6…6).").font(.caption2).foregroundStyle(modern.secondary)
            HStack{integerField("From ms",$physicsStart,id:"advanced-animation-physics-start-time");integerField("To ms",$physicsEnd,id:"advanced-animation-physics-end-time")}
            HStack{numberField("Start",$physicsSettings.startValue,id:"advanced-animation-physics-start");numberField(physicsSettings.kind=="gravity-bounce" ? "Floor":"Equilibrium",$physicsSettings.destination,id:"advanced-animation-physics-destination")}
            numberField("Initial velocity",$physicsSettings.initialVelocity,id:"advanced-animation-physics-velocity")
            if physicsSettings.kind=="gravity-bounce"{
                Text("Gravity along the positive axis, 0.01–20 dimensions/s². Bounce restitution 0–0.95.").font(.caption2).foregroundStyle(modern.secondary)
                HStack{numberField("Gravity",$physicsSettings.gravity,id:"advanced-animation-physics-gravity");numberField("Restitution",$physicsSettings.restitution,id:"advanced-animation-physics-restitution")}
            }else{
                Text("Spring frequency 0.1–6 Hz; damping ratio 0–3.").font(.caption2).foregroundStyle(modern.secondary)
                HStack{numberField("Frequency Hz",$physicsSettings.frequencyHz,id:"advanced-animation-physics-frequency");numberField("Damping ratio",$physicsSettings.dampingRatio,id:"advanced-animation-physics-damping")}
            }
            ModernStudioMenu(title:"Initial sample rate",values:AdvancedAnimationState.allowedFps,selection:physicsSettings.sampleHz,label:{"\($0) Hz"},metrics:metrics,id:"advanced-animation-physics-rate"){physicsSettings.sampleHz=$0}
            ModernStudioToggle(title:"Replace existing translation keys only in this interval",value:$physicsReplace,id:"advanced-animation-physics-replace")
            if physicsReplace{Text("Explicit replacement is enabled for the selected axis and time interval. Other keys and tracks stay intact.").font(.caption2).foregroundStyle(modern.highlight)}
            if let preview=physicsCurrentPreview{
                PhysicsTrackPlot(keys:preview.keys).frame(height:max(64,metrics.x(100))).modifier(ModernStudioPlate(radius:9))
                Text("\(preview.keys.count) editable keys").font(.caption.weight(.semibold)).accessibilityIdentifier("advanced-animation-physics-key-count")
                if let first=preview.keys.first,let last=preview.keys.last{Text(String(format:"%.3f → %.3f · %d–%d ms",first.value,last.value,first.timeMs,last.timeMs)).font(.caption2).foregroundStyle(modern.secondary)}
            }
            if !physicsError.isEmpty{Text(physicsError).font(.caption2).foregroundStyle(modern.highlight).accessibilityIdentifier("advanced-animation-physics-error")}
            HStack(spacing:6){
                ModernStudioButton(title:physicsWorking ? "Calculating…":"Preview",icon:"waveform.path",metrics:metrics,id:"advanced-animation-physics-preview",disabled:physicsWorking){previewPhysics()}
                ModernStudioButton(title:"Apply",icon:"checkmark",metrics:metrics,selected:true,id:"advanced-animation-physics-apply",disabled:physicsWorking || physicsCurrentPreview==nil){applyPhysics()}
            }
        }.onChange(of:physicsRequest){_ in physicsPreview=nil;physicsError=""}
    }
    private func beginPhysics(){
        guard scene != nil,target != nil else{return}
        playing=false;physicsStart=0;physicsEnd=min(duration,8000);physicsChannel="translation-y";physicsSettings=AdvancedPhysicsMotionSettings();physicsReplace=false;physicsError="";physicsPreview=nil;physicsEditor=true
    }
    private func closePhysics(){physicsEditor=false;physicsPreview=nil;physicsError=""}
    private func previewPhysics(){
        guard let request=physicsRequest,!physicsWorking else{return}
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),to:nil,from:nil,for:nil)
        physicsWorking=true;physicsError="";physicsPreview=nil
        Task{@MainActor in
            defer{physicsWorking=false}
            do{
                let result=try await Task.detached(priority:.userInitiated){()throws->PhysicsBakePreview in
                    let state=try AdvancedPhysicsMotion.bake(state:request.state,sceneId:request.sceneId,targetId:request.targetId,targetKind:request.targetKind,channel:request.channel,startMs:request.startMs,endMs:request.endMs,settings:request.settings,replaceExisting:request.replaceExisting)
                    let keys=try AdvancedPhysicsMotion.keyframes(startMs:request.startMs,endMs:request.endMs,settings:request.settings)
                    return PhysicsBakePreview(request:request,state:state,keys:keys)
                }.value
                guard physicsEditor,request==physicsRequest else{return}
                physicsPreview=result
            }catch{if physicsEditor,request==physicsRequest{physicsError=(error as? LocalizedError)?.errorDescription ?? "Physics motion could not be baked"}}
        }
    }
    private func applyPhysics(){
        guard let preview=physicsCurrentPreview else{return}
        let next=preview.state.seeking(min(timeMs,duration)) ?? preview.state
        // Exactly one actual document mutation; preview never writes history.
        guard engine.setAdvancedAnimationState(next)else{physicsError=engine.lastError ?? "Physics motion could not be applied";return}
        channel=AdvancedAnimationChannel(rawValue:preview.request.channel) ?? .translationY
        syncKeyValue();closePhysics();toast("Applied \(preview.keys.count) editable physics keys")
    }
    private var motionOverlay:some View{
        ModernAnimationOverlay(title:"Motion Path",metrics:metrics,onClose:{motionEditor=false}){
            Text("Edit connected cubic segments in normalized document units. 1.0 is one canvas width or height. Each segment is evaluated by the actual arc-length solver.").font(.caption)
            MotionPathPlot(segments:displayMotionSegments,index:motionSegmentIndex).frame(height:max(54,metrics.x(100))).modifier(ModernStudioPlate(radius:8))
            HStack(spacing:5){
                ModernStudioIcon(icon:"chevron.left",label:"Previous segment",id:"advanced-animation-motion-prev-segment",metrics:metrics,disabled:motionSegmentIndex<=0){selectMotionSegment(motionSegmentIndex-1)}
                Text("Segment \(motionSegmentIndex+1) of \(max(1,motionSegments.count))").font(.caption).lineLimit(1)
                ModernStudioIcon(icon:"chevron.right",label:"Next segment",id:"advanced-animation-motion-next-segment",metrics:metrics,disabled:motionSegmentIndex+1>=motionSegments.count){selectMotionSegment(motionSegmentIndex+1)}
                ModernStudioIcon(icon:"plus",label:"Add connected segment",id:"advanced-animation-motion-add-segment",metrics:metrics,disabled:motionSegments.count>=32){addMotionSegment()}
                ModernStudioIcon(icon:"trash",label:"Remove segment",id:"advanced-animation-motion-delete-segment",metrics:metrics,disabled:motionSegments.count<=1){deleteMotionSegment()}
            }
            HStack{numberField("Start X",$motionStartX,id:"advanced-animation-motion-start-x");numberField("Start Y",$motionStartY,id:"advanced-animation-motion-start-y")}
            HStack{numberField("Control 1 X",$motionC1X,id:"advanced-animation-motion-c1-x");numberField("Y",$motionC1Y,id:"advanced-animation-motion-c1-y")}
            HStack{numberField("Control 2 X",$motionC2X,id:"advanced-animation-motion-c2-x");numberField("Y",$motionC2Y,id:"advanced-animation-motion-c2-y")}
            HStack{numberField("End X",$motionEndX,id:"advanced-animation-motion-end-x");numberField("End Y",$motionEndY,id:"advanced-animation-motion-end-y")}
            HStack{integerField("Start ms",$motionStart,id:"advanced-animation-motion-start-time");integerField("End ms",$motionEnd,id:"advanced-animation-motion-end-time")}
            ModernStudioMenu(title:"Path easing",values:AdvancedAnimationEasing.editableIds,selection:motionEasing,label:pretty,metrics:metrics,id:"advanced-animation-motion-easing"){mode in
                if mode=="custom"{openTiming(.motionDraft)}else{motionEasing=mode}
            }
            ModernStudioButton(title:"Edit path timing",icon:"waveform.path",metrics:metrics,id:"advanced-animation-motion-custom"){openTiming(.motionDraft)}
            EasingCurvePreview(easing:motionEasing,curve:motionEasing=="custom" ? motionCurve:nil).frame(height:56)
            ModernStudioButton(title:"Apply Motion Path",icon:"checkmark",metrics:metrics,selected:true,id:"advanced-animation-motion-apply"){saveMotion()}
            if let path=scene?.motionPaths.first(where:{$0.targetId==target?.id && $0.targetKind==target?.kind}){ModernStudioButton(title:"Remove Motion Path",icon:"trash",metrics:metrics,id:"advanced-animation-motion-remove"){if let state=animation?.removingMotionPath(sceneId:scene?.id ?? "",pathId:path.id){commit(state);motionEditor=false}}}
        }
    }
    private var clipOverlay:some View{
        ModernAnimationOverlay(title:"Frame Clips",metrics:metrics,onClose:{clipEditor=false}){
            if let scene{
                ForEach(scene.clips.indices,id:\.self){index in HStack{Text(engine.document.frames.first{$0.id==scene.clips[index].frameId}?.name ?? "Frame").font(.caption);Spacer();Text("\(scene.clips[index].startMs) ms · \(scene.clips[index].durationMs) ms").font(.caption2)}}
                ModernStudioMenu(title:"Frame",values:engine.document.frames.map(\.id),selection:clipFrameId,label:{id in engine.document.frames.first{$0.id==id}?.name ?? "Frame"},metrics:metrics,id:"advanced-animation-clip-frame"){clipFrameId=$0}
                HStack{integerField("Start ms",$clipStart,id:"advanced-animation-clip-start");integerField("Duration ms",$clipDuration,id:"advanced-animation-clip-duration")}
                ModernStudioButton(title:"Insert / replace clip",icon:"plus",metrics:metrics,selected:true,id:"advanced-animation-clip-apply"){saveClip()}
            }
        }
    }
    private func beginScene(){sceneName="Scene \((animation?.scenes.count ?? 0)+1)";sceneDuration=5000;addingScene=true;editingScene=false;playing=false}
    private func saveScene(){
        sceneNameFocused=false
        guard (40...120_000).contains(sceneDuration),!sceneName.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{toast("Use a name and duration from 40–120000 ms");return}
        let next:AdvancedAnimationState?
        if editingScene,let scene,let current=animation{
            // Keep clips inside the requested duration. Reject a truncation
            // that would remove keyframes or motion-path time implicitly.
            guard scene.tracks.flatMap(\.keyframes).allSatisfy({$0.timeMs<=sceneDuration}),scene.motionPaths.allSatisfy({$0.endMs<=sceneDuration}) else{toast("Move keyframes and paths before shortening this scene");return}
            var updated=current;guard let i=updated.scenes.firstIndex(where:{$0.id==scene.id})else{return};updated.scenes[i].name=sceneName;updated.scenes[i].durationMs=sceneDuration;updated.scenes[i].clips=scene.clips.compactMap{clip in guard clip.startMs<sceneDuration else{return nil};return AdvancedFrameClip(frameId:clip.frameId,startMs:clip.startMs,durationMs:min(clip.durationMs,sceneDuration-clip.startMs))};updated.playheadMs=min(updated.playheadMs,sceneDuration);next=updated.isValid ? updated:nil
        }else if let animation{next=animation.addingScene(frameId:engine.document.activeFrameId,name:sceneName,durationMs:sceneDuration)}else{next=AdvancedAnimationState.fromFrame(frameId:engine.document.activeFrameId,name:sceneName,durationMs:sceneDuration)}
        guard let next else{toast("Scene setup exceeds supported limits");return};commit(next);addingScene=false;editingScene=false;timeMs=0;syncTarget()
    }
    private func saveClip(){
        guard let animation,let scene,clipStart>=0,clipDuration>=1,clipStart<=duration,clipDuration<=duration-clipStart else{toast("Clip must fit inside the active scene");return}
        let end=clipStart+clipDuration;var clips:[AdvancedFrameClip]=[]
        for clip in scene.clips{let oldEnd=clip.startMs+clip.durationMs;if oldEnd<=clipStart || clip.startMs>=end{clips.append(clip)}else{if clip.startMs<clipStart{clips.append(.init(frameId:clip.frameId,startMs:clip.startMs,durationMs:clipStart-clip.startMs))};if oldEnd>end{clips.append(.init(frameId:clip.frameId,startMs:end,durationMs:oldEnd-end))}}}
        clips.append(.init(frameId:clipFrameId,startMs:clipStart,durationMs:clipDuration));clips.sort{$0.startMs<$1.startMs}
        if let next=animation.clips(scene.id,clips:clips){commit(next);clipEditor=false}else{toast("Frame clips overlap or exceed limits")}
    }
    private func putKey(){guard let target,let scene,let animation,keyValue.isFinite else{toast("Select a target and enter a valid value");return};guard let next=animation.upsertingKeyframe(sceneId:scene.id,targetId:target.id,targetKind:target.kind,channel:channel.rawValue,timeMs:timeMs,value:keyValue,easing:easing,timingCurve:easing=="custom" ? keyCurve:nil)else{toast("Keyframe value or time exceeds supported limits");return};commit(next);toast("Actual keyframe saved in scene")}
    private func deleteKey(){guard let animation,let scene,let selectedTrack,let next=animation.removingKeyframe(sceneId:scene.id,trackId:selectedTrack.id,timeMs:timeMs)else{toast("Move playhead to an existing keyframe");return};commit(next)}
    private var currentMotionSegment:AdvancedMotionSegment{
        AdvancedMotionSegment(start:.init(x:motionStartX,y:motionStartY),control1:.init(x:motionC1X,y:motionC1Y),control2:.init(x:motionC2X,y:motionC2Y),end:.init(x:motionEndX,y:motionEndY))
    }
    private var displayMotionSegments:[AdvancedMotionSegment]{
        var copy=motionSegments
        if copy.indices.contains(motionSegmentIndex){let segment=currentMotionSegment;copy[motionSegmentIndex]=segment;if motionSegmentIndex>0{copy[motionSegmentIndex-1].end=segment.start};if motionSegmentIndex+1<copy.count{copy[motionSegmentIndex+1].start=segment.end}}
        return copy
    }
    private func beginMotion(){
        guard let target,let scene else{return}
        playing=false
        if let path=scene.motionPaths.first(where:{$0.targetId==target.id && $0.targetKind==target.kind}){
            editingMotionId=path.id;motionSegments=path.segments;motionStart=path.startMs;motionEnd=path.endMs;motionEasing=path.easing;motionCurve=path.timingCurve ?? .easeInOut
        }else{
            editingMotionId=nil;motionEasing=easing;motionCurve=keyCurve;motionStart=0;motionEnd=scene.durationMs
            motionSegments=[AdvancedMotionSegment(start:.init(x:0,y:0),control1:.init(x:0.1,y:-0.15),control2:.init(x:0.2,y:-0.15),end:.init(x:0.3,y:0))]
        }
        motionSegmentIndex=0;loadMotionSegment(0);motionEditor=true
    }
    private func flushMotionSegment()->Bool{
        guard currentMotionSegment.isValid else{toast("Use a nonzero segment with finite coordinates from -3 to 3");return false}
        motionSegments=displayMotionSegments
        return true
    }
    private func loadMotionSegment(_ index:Int){
        guard motionSegments.indices.contains(index)else{return}
        motionSegmentIndex=index
        let part=motionSegments[index]
        motionStartX=part.start.x;motionStartY=part.start.y
        motionC1X=part.control1.x;motionC1Y=part.control1.y
        motionC2X=part.control2.x;motionC2Y=part.control2.y
        motionEndX=part.end.x;motionEndY=part.end.y
    }
    private func selectMotionSegment(_ index:Int){guard flushMotionSegment() else{return};loadMotionSegment(index)}
    private func addMotionSegment(){
        guard motionSegments.count<32,flushMotionSegment(),let last=motionSegments.last else{return}
        let start=last.end,delta=start.x<2.7 ? 0.3:-0.3
        motionSegments.append(AdvancedMotionSegment(start:start,control1:.init(x:start.x+delta/3,y:start.y),control2:.init(x:start.x+delta*2/3,y:start.y),end:.init(x:start.x+delta,y:start.y)))
        loadMotionSegment(motionSegments.count-1)
    }
    private func deleteMotionSegment(){
        guard motionSegments.count>1,motionSegments.indices.contains(motionSegmentIndex)else{return}
        motionSegments=displayMotionSegments
        let removed=motionSegments.remove(at:motionSegmentIndex)
        if motionSegmentIndex<motionSegments.count{motionSegments[motionSegmentIndex].start=removed.start}
        loadMotionSegment(min(motionSegmentIndex,motionSegments.count-1))
    }
    private func saveMotion(){
        guard let scene,let target,let animation,flushMotionSegment() else{return}
        let path=AdvancedMotionPath(id:editingMotionId ?? UUID().uuidString.lowercased(),targetId:target.id,targetKind:target.kind,startMs:motionStart,endMs:motionEnd,easing:motionEasing,segments:motionSegments,timingCurve:motionEasing=="custom" ? motionCurve:nil)
        if let next=animation.settingMotionPath(sceneId:scene.id,path:path){commit(next);motionEditor=false}else{toast("Set valid connected nonzero segments and scene duration")}
    }
    // Previous and next are independent persisted Paper values. Existing
    // drawings without overrides continue to read the legacy common opacity.
    private func effectiveOnion(_ state:AdvancedAnimationState,previous:Bool)->Double{
        (previous ? state.onionPreviousOpacity:state.onionNextOpacity) ?? state.onionOpacity
    }
    private func paperOnionState(_ state:AdvancedAnimationState,previous:Bool,value:Double)->AdvancedAnimationState?{
        guard value.isFinite,(0...1).contains(value) else{return nil}
        return state.settingOnionOpacities(previous:previous ? value:state.onionPreviousOpacity,
            next:previous ? state.onionNextOpacity:value)
    }
    private var paperOnionPreviewState:AdvancedAnimationState?{
        guard paper,let draft=paperOnionDrag,draft.document==engine.document,draft.original==animation else{return nil}
        return paperOnionState(draft.original,previous:draft.previous,value:draft.value)
    }
    private func paperOnionValue(previous:Bool)->Double{
        if let draft=paperOnionDrag,draft.previous==previous,draft.document==engine.document,draft.original==animation{return draft.value}
        guard let animation else{return 0.4}
        return effectiveOnion(animation,previous:previous)
    }
    private func editPaperOnion(previous:Bool,value:Double){
        guard value.isFinite,(0...1).contains(value) else{return}
        if var draft=paperOnionDrag{
            guard draft.previous==previous,draft.document==engine.document,draft.original==animation else{
                paperOnionDrag=nil;toast("The animation changed. Adjust its current onion settings again.");return
            }
            draft.value=value;paperOnionDrag=draft
            return
        }
        // Native accessibility adjustments may set a value without a pointer
        // sequence. Commit that single explicit adjustment directly.
        guard let animation,effectiveOnion(animation,previous:previous) != value,
              let next=paperOnionState(animation,previous:previous,value:value)else{return}
        commit(next)
    }
    private func paperOnionEditing(previous:Bool,editing:Bool){
        if editing{
            guard let animation else{return}
            paperOnionDrag = .init(document:engine.document,original:animation,previous:previous,
                value:effectiveOnion(animation,previous:previous))
        }else{
            guard let draft=paperOnionDrag,draft.previous==previous else{return}
            paperOnionDrag=nil
            guard draft.document==engine.document,draft.original==animation else{
                toast("The animation changed. Adjust its current onion settings again.");return
            }
            guard effectiveOnion(draft.original,previous:previous) != draft.value,
                  let next=paperOnionState(draft.original,previous:previous,value:draft.value)else{return}
            // A genuine continuous drag previews actual rendering, but only
            // its final validated value enters document history.
            commit(next)
        }
    }
    private func paperOnionSlider(title:String,previous:Bool,id:String)->some View{
        let reading="\(Int((paperOnionValue(previous:previous)*100).rounded()))%"
        return VStack(alignment:.leading,spacing:0){
            HStack{
                PaperCopy(value:title,size:13,color:p.text);Spacer()
                PaperCopy(value:reading,size:12.5,bold:true,color:p.action)
            }
            Slider(value:Binding(get:{paperOnionValue(previous:previous)},set:{editPaperOnion(previous:previous,value:$0)}),
                in:0...1,step:0.01,onEditingChanged:{paperOnionEditing(previous:previous,editing:$0)})
                .tint(p.primaryFill).frame(minHeight:44)
                .accessibilityLabel(title).accessibilityValue(reading).accessibilityIdentifier(id)
        }.onDisappear{
            if paperOnionDrag?.previous==previous{paperOnionDrag=nil}
        }
    }
    private func setOnion(previous:Int?=nil,next:Int?=nil,opacity:Double?=nil){guard let animation,let updated=animation.settingOnion(previous:previous ?? animation.onionPrevious,next:next ?? animation.onionNext,opacity:opacity ?? animation.onionOpacity)else{return};commit(updated)}
    private func reorderScene(_ id:String,delta:Int){guard let animation,let index=animation.scenes.firstIndex(where:{$0.id==id}),let next=animation.reorderingScene(id,index:index+delta)else{return};commit(next)}
    private func commit(_ next:AdvancedAnimationState){let currentTime=next.activeSceneId==animation?.activeSceneId ? min(timeMs,next.activeScene?.durationMs ?? 0):next.playheadMs;let value=next.seeking(currentTime) ?? next;if !engine.setAdvancedAnimationState(value){toast(engine.lastError ?? "Animation edit could not be applied")}}
    private func seek(_ value:Int){timeMs=max(0,min(duration,value));syncKeyValue();if dragSession==nil{readTiming(selectedTrack?.keyframes.first{$0.timeMs==timeMs})}}
    private func readTiming(_ key:AdvancedAnimationKeyframe?){if let key{easing=key.easing;keyCurve=key.timingCurve ?? .easeInOut}}
    private func openTiming(_ destination:TimingEditContext.Destination){
        guard let animation,let scene else{return}
        playing=false;clearDrag();timingError=""
        if destination == .selectedKeys{
            guard !pickedKeys.isEmpty else{return}
            let first=scene.tracks.lazy.compactMap{track in track.keyframes.first{pickedKeys.contains(.init(trackId:track.id,timeMs:$0.timeMs))}}.first
            timingDraft=first?.timingCurve ?? .easeInOut
        }else{timingDraft=destination == .motionDraft ? motionCurve:keyCurve}
        timingEditor=TimingEditContext(destination:destination,sceneId:scene.id,original:animation,selection:pickedKeys)
    }
    private func timingOverlay(_ context:TimingEditContext)->some View{
        ModernAnimationOverlay(title:"Custom timing curve",metrics:metrics,onClose:{timingEditor=nil}){
            Text(context.destination == .selectedKeys ? "Outgoing interpolation for "+String(context.selection.count)+" selected keys." : context.destination == .motionDraft ? "Timing for this path. Save the motion path to apply it to the scene." : "Timing for the next Add / Update Keyframe.").font(.caption)
            Text("Drag either handle. Horizontal position is time; vertical position is progress.").font(.caption).foregroundStyle(modern.secondary)
            AdvancedTimingHandles(curve:$timingDraft).frame(height:140)
            HStack{numberField("1 · time",$timingDraft.x1,id:"advanced-timing-x1");numberField("progress",$timingDraft.y1,id:"advanced-timing-y1")}
            HStack{numberField("2 · time",$timingDraft.x2,id:"advanced-timing-x2");numberField("progress",$timingDraft.y2,id:"advanced-timing-y2")}
            if !timingDraft.isValid{Text("Use 0–1 coordinates, with handle 1 no later or higher than handle 2.").font(.caption)}
            if !timingError.isEmpty{Text(timingError).font(.caption)}
            HStack{
                ModernStudioButton(title:"Cancel",metrics:metrics,id:"advanced-timing-cancel"){timingEditor=nil}
                ModernStudioButton(title:"Apply curve",icon:"checkmark",metrics:metrics,selected:true,id:"advanced-timing-apply",disabled:!timingDraft.isValid){applyTiming(context)}
            }
        }
    }
    private func applyTiming(_ context:TimingEditContext){
        guard let current=animation,current==context.original,current.activeSceneId==context.sceneId,timingDraft.isValid else{timingError="Timeline changed. Close and reopen the curve editor.";return}
        switch context.destination{
        case .selectedKeys:
            do{
                let edit=try AdvancedTimelineEditing.setInterpolation(current,sceneId:context.sceneId,selection:context.selection,easing:"custom",curve:timingDraft)
                guard applyEdit(edit)else{timingError="The selected keys could not be updated.";return}
            }catch{timingError=error.localizedDescription;return}
            keyCurve=timingDraft;easing="custom"
        case .keyDraft:keyCurve=timingDraft;easing="custom"
        case .motionDraft:motionCurve=timingDraft;motionEasing="custom"
        }
        timingEditor=nil
    }
    private func syncTarget(){if let target,targets.contains(target){return};target=targets.first;syncKeyValue()}
    private func syncKeyValue(){let live=dragCandidate?.state.activeScene?.tracks.first{$0.targetId==target?.id && $0.targetKind==target?.kind && $0.channel==channel.rawValue};keyValue=(live ?? selectedTrack)?.valueAt(timeMs) ?? channel.neutral}
    private func selectTrack(_ track:AdvancedAnimationTrack){target=targets.first{$0.id==track.targetId && $0.kind==track.targetKind};channel=AdvancedAnimationChannel(rawValue:track.channel) ?? .translationX;readTiming(track.keyframes.first(where:{$0.timeMs==timeMs}));syncKeyValue()}
    private func playbackLoop()async{
        guard playing else{return};let initial=timeMs,start=Date()
        while !Task.isCancelled && playing{
            let elapsed=max(0,Int(Date().timeIntervalSince(start)*1000)),position=initial+elapsed
            if position>=duration{
                if animation?.loopPlayback==true{timeMs=position%max(1,duration)}
                else{timeMs=duration;playing=false;break}
            }else{timeMs=position}
            try? await Task.sleep(nanoseconds:UInt64(1_000_000_000/max(1,min(24,fps))))
        }
        if !Task.isCancelled{syncKeyValue()}
    }
    private func samePlaybackSource(_ older:AnimationPreviewRequest,_ current:AnimationPreviewRequest)->Bool{
        older.document==current.document && older.sceneId==current.sceneId &&
            older.animation==current.animation && older.onion==current.onion && older.paper==current.paper
    }
    private func enqueuePreview(_ value:AnimationPreviewRequest?){
        pendingPreview=value
        guard value != nil else{preview=nil;paperRenderedRequest=nil;paperFailedRequest=nil;previewFailed=false;return}
        guard previewWorker==nil else{return}
        previewRequestToken &+= 1
        let token=previewRequestToken
        previewWorker=Task{@MainActor in await renderPendingPreviews(token:token)}
    }
    private func renderPendingPreviews(token:Int)async{
        // A cancelled old route can finish after a new worker starts. Only
        // the owning generation may clear the current worker or publish.
        defer{if previewRequestToken==token{previewWorker=nil}}
        while !Task.isCancelled,previewRequestToken==token,let next=pendingPreview{
            pendingPreview=nil
            if !playing{
                try? await Task.sleep(nanoseconds:50_000_000)
                guard !Task.isCancelled,previewRequestToken==token else{return}
                if pendingPreview != nil{continue}
            }
            do{
                let result=try await Task.detached(priority:.userInitiated){
                    let frame=try DrawingStudioRenderer.renderAdvancedAnimation(document:next.document,state:next.animation,sceneId:next.sceneId,timeMs:next.timeMs,maximumSide:640,onion:next.onion)
                    guard let bytes=frame.pngData()else{throw CocoaError(.fileWriteUnknown)}
                    let pixels=next.paper ? PaperNativePreviewPixels.decode(bytes,maximumSide:640):nil
                    return (bytes,pixels)
                }.value
                guard !Task.isCancelled,previewRequestToken==token else{return}
                guard let current=request,current.document==next.document,current.sceneId==next.sceneId,current.paper==next.paper else{continue}
                // The Paper live playback sample may differ only in time,
                // never its actual animation state/onion/source identity.
                if current==next || (playing && (!paper || samePlaybackSource(next,current))){
                    let decoded=next.paper ? result.1.map{UIImage(cgImage:$0)}:UIImage(data:result.0)
                    preview=decoded;previewFailed=decoded==nil;renderedFrameMs=next.timeMs
                    paperRenderedRequest=decoded==nil ? nil:next
                    paperFailedRequest=decoded==nil ? next:nil
                }
            }catch{
                guard !Task.isCancelled,previewRequestToken==token else{return}
                if request==next{preview=nil;previewFailed=true;paperRenderedRequest=nil;paperFailedRequest=next}
            }
        }
    }
    private func objectName(_ item:DrawingObject)->String{if item.kind=="text"{return String(item.text.prefix(40))};if let label=item.advancedVectorStyle?.shapeLabel{return label};return DrawingCatalog.find(item.toolId)?.name ?? item.kind.capitalized}
    private func objectIcon(_ item:DrawingObject)->String{switch item.kind{case "image":return "photo";case "text":return "textformat";case "path":return "point.topleft.down.curvedto.point.bottomright.up";default:return "paintbrush"}}
    private func trackName(_ track:AdvancedAnimationTrack)->String{(targets.first{$0.id==track.targetId}?.name ?? "Object")+" · "+pretty(track.channel)}
    private func timecode(_ value:Int)->String{String(format:"%02d:%02d.%02d",value/60000,(value/1000)%60,(value%1000)/10)}
    private func pretty(_ value:String)->String{value.replacingOccurrences(of:"-",with:" ").capitalized}
    private func integerField(_ label:String,_ value:Binding<Int>,id:String,signed:Bool=false)->some View{HStack{Text(label).font(.caption);TextField(label,value:value,format:.number.grouping(.never)).keyboardType(signed ? .numbersAndPunctuation:.numberPad).multilineTextAlignment(.trailing).accessibilityIdentifier(id)}.padding(6).modifier(ModernStudioPlate(radius:8))}
    private func numberField(_ label:String,_ value:Binding<Double>,id:String)->some View{HStack{Text(label).font(.caption);TextField(label,value:value,format:.number.precision(.fractionLength(0...3)).grouping(.never)).keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing).accessibilityIdentifier(id)}.padding(6).modifier(ModernStudioPlate(radius:8))}
    private func toast(_ value:String){message=value;Task{@MainActor in try? await Task.sleep(nanoseconds:2_400_000_000);if message==value{message=""}}}
}
private struct ModernAnimationOverlay<Content:View>:View{
    let title:String,metrics:AdvancedMetrics,onClose:()->Void
    let content:Content
    init(title:String,metrics:AdvancedMetrics,onClose:@escaping()->Void,@ViewBuilder content:()->Content){self.title=title;self.metrics=metrics;self.onClose=onClose;self.content=content()}
    var body:some View{ZStack{Color.black.opacity(0.55).ignoresSafeArea().onTapGesture(perform:onClose);VStack(alignment:.leading,spacing:8){HStack{Text(title).font(.headline);Spacer();ModernStudioIcon(icon:"xmark",label:"Close",id:"advanced-animation-overlay-close",metrics:metrics,action:onClose)};ModernStudioRule();ScrollView{VStack(alignment:.leading,spacing:7){content}}}.padding(14).frame(width:min(490,metrics.width*0.62),height:min(450,metrics.height*0.82)).modifier(ModernStudioPlate(radius:18)).accessibilityAddTraits(.isModal)}}
}
private struct AnimationFrameThumbnail:View{
    var modern=ModernStudioAppearance()
    let document:DrawingDocument,id:String
    @State private var preview:UIImage?
    var body:some View{ZStack{modern.background;if let preview{Image(uiImage:preview).resizable().scaledToFit()}}.clipShape(RoundedRectangle(cornerRadius:6)).task(id:document){let doc=document,frame=id;let data=try? await Task.detached(priority:.utility){try DrawingStudioRenderer.framePreviewData(document:doc,frameId:frame,maximumSide:240)}.value;guard !Task.isCancelled else{return};preview=data.flatMap{UIImage(data:$0)}}.accessibilityHidden(true)}
}
/// Visible Paper frame cells report only successfully decoded native
/// thumbnail bytes for their exact document and frame, never a loading tile.
private struct PaperAnimationFrameTile:View{
    let document:DrawingDocument,frameID:String
    let index:Int
    let width:CGFloat
    let selected:Bool
    let onChoose:()->Void
    @Environment(\.colorScheme) private var scheme
    @State private var thumbnail:UIImage?
    @State private var displayed:Key?
    @State private var failed=false
    private struct Key:Equatable{let document:DrawingDocument;let frameID:String}
    private var key:Key{.init(document:document,frameID:frameID)}
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    private var status:String{
        if displayed != key{return "Rendering"}
        return thumbnail != nil ? "Rendered":failed ? "Preview unavailable":"Rendering"
    }
    var body:some View{
        Button(action:onChoose){
            ZStack(alignment:.bottomLeading){
                ZStack{
                    p.fill
                    if displayed==key,let thumbnail{Image(uiImage:thumbnail).resizable().scaledToFit()}
                    else if displayed==key && failed{GrapseePaperIcon(name:"Image",size:18,color:p.muted)}
                    else{ProgressView().controlSize(.small)}
                }.frame(width:max(1,width-4),height:53).clipShape(RoundedRectangle(cornerRadius:5))
                    .accessibilityHidden(true)
                PaperCopy(value:String(index),size:10.8,bold:true,color:.white).padding(4)
                    .background(.black.opacity(0.65),in:RoundedRectangle(cornerRadius:6)).padding(2)
            }.frame(width:width,height:63).background(p.fill,in:RoundedRectangle(cornerRadius:8))
                .overlay{if selected{RoundedRectangle(cornerRadius:8).strokeBorder(p.primaryFill,lineWidth:2)}}
                .contentShape(Rectangle())
        }.accessibilityIdentifier("paper-animation-frame-"+String(index))
            .accessibilityLabel("Frame "+String(index)).accessibilityValue(status)
            .accessibilityAddTraits(selected ? .isSelected:[])
            .task(id:key){
                let snapshot=key
                let pixels=await Task.detached(priority:.utility){
                    guard let bytes=try? DrawingStudioRenderer.framePreviewData(document:snapshot.document,frameId:snapshot.frameID,maximumSide:240) else{return nil as CGImage?}
                    return PaperNativePreviewPixels.decode(bytes,maximumSide:240)
                }.value
                guard !Task.isCancelled else{return}
                thumbnail=pixels.map{UIImage(cgImage:$0)};failed=pixels==nil;displayed=snapshot
            }
    }
}
private struct TimelineScale:View{
    var modern=ModernStudioAppearance()
    let duration:Int,timeMs:Int
    var body:some View{Canvas{context,size in
        let count=max(1,min(8,duration/1000));var path=Path()
        for i in 0...count{let x=CGFloat(i)*size.width/CGFloat(count),time=Double(i*duration)/Double(count*1000);path.move(to:CGPoint(x:x,y:0));path.addLine(to:CGPoint(x:x,y:size.height));context.draw(Text(String(format:"%.1fs",time)).font(.system(size:9)).foregroundColor(modern.secondary),at:CGPoint(x:min(size.width-15,max(15,x)),y:9))};context.stroke(path,with:.color(modern.border),lineWidth:0.6)
        let x=CGFloat(timeMs)*size.width/CGFloat(max(1,duration));var cursor=Path();cursor.move(to:CGPoint(x:x,y:0));cursor.addLine(to:CGPoint(x:x,y:size.height));context.stroke(cursor,with:.color(modern.highlight),lineWidth:1.2)
    }.accessibilityHidden(true)}
}
private struct TimelineTrackStrip:View{
    var modern=ModernStudioAppearance()
    let track:AdvancedAnimationTrack,previewTrack:AdvancedAnimationTrack?,duration:Int,timeMs:Int,selected:Set<AdvancedTimelineKeyRef>
    let onBegin:(Int,Int)->Void,onMove:(Int)->Void,onFinish:(Int,Bool)->Void,onCancel:()->Void
    var body:some View{
        ZStack{
            Canvas{context,size in
                let actual=previewTrack ?? track,d=CGFloat(max(1,duration)),w=size.width,cy=size.height/2
                func x(_ t:Int)->CGFloat{CGFloat(t)*w/d}
                if let a=actual.keyframes.first,let b=actual.keyframes.last{
                    context.fill(Path(roundedRect:CGRect(x:x(a.timeMs),y:5,width:max(2,x(b.timeMs)-x(a.timeMs)),height:max(1,size.height-10)),cornerRadius:4),with:.color(modern.accent.opacity(0.38)))
                }
                // Each selected/candidate diamond lives at its exact scene time, including endpoints.
                for k in actual.keyframes{
                    let active=selected.contains(.init(trackId:actual.id,timeMs:k.timeMs)),r:CGFloat=active ? 6:4
                    let cx=min(max(r,x(k.timeMs)),max(r,w-r))
                    var diamond=Path();diamond.move(to:CGPoint(x:cx,y:cy-r));diamond.addLine(to:CGPoint(x:cx+r,y:cy));diamond.addLine(to:CGPoint(x:cx,y:cy+r));diamond.addLine(to:CGPoint(x:cx-r,y:cy));diamond.closeSubpath()
                    context.fill(diamond,with:.color(active ? .white:modern.highlight))
                    if active{context.stroke(diamond,with:.color(modern.accent),lineWidth:2)}
                }
                var cursor=Path();cursor.move(to:CGPoint(x:x(timeMs),y:0));cursor.addLine(to:CGPoint(x:x(timeMs),y:size.height))
                context.stroke(cursor,with:.color(modern.highlight),lineWidth:1)
            }
            TimelineContactSurface(duration:duration,onBegin:onBegin,onMove:onMove,onFinish:onFinish,onCancel:onCancel)
        }
        .accessibilityElement(children:.ignore)
        .accessibilityLabel("Editable \(track.channel) keyframe lane")
        .accessibilityValue("\(track.keyframes.count) keys; selected \(selected.filter{$0.trackId==track.id}.count); times "+track.keyframes.prefix(16).map{String($0.timeMs)}.joined(separator:", "))
        .accessibilityIdentifier("advanced-animation-strip-"+track.id)
    }
}
/// UIKit separates a horizontal key drag from scrolling the enclosing vertical track list.
/// Recogniser cancellation never commits a drag; tapping and dragging do not both dispatch.
private struct TimelineContactSurface:UIViewRepresentable{
    let duration:Int,onBegin:(Int,Int)->Void,onMove:(Int)->Void,onFinish:(Int,Bool)->Void,onCancel:()->Void
    func makeUIView(context:Context)->TimelineContactView{
        let v=TimelineContactView();v.backgroundColor = .clear;v.isAccessibilityElement=false;v.configure(self);return v
    }
    func updateUIView(_ v:TimelineContactView,context:Context){v.configure(self)}
    static func dismantleUIView(_ view:TimelineContactView,coordinator:()){view.abort()}
}
private final class TimelineContactView:UIView,UIGestureRecognizerDelegate{
    var value:TimelineContactSurface?
    private var active=false
    private lazy var pan=UIPanGestureRecognizer(target:self,action:#selector(drag(_:)))
    private lazy var tap=UITapGestureRecognizer(target:self,action:#selector(tapped(_:)))
    func configure(_ value:TimelineContactSurface){self.value=value
        if pan.view==nil{
            pan.maximumNumberOfTouches=1;pan.delegate=self;tap.require(toFail:pan);addGestureRecognizer(pan);addGestureRecognizer(tap)
        }
    }
    override func gestureRecognizerShouldBegin(_ gestureRecognizer:UIGestureRecognizer)->Bool{
        if gestureRecognizer===pan{let v=pan.velocity(in:self);return abs(v.x)>=abs(v.y)}
        return true
    }
    func gestureRecognizer(_ gestureRecognizer:UIGestureRecognizer,shouldRecognizeSimultaneouslyWith other:UIGestureRecognizer)->Bool{
        // A vertical parent may arbitrate gestures; the track itself only begins horizontally.
        other.view is UIScrollView
    }
    private func clock(_ x:CGFloat)->Int{Int((min(1,max(0,x/max(1,bounds.width)))*CGFloat(value?.duration ?? 0)).rounded())}
    private var tolerance:Int{max(1,Int((CGFloat(value?.duration ?? 0)*12/max(1,bounds.width)).rounded(.up)))}
    @objc private func tapped(_ g:UITapGestureRecognizer){guard g.state == .ended,let value else{return};let t=clock(g.location(in:self).x);value.onBegin(t,tolerance);value.onFinish(t,false)}
    @objc private func drag(_ g:UIPanGestureRecognizer){guard let value else{return};let p=g.location(in:self),v=g.translation(in:self)
        switch g.state{
        case .began:
            active=true;value.onBegin(clock(p.x-v.x),tolerance);value.onMove(clock(p.x))
        case .changed:if active{value.onMove(clock(p.x))}
        case .ended:if active{active=false;value.onFinish(clock(p.x),true)}
        case .cancelled,.failed:abort()
        default:break
        }
    }
    func abort(){guard active else{return};active=false;value?.onCancel()}
}


private struct AdvancedTimingHandles:View{
    var modern=ModernStudioAppearance()
    @Binding var curve:AdvancedTimingCurve
    private let inset:CGFloat=22
    var body:some View{
        GeometryReader{geo in
            let w=max(1,geo.size.width-2*inset),h=max(1,geo.size.height-2*inset)
            let safe=curve.isValid ? curve:AdvancedTimingCurve.easeInOut
            let a=CGPoint(x:inset+w*CGFloat(safe.x1),y:inset+h*(1-CGFloat(safe.y1)))
            let b=CGPoint(x:inset+w*CGFloat(safe.x2),y:inset+h*(1-CGFloat(safe.y2)))
            let start=CGPoint(x:inset,y:inset+h),end=CGPoint(x:inset+w,y:inset)
            ZStack{
                Canvas{ctx,_ in
                    var handles=Path();handles.move(to:start);handles.addLine(to:a);handles.move(to:b);handles.addLine(to:end)
                    ctx.stroke(handles,with:.color(modern.secondary),style:StrokeStyle(lineWidth:1,dash:[3,3]))
                    var line=Path();line.move(to:start);line.addCurve(to:end,control1:a,control2:b)
                    ctx.stroke(line,with:.color(modern.highlight),lineWidth:2)
                }
                ForEach([1,2],id:\.self){index in
                    let p=index==1 ? a:b
                    Text(String(index)).font(.caption.bold()).frame(width:22,height:22)
                        .background(Circle().fill(modern.accent)).frame(width:44,height:44)
                        .contentShape(Rectangle())
                        .highPriorityGesture(DragGesture(minimumDistance:0,coordinateSpace:.named("advanced-timing-plane")).onChanged{v in
                            let x=min(1,max(0,Double((v.location.x-inset)/w))),y=min(1,max(0,1-Double((v.location.y-inset)/h)))
                            var next=curve.isValid ? curve:.easeInOut
                            if index==1{next.x1=min(x,next.x2);next.y1=min(y,next.y2)}
                            else{next.x2=max(x,next.x1);next.y2=max(y,next.y1)}
                            curve=next
                        })
                        .accessibilityLabel("Timing handle "+String(index))
                        .accessibilityIdentifier("advanced-timing-handle-"+String(index))
                        .position(p)
                }
            }.coordinateSpace(name:"advanced-timing-plane").modifier(ModernStudioPlate(radius:8))
        }
    }
}

private struct EasingCurvePreview:View{
    var modern=ModernStudioAppearance()
    let easing:String
    var curve:AdvancedTimingCurve?=nil
    var body:some View{Canvas{context,size in let margin:CGFloat=7,w=max(1,size.width-2*margin),h=max(1,size.height-2*margin);var p=Path();for i in 0...40{let t=Double(i)/40,v=AdvancedAnimationEasing.value(easing,fraction:t,curve:curve) ?? t;let point=CGPoint(x:margin+w*CGFloat(t),y:margin+h*CGFloat(1-v));if i==0{p.move(to:point)}else{p.addLine(to:point)}};context.stroke(p,with:.color(modern.highlight),style:StrokeStyle(lineWidth:2,lineCap:.round))}.accessibilityHidden(true)}
}

/// Display the exact cubic controls currently being edited, rather than a stock easing illustration.
private struct MotionPathPlot:View{
    var modern=ModernStudioAppearance()
    let segments:[AdvancedMotionSegment],index:Int
    var body:some View{Canvas{context,size in
        let points=segments.flatMap{[$0.start,$0.control1,$0.control2,$0.end]}
        guard !points.isEmpty,points.allSatisfy({$0.x.isFinite && $0.y.isFinite})else{return}
        let minX=points.map(\.x).min() ?? 0,maxX=points.map(\.x).max() ?? 1
        let minY=points.map(\.y).min() ?? 0,maxY=points.map(\.y).max() ?? 1
        let width=max(0.1,maxX-minX),height=max(0.1,maxY-minY)
        let scale=min(Double(max(1,size.width-16))/width,Double(max(1,size.height-16))/height)
        func point(_ p:AdvancedMotionPoint)->CGPoint{
            CGPoint(x:Double(size.width)/2+(p.x-(minX+maxX)/2)*scale,y:Double(size.height)/2+(p.y-(minY+maxY)/2)*scale)
        }
        for (i,segment) in segments.enumerated(){
            var path=Path();path.move(to:point(segment.start));path.addCurve(to:point(segment.end),control1:point(segment.control1),control2:point(segment.control2))
            context.stroke(path,with:.color(i==index ? modern.highlight:modern.secondary),lineWidth:i==index ? 2.4:1.2)
            if i==index{
                var controls=Path();controls.move(to:point(segment.start));controls.addLine(to:point(segment.control1));controls.move(to:point(segment.end));controls.addLine(to:point(segment.control2))
                context.stroke(controls,with:.color(modern.secondary),style:StrokeStyle(lineWidth:1,dash:[3,3]))
                for p in [segment.start,segment.control1,segment.control2,segment.end]{let c=point(p);context.fill(Path(ellipseIn:CGRect(x:c.x-3,y:c.y-3,width:6,height:6)),with:.color(modern.highlight))}
            }
        }
    }.accessibilityHidden(true)}
}

/// Plot actual editable baked keys, not a fabricated easing illustration.
private struct PhysicsTrackPlot:View{
    var modern=ModernStudioAppearance()
    let keys:[AdvancedAnimationKeyframe]
    var body:some View{Canvas{context,size in
        guard keys.count>=2,let first=keys.first,let last=keys.last,last.timeMs>first.timeMs else{return}
        let values=keys.map(\.value),lo=values.min() ?? 0,hi=values.max() ?? 1
        let span=max(0.001,hi-lo),margin:CGFloat=8,w=max(1,size.width-2*margin),h=max(1,size.height-2*margin)
        var line=Path()
        for (index,key) in keys.enumerated(){
            let x=margin+w*CGFloat(Double(key.timeMs-first.timeMs)/Double(last.timeMs-first.timeMs))
            let y=span<=0.001 ? size.height/2:margin+h*CGFloat(1-(key.value-lo)/span)
            let p=CGPoint(x:x,y:y)
            if index==0{line.move(to:p)}else{line.addLine(to:p)}
        }
        context.stroke(line,with:.color(modern.highlight),style:StrokeStyle(lineWidth:2,lineCap:.round,lineJoin:.round))
    }.accessibilityLabel("Preview of \(keys.count) actual editable physics keys")}
}

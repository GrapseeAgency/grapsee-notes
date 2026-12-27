import Foundation
import SwiftUI
import UIKit

private enum AnimationInspectorTab:String,CaseIterable,Identifiable{
    case animation,properties,effects
    var id:String{rawValue}
    var title:String{rawValue.capitalized}
}
private struct AnimationTarget:Identifiable,Hashable{
    let id:String,kind:String,name:String,icon:String
}
private struct AnimationPreviewRequest:Equatable{
    let document:DrawingDocument,animation:AdvancedAnimationState,sceneId:String,timeMs:Int,onion:Bool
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
    @Binding var engine:DrawingEngine
    @Environment(\.advancedLayoutVisibility) private var layout
    let metrics:AdvancedMetrics
    let onPageChange:(AdvancedDrawingPage)->Void
    @State private var tab:AnimationInspectorTab = .animation
    @State private var timeMs=0
    @State private var playing=false
    @State private var showOnion=true
    @State private var target:AnimationTarget?
    @State private var channel=AdvancedAnimationChannel.translationX
    @State private var keyValue=0.0
    @State private var easing="ease-in-out"
    @State private var sceneName=""
    @State private var sceneDuration=5000
    @State private var addingScene=false
    @State private var editingScene=false
    @State private var motionEditor=false
    @State private var physicsEditor=false
    @State private var physicsSettings=AdvancedPhysicsMotionSettings()
    @State private var physicsChannel="translation-y"
    @State private var physicsStart=0,physicsEnd=5000
    @State private var physicsReplace=false
    @State private var physicsWorking=false
    @State private var physicsPreview:PhysicsBakePreview?
    @State private var physicsError=""
    @State private var motionSegments:[AdvancedMotionSegment]=[]
    @State private var motionSegmentIndex=0
    @State private var editingMotionId:String?
    @FocusState private var sceneNameFocused:Bool
    @State private var clipEditor=false
    @State private var clipFrameId=""
    @State private var clipStart=0,clipDuration=1000
    @State private var motionStartX=0.0,motionStartY=0.0,motionEndX=0.3,motionEndY=0.0
    @State private var motionC1X=0.1,motionC1Y = -0.15,motionC2X=0.2,motionC2Y = -0.15
    @State private var motionStart=0,motionEnd=1000
    @State private var message=""
    @State private var preview:UIImage?
    @State private var previewFailed=false
    @State private var previewRequestToken=0
    @State private var pendingPreview:AnimationPreviewRequest?
    @State private var previewWorker:Task<Void,Never>?
    @State private var renderedFrameMs:Int?
    private var animation:AdvancedAnimationState?{engine.document.advancedAnimationState}
    private var scene:AdvancedAnimationScene?{animation?.activeScene}
    private var duration:Int{scene?.durationMs ?? 1000}
    private var fps:Int{animation?.fps ?? 24}
    private var displayedFrame:DrawingFrame{let id=scene?.frameAt(timeMs) ?? engine.document.activeFrameId;return engine.document.frames.first{$0.id==id} ?? engine.document.activeFrame}
    private var targets:[AnimationTarget]{displayedFrame.layers.flatMap{layer in [AnimationTarget(id:layer.id,kind:"layer",name:layer.name,icon:"square.3.layers.3d")]+layer.objects.filter{$0.kind != "erase" && $0.shape != "region-cut"}.map{item in AnimationTarget(id:item.id,kind:"object",name:objectName(item),icon:objectIcon(item))}}}
    private var selectedTrack:AdvancedAnimationTrack?{scene?.tracks.first{$0.targetId==target?.id && $0.targetKind==target?.kind && $0.channel==channel.rawValue}}
    private var request:AnimationPreviewRequest?{
        guard let animation,let scene else{return nil}
        // Bounded playback preview requests are intentionally coarser than
        // the export sample plan. Final export retains exact scene timing.
        let t=playing ? min(scene.durationMs,Int((Double(timeMs)/1000*Double(min(12,fps))).rounded(.down)*1000/Double(min(12,fps)))):timeMs
        return .init(document:engine.document,animation:animation,sceneId:scene.id,timeMs:t,onion:showOnion && !playing)
    }
    var body:some View{
        ZStack{
            HStack(spacing:metrics.gap){
                if layout.left{sceneAndLayers.frame(width:metrics.x(313))}
                VStack(spacing:metrics.gap){viewport.frame(maxHeight:.infinity);if layout.bottom{timeline.frame(height:max(135,metrics.height*0.41))}}.frame(maxWidth:.infinity,maxHeight:.infinity)
                if layout.right{inspector.frame(width:metrics.x(383))}
            }
            if addingScene || editingScene{sceneOverlay}
            if motionEditor{motionOverlay}
            if physicsEditor{physicsOverlay}
            if clipEditor{clipOverlay}
            if !message.isEmpty{VStack{Spacer();Text(message).font(.caption).padding(10).modifier(ModernStudioPlate(radius:10)).padding(8).accessibilityIdentifier("advanced-animation-feedback")}.allowsHitTesting(false)}
        }
        .onAppear{timeMs=animation?.playheadMs ?? 0;syncTarget()}
        .onChange(of:scene?.id){_ in playing=false;timeMs=0;syncTarget()}
        .onChange(of:channel){_ in syncKeyValue()}
        .onChange(of:target){_ in syncKeyValue()}
        .onChange(of:displayedFrame.id){_ in if !playing{syncTarget()}}
        .task(id:playing){await playbackLoop()}
        .onChange(of:request){value in enqueuePreview(value)}
        .onAppear{enqueuePreview(request)}
        .onDisappear{previewWorker?.cancel();previewWorker=nil;pendingPreview=nil;playing=false}
    }
    private var sceneAndLayers:some View{
        VStack(spacing:metrics.gap){
            ModernStudioPanel(metrics:metrics,id:"advanced-animation-scenes",padding:10){
                VStack(spacing:6){
                    HStack{Label("Scene Timeline",systemImage:"film").font(.headline);Spacer();ModernStudioIcon(icon:"plus",label:"Add scene",id:"advanced-animation-add-scene",metrics:metrics){beginScene()}}
                    ScrollView(.vertical,showsIndicators:true){VStack(spacing:5){
                        ForEach(animation?.scenes ?? []){item in sceneRow(item)}
                        if animation==nil{Text("Create a scene from your current real drawing frame.").font(.caption).foregroundStyle(ModernStudioTheme.secondary)}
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
        return Button{target=item;syncKeyValue()}label:{HStack(spacing:5){Image(systemName:layer?.visible==false ? "eye.slash":item.icon).foregroundStyle(ModernStudioTheme.highlight);Text(item.name).font(.system(size:metrics.font(17,floor:11))).lineLimit(1);Spacer(minLength:1);if layer?.locked==true{Image(systemName:"lock.fill").foregroundStyle(ModernStudioTheme.secondary)};if target==item{Image(systemName:"checkmark.circle.fill").foregroundStyle(ModernStudioTheme.highlight)}}.padding(6).padding(.leading,item.kind=="object" ? 12:0).frame(minHeight:metrics.hit(42)).modifier(ModernStudioPlate(selected:target==item,radius:7)).contentShape(Rectangle())}.accessibilityIdentifier("advanced-animation-target-"+item.id)
    }
    private var viewport:some View{
        ModernStudioPanel(metrics:metrics,id:"advanced-animation-viewport",padding:5){
            VStack(spacing:4){
                ZStack{
                    ModernStudioTheme.background
                    if let preview{Image(uiImage:preview).resizable().scaledToFit().accessibilityLabel("Rendered animation frame at \(renderedFrameMs ?? 0) milliseconds")}
                    else if previewFailed{Text("Animation preview cannot be rendered within supported limits.").font(.caption).foregroundStyle(ModernStudioTheme.secondary)}
                    else if animation==nil{AnimationFrameThumbnail(document:engine.document,id:engine.document.activeFrameId).scaledToFit()}
                    else{ProgressView("Rendering actual frame…").font(.caption)}
                }.clipShape(RoundedRectangle(cornerRadius:10)).frame(maxWidth:.infinity,maxHeight:.infinity).accessibilityIdentifier("advanced-animation-frame-preview")
                if playing,let renderedFrameMs{Text("Preview sample "+timecode(renderedFrameMs)+" · full timing retained on export").font(.caption2).foregroundStyle(ModernStudioTheme.secondary)}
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
                    ModernStudioIcon(icon:"plus.diamond",label:"Add keyframe",id:"advanced-animation-key-add",metrics:metrics,disabled:target==nil || animation==nil){putKey()}
                    ModernStudioIcon(icon:"doc.on.doc",label:"Duplicate keyframe at playhead",id:"advanced-animation-key-duplicate",metrics:metrics,disabled:selectedTrack==nil){if let selectedTrack{keyValue=selectedTrack.valueAt(timeMs);putKey()}}
                    ModernStudioIcon(icon:"trash",label:"Delete keyframe",id:"advanced-animation-key-delete",metrics:metrics,disabled:selectedTrack==nil){deleteKey()}
                    ModernStudioIcon(icon:"point.topleft.down.curvedto.point.bottomright.up",label:"Motion path",id:"advanced-animation-motion-open",metrics:metrics,disabled:target==nil || animation==nil){beginMotion()}
                    ModernStudioIcon(icon:"waveform.path",label:"Physics motion",id:"advanced-animation-physics-open",metrics:metrics,disabled:target==nil || animation==nil){beginPhysics()}
                    ModernStudioIcon(icon:"film",label:"Frame clips",id:"advanced-animation-clips-open",metrics:metrics,disabled:animation==nil){clipFrameId=engine.document.activeFrameId;clipStart=timeMs;clipDuration=max(40,min(1000,duration-timeMs));clipEditor=true;playing=false}
                    Spacer(minLength:0)
                    Text("\(scene?.tracks.count ?? 0) tracks").font(.caption)
                }
                Slider(value:Binding(get:{Double(timeMs)},set:{value in playing=false;seek(Int(value))}),in:0...Double(max(1,duration)),step:1).tint(ModernStudioTheme.accent).accessibilityIdentifier("advanced-animation-playhead")
                ScrollView(.vertical,showsIndicators:true){VStack(spacing:4){
                    if let scene{
                        TimelineScale(duration:scene.durationMs,timeMs:timeMs).frame(height:23)
                        ForEach(scene.tracks){track in
                            HStack(spacing:5){
                                Text(trackName(track)).font(.system(size:metrics.font(15,floor:10))).frame(width:max(76,metrics.x(160)),alignment:.leading).lineLimit(1)
                                TimelineTrackStrip(track:track,duration:scene.durationMs,timeMs:timeMs,onSeek:{newTime in selectTrack(track);seek(newTime)}).frame(height:max(26,metrics.x(34))).modifier(ModernStudioPlate(selected:track.id==selectedTrack?.id,radius:5))
                            }.accessibilityIdentifier("advanced-animation-track-"+track.id)
                        }
                        if scene.tracks.isEmpty{Text("Select a layer or object, choose a property, then add real keyframes.").font(.caption).foregroundStyle(ModernStudioTheme.secondary)}
                        ForEach(scene.motionPaths){path in Text("Motion path · \(path.segments.count) segments · \(timecode(path.startMs))–\(timecode(path.endMs))").font(.caption).foregroundStyle(ModernStudioTheme.highlight).accessibilityIdentifier("advanced-animation-motion-"+path.id)}
                    }
                }}
            }
        }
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
            ModernStudioValue(title:"Opacity",value:Binding(get:{animation?.onionOpacity ?? 0.4},set:{value in setOnion(opacity:value)}),range:0...1,step:0.01,metrics:metrics,id:"advanced-animation-onion-opacity",scale:100)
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
            ModernStudioMenu(title:"",values:AdvancedAnimationEasing.ids,selection:easing,label:pretty,metrics:metrics,id:"advanced-animation-easing"){easing=$0}
            EasingCurvePreview(easing:easing).frame(height:max(45,metrics.x(75))).modifier(ModernStudioPlate(radius:8))
        }
    }
    private var propertyPanel:some View{
        ModernStudioSection(title:"Transform (Selected)",icon:"scope",metrics:metrics){
            Text(target?.name ?? "Select an actual layer or object").font(.caption).foregroundStyle(ModernStudioTheme.secondary)
            ModernStudioMenu(title:"Property",values:AdvancedAnimationChannel.allCases,selection:channel,label:{pretty($0.rawValue)},metrics:metrics,id:"advanced-animation-channel"){channel=$0;syncKeyValue()}
            let scale=channel == .translationX ? Double(engine.document.width):channel == .translationY ? Double(engine.document.height):channel == .scaleX || channel == .scaleY || channel == .opacity ? 100:1
            let suffix=channel == .translationX || channel == .translationY ? "px":channel == .rotation ? "°":"%"
            HStack{Text("Value").font(.caption);TextField("Value",value:Binding(get:{keyValue*scale},set:{value in if value.isFinite{keyValue=value/scale}}),format:.number.precision(.fractionLength(0...3)).grouping(.never)).keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing).accessibilityIdentifier("advanced-animation-key-value");Text(suffix)}.padding(6).modifier(ModernStudioPlate(radius:8))
            Text("At \(timecode(timeMs)) · normalized motion on this drawing").font(.caption2).foregroundStyle(ModernStudioTheme.secondary)
            ModernStudioButton(title:"Add / Update Keyframe",icon:"plus.diamond",metrics:metrics,selected:true,id:"advanced-animation-key-apply",disabled:target==nil || animation==nil){putKey()}
        }
    }
    private var sceneOverlay:some View{
        ModernAnimationOverlay(title:editingScene ? "Edit Scene":"Add Scene",metrics:metrics,onClose:{addingScene=false;editingScene=false}){
            TextField("Scene name",text:$sceneName).textFieldStyle(.roundedBorder).focused($sceneNameFocused).submitLabel(.done).onSubmit{sceneNameFocused=false}.accessibilityIdentifier("advanced-animation-scene-name")
            integerField("Duration (ms)",$sceneDuration,id:"advanced-animation-scene-duration")
            Text("The scene contains the actual active drawing frame. Additional frame clips can be added in the timeline.").font(.caption).foregroundStyle(ModernStudioTheme.secondary)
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
            Text("Positions are relative to the selected canvas dimension (−3…3). Velocity uses dimensions/sec (−6…6).").font(.caption2).foregroundStyle(ModernStudioTheme.secondary)
            HStack{integerField("From ms",$physicsStart,id:"advanced-animation-physics-start-time");integerField("To ms",$physicsEnd,id:"advanced-animation-physics-end-time")}
            HStack{numberField("Start",$physicsSettings.startValue,id:"advanced-animation-physics-start");numberField(physicsSettings.kind=="gravity-bounce" ? "Floor":"Equilibrium",$physicsSettings.destination,id:"advanced-animation-physics-destination")}
            numberField("Initial velocity",$physicsSettings.initialVelocity,id:"advanced-animation-physics-velocity")
            if physicsSettings.kind=="gravity-bounce"{
                Text("Gravity along the positive axis, 0.01–20 dimensions/s². Bounce restitution 0–0.95.").font(.caption2).foregroundStyle(ModernStudioTheme.secondary)
                HStack{numberField("Gravity",$physicsSettings.gravity,id:"advanced-animation-physics-gravity");numberField("Restitution",$physicsSettings.restitution,id:"advanced-animation-physics-restitution")}
            }else{
                Text("Spring frequency 0.1–6 Hz; damping ratio 0–3.").font(.caption2).foregroundStyle(ModernStudioTheme.secondary)
                HStack{numberField("Frequency Hz",$physicsSettings.frequencyHz,id:"advanced-animation-physics-frequency");numberField("Damping ratio",$physicsSettings.dampingRatio,id:"advanced-animation-physics-damping")}
            }
            ModernStudioMenu(title:"Initial sample rate",values:AdvancedAnimationState.allowedFps,selection:physicsSettings.sampleHz,label:{"\($0) Hz"},metrics:metrics,id:"advanced-animation-physics-rate"){physicsSettings.sampleHz=$0}
            ModernStudioToggle(title:"Replace existing translation keys only in this interval",value:$physicsReplace,id:"advanced-animation-physics-replace")
            if physicsReplace{Text("Explicit replacement is enabled for the selected axis and time interval. Other keys and tracks stay intact.").font(.caption2).foregroundStyle(ModernStudioTheme.highlight)}
            if let preview=physicsCurrentPreview{
                PhysicsTrackPlot(keys:preview.keys).frame(height:max(64,metrics.x(100))).modifier(ModernStudioPlate(radius:9))
                Text("\(preview.keys.count) editable keys").font(.caption.weight(.semibold)).accessibilityIdentifier("advanced-animation-physics-key-count")
                if let first=preview.keys.first,let last=preview.keys.last{Text(String(format:"%.3f → %.3f · %d–%d ms",first.value,last.value,first.timeMs,last.timeMs)).font(.caption2).foregroundStyle(ModernStudioTheme.secondary)}
            }
            if !physicsError.isEmpty{Text(physicsError).font(.caption2).foregroundStyle(ModernStudioTheme.highlight).accessibilityIdentifier("advanced-animation-physics-error")}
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
            ModernStudioMenu(title:"Path easing",values:AdvancedAnimationEasing.ids,selection:easing,label:pretty,metrics:metrics,id:"advanced-animation-motion-easing"){easing=$0}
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
    private func putKey(){guard let target,let scene,let animation,keyValue.isFinite else{toast("Select a target and enter a valid value");return};guard let next=animation.upsertingKeyframe(sceneId:scene.id,targetId:target.id,targetKind:target.kind,channel:channel.rawValue,timeMs:timeMs,value:keyValue,easing:easing)else{toast("Keyframe value or time exceeds supported limits");return};commit(next);toast("Actual keyframe saved in scene")}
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
            editingMotionId=path.id;motionSegments=path.segments;motionStart=path.startMs;motionEnd=path.endMs;easing=path.easing
        }else{
            editingMotionId=nil;motionStart=0;motionEnd=scene.durationMs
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
        let path=AdvancedMotionPath(id:editingMotionId ?? UUID().uuidString.lowercased(),targetId:target.id,targetKind:target.kind,startMs:motionStart,endMs:motionEnd,easing:easing,segments:motionSegments)
        if let next=animation.settingMotionPath(sceneId:scene.id,path:path){commit(next);motionEditor=false}else{toast("Set valid connected nonzero segments and scene duration")}
    }
    private func setOnion(previous:Int?=nil,next:Int?=nil,opacity:Double?=nil){guard let animation,let updated=animation.settingOnion(previous:previous ?? animation.onionPrevious,next:next ?? animation.onionNext,opacity:opacity ?? animation.onionOpacity)else{return};commit(updated)}
    private func reorderScene(_ id:String,delta:Int){guard let animation,let index=animation.scenes.firstIndex(where:{$0.id==id}),let next=animation.reorderingScene(id,index:index+delta)else{return};commit(next)}
    private func commit(_ next:AdvancedAnimationState){let currentTime=next.activeSceneId==animation?.activeSceneId ? min(timeMs,next.activeScene?.durationMs ?? 0):next.playheadMs;let value=next.seeking(currentTime) ?? next;if !engine.setAdvancedAnimationState(value){toast(engine.lastError ?? "Animation edit could not be applied")}}
    private func seek(_ value:Int){timeMs=max(0,min(duration,value));syncKeyValue()}
    private func syncTarget(){if let target,targets.contains(target){return};target=targets.first;syncKeyValue()}
    private func syncKeyValue(){keyValue=selectedTrack?.valueAt(timeMs) ?? channel.neutral}
    private func selectTrack(_ track:AdvancedAnimationTrack){target=targets.first{$0.id==track.targetId && $0.kind==track.targetKind};channel=AdvancedAnimationChannel(rawValue:track.channel) ?? .translationX;easing=track.keyframes.first(where:{$0.timeMs==timeMs})?.easing ?? easing;syncKeyValue()}
    private func playbackLoop()async{guard playing else{return};let initial=timeMs,start=Date();while !Task.isCancelled && playing{let elapsed=Int(Date().timeIntervalSince(start)*1000);timeMs=min(duration,initial+max(0,elapsed));if timeMs>=duration{playing=false;break};try? await Task.sleep(nanoseconds:UInt64(1_000_000_000/max(1,min(24,fps))))};if !Task.isCancelled{syncKeyValue()}}
    private func enqueuePreview(_ value:AnimationPreviewRequest?){
        pendingPreview=value
        guard value != nil else{preview=nil;return}
        guard previewWorker==nil else{return}
        previewWorker=Task{@MainActor in await renderPendingPreviews()}
    }
    private func renderPendingPreviews()async{
        defer{previewWorker=nil}
        while !Task.isCancelled,let next=pendingPreview{
            pendingPreview=nil
            if !playing{try? await Task.sleep(nanoseconds:50_000_000);if pendingPreview != nil{continue}}
            do{
                let data=try await Task.detached(priority:.userInitiated){
                    let frame=try DrawingStudioRenderer.renderAdvancedAnimation(document:next.document,state:next.animation,sceneId:next.sceneId,timeMs:next.timeMs,maximumSide:640,onion:next.onion)
                    guard let bytes=frame.pngData()else{throw CocoaError(.fileWriteUnknown)};return bytes
                }.value
                guard !Task.isCancelled else{return}
                // Only the active document/scene may display a result. During
                // playback a completed older sample is honest, its exact time
                // remains labelled, and a single coalesced worker catches up.
                guard let current=request,current.document==next.document,current.sceneId==next.sceneId else{continue}
                if playing || current==next{preview=UIImage(data:data);previewFailed=preview==nil;renderedFrameMs=next.timeMs}
            }catch{guard !Task.isCancelled else{return};if request==next{preview=nil;previewFailed=true}}
        }
    }
    private func objectName(_ item:DrawingObject)->String{if item.kind=="text"{return String(item.text.prefix(40))};if let label=item.advancedVectorStyle?.shapeLabel{return label};return DrawingCatalog.find(item.toolId)?.name ?? item.kind.capitalized}
    private func objectIcon(_ item:DrawingObject)->String{switch item.kind{case "image":return "photo";case "text":return "textformat";case "path":return "point.topleft.down.curvedto.point.bottomright.up";default:return "paintbrush"}}
    private func trackName(_ track:AdvancedAnimationTrack)->String{(targets.first{$0.id==track.targetId}?.name ?? "Object")+" · "+pretty(track.channel)}
    private func timecode(_ value:Int)->String{String(format:"%02d:%02d.%02d",value/60000,(value/1000)%60,(value%1000)/10)}
    private func pretty(_ value:String)->String{value.replacingOccurrences(of:"-",with:" ").capitalized}
    private func integerField(_ label:String,_ value:Binding<Int>,id:String)->some View{HStack{Text(label).font(.caption);TextField(label,value:value,format:.number.grouping(.never)).keyboardType(.numberPad).multilineTextAlignment(.trailing).accessibilityIdentifier(id)}.padding(6).modifier(ModernStudioPlate(radius:8))}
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
    let document:DrawingDocument,id:String
    @State private var preview:UIImage?
    var body:some View{ZStack{ModernStudioTheme.background;if let preview{Image(uiImage:preview).resizable().scaledToFit()}}.clipShape(RoundedRectangle(cornerRadius:6)).task(id:document){let doc=document,frame=id;let data=try? await Task.detached(priority:.utility){try DrawingStudioRenderer.framePreviewData(document:doc,frameId:frame,maximumSide:240)}.value;guard !Task.isCancelled else{return};preview=data.flatMap{UIImage(data:$0)}}.accessibilityHidden(true)}
}
private struct TimelineScale:View{
    let duration:Int,timeMs:Int
    var body:some View{Canvas{context,size in
        let count=max(1,min(8,duration/1000));var path=Path()
        for i in 0...count{let x=CGFloat(i)*size.width/CGFloat(count),time=Double(i*duration)/Double(count*1000);path.move(to:CGPoint(x:x,y:0));path.addLine(to:CGPoint(x:x,y:size.height));context.draw(Text(String(format:"%.1fs",time)).font(.system(size:9)).foregroundStyle(ModernStudioTheme.secondary),at:CGPoint(x:min(size.width-15,max(15,x)),y:9))};context.stroke(path,with:.color(ModernStudioTheme.border),lineWidth:0.6)
        let x=CGFloat(timeMs)*size.width/CGFloat(max(1,duration));var cursor=Path();cursor.move(to:CGPoint(x:x,y:0));cursor.addLine(to:CGPoint(x:x,y:size.height));context.stroke(cursor,with:.color(ModernStudioTheme.highlight),lineWidth:1.2)
    }.accessibilityHidden(true)}
}
private struct TimelineTrackStrip:View{
    let track:AdvancedAnimationTrack,duration:Int,timeMs:Int,onSeek:(Int)->Void
    var body:some View{GeometryReader{geometry in Canvas{context,size in
        let d=Double(max(1,duration));let color=ModernStudioTheme.accent.opacity(0.5)
        if let a=track.keyframes.first,let b=track.keyframes.last{let x1=CGFloat(Double(a.timeMs)/d)*size.width,x2=CGFloat(Double(b.timeMs)/d)*size.width;context.fill(Path(roundedRect:CGRect(x:x1,y:4,width:max(3,x2-x1),height:max(1,size.height-8)),cornerRadius:3),with:.color(color))}
        for key in track.keyframes{let x=CGFloat(Double(key.timeMs)/d)*size.width,p=CGPoint(x:x,y:size.height/2),r:CGFloat=4;var diamond=Path();diamond.move(to:CGPoint(x:p.x,y:p.y-r));diamond.addLine(to:CGPoint(x:p.x+r,y:p.y));diamond.addLine(to:CGPoint(x:p.x,y:p.y+r));diamond.addLine(to:CGPoint(x:p.x-r,y:p.y));diamond.closeSubpath();context.fill(diamond,with:.color(ModernStudioTheme.highlight))}
        let cursor=CGFloat(Double(timeMs)/d)*size.width;var line=Path();line.move(to:CGPoint(x:cursor,y:0));line.addLine(to:CGPoint(x:cursor,y:size.height));context.stroke(line,with:.color(ModernStudioTheme.highlight),lineWidth:1)
    }.contentShape(Rectangle()).gesture(DragGesture(minimumDistance:0).onChanged{value in guard geometry.size.width>0 else{return};let raw=Int((min(1,max(0,value.location.x/geometry.size.width))*CGFloat(duration)).rounded());onSeek(raw)})}.accessibilityLabel("Keyframe track with \(track.keyframes.count) keys")}
}
private struct EasingCurvePreview:View{
    let easing:String
    var body:some View{Canvas{context,size in let margin:CGFloat=7,w=max(1,size.width-2*margin),h=max(1,size.height-2*margin);var p=Path();for i in 0...40{let t=Double(i)/40,v=AdvancedAnimationEasing.value(easing,fraction:t) ?? t;let point=CGPoint(x:margin+w*CGFloat(t),y:margin+h*CGFloat(1-v));if i==0{p.move(to:point)}else{p.addLine(to:point)}};context.stroke(p,with:.color(ModernStudioTheme.highlight),style:StrokeStyle(lineWidth:2,lineCap:.round))}.accessibilityHidden(true)}
}

/// Display the exact cubic controls currently being edited, rather than a stock easing illustration.
private struct MotionPathPlot:View{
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
            context.stroke(path,with:.color(i==index ? ModernStudioTheme.highlight:ModernStudioTheme.secondary),lineWidth:i==index ? 2.4:1.2)
            if i==index{
                var controls=Path();controls.move(to:point(segment.start));controls.addLine(to:point(segment.control1));controls.move(to:point(segment.end));controls.addLine(to:point(segment.control2))
                context.stroke(controls,with:.color(ModernStudioTheme.secondary),style:StrokeStyle(lineWidth:1,dash:[3,3]))
                for p in [segment.start,segment.control1,segment.control2,segment.end]{let c=point(p);context.fill(Path(ellipseIn:CGRect(x:c.x-3,y:c.y-3,width:6,height:6)),with:.color(ModernStudioTheme.highlight))}
            }
        }
    }.accessibilityHidden(true)}
}

/// Plot actual editable baked keys, not a fabricated easing illustration.
private struct PhysicsTrackPlot:View{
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
        context.stroke(line,with:.color(ModernStudioTheme.highlight),style:StrokeStyle(lineWidth:2,lineCap:.round,lineJoin:.round))
    }.accessibilityLabel("Preview of \(keys.count) actual editable physics keys")}
}

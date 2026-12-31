import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

private enum PresetStudioTab:String,CaseIterable,Identifiable{
    case mine,brush,vector,sets,effects,layouts
    var id:String{rawValue}
    var title:String{switch self{case .mine:return "My Presets";case .brush:return "Brush Presets";case .vector:return "Vector Presets";case .sets:return "Tool Sets";case .effects:return "Effect Presets";case .layouts:return "Workspace Layouts"}}
    var icon:String{switch self{case .mine:return "paintpalette";case .brush:return "paintbrush";case .vector:return "point.topleft.down.curvedto.point.bottomright.up";case .sets:return "square.grid.2x2";case .effects:return "sparkles";case .layouts:return "rectangle.split.2x2"}}
}
private enum PresetEditorTab:String,CaseIterable,Identifiable{
    case settings,dynamics,shape,texture,advanced
    var id:String{rawValue}
    var title:String{self == .settings ? "Tool Settings":rawValue.capitalized}
}
private enum StoredPresetKind:String,Hashable,Sendable{case brush,vector,effect,toolSet,layout}
private struct PresetCard:Identifiable,Equatable{
    let id:String,name:String,subtitle:String,kind:StoredPresetKind
}
private enum PaperPresetRecord:Equatable{
    case brush(AdvancedBrushProfile),vector(AdvancedVectorPreset),effect(AdvancedEffectPreset),toolSet(AdvancedToolSet),layout(AdvancedLayoutPreset)
}
private struct PaperPresetDeleteRequest:Equatable{
    let id=UUID();let owner:UUID;let item:PresetCard;let record:PaperPresetRecord
}
private struct PresetPortableFile:FileDocument{
    static var readableContentTypes:[UTType]{[.json]}
    let data:Data
    init(data:Data){self.data=data}
    init(configuration:ReadConfiguration)throws{guard let bytes=configuration.file.regularFileContents,bytes.count<=4*1024*1024 else{throw CocoaError(.fileReadCorruptFile)};data=bytes}
    func fileWrapper(configuration:WriteConfiguration)throws->FileWrapper{FileWrapper(regularFileWithContents:data)}
}

/// Reference 18: actual local brush, vector, effect, tool-set and workspace
/// presets. Data is persisted in the drawing, and portable packs can be shared.
/// No fabricated sync, tags, timestamps, connected cloud or preset counts.
@MainActor
struct AdvancedPresetsWorkspace:View{
    var modern=ModernStudioAppearance()
    @Binding var engine:DrawingEngine
    @Environment(\.advancedLayoutVisibility) private var layout
    let metrics:AdvancedMetrics
    let onPageChange:(AdvancedDrawingPage)->Void
    let onSave:()->Void
    let onClose:()->Void
    let onPaperMore:()->Void
    let paperZoom:Double
    let paperFullTools:Bool
    @Environment(\.grapseePaperEnabled) private var paper
    @Environment(\.paperPreviewExitGate) private var previewExitGate
    @Environment(\.colorScheme) private var scheme
    @State private var paperSearch=false
    @State private var paperMore=false
    @State private var paperPreviewReceipts:[String:PaperBrushRenderReceipt]=[:]
    @State private var paperSession:PaperBrushPresetDraft?
    @State private var paperSelectedRecord:PaperPresetRecord?
    @State private var paperEmptyOwner=UUID()
    @State private var paperExitOwner=UUID()
    @State private var paperViewActive=false
    @State private var paperCreationOwner:UUID?
    @State private var paperCreationColour=false
    @State private var paperCreationTarget:PaperPresetRecord?
    @State private var paperCreationBase:DrawingDocument?
    @State private var paperCreationSelection:Set<String>?
    @State private var paperDeleteRequest:PaperPresetDeleteRequest?
    @State private var paperPendingSave:PaperBrushPresetDraft?
    private var paperEditing:Bool{paper && !paperFullTools}
    private var paperOwner:UUID{paperSession?.incarnation ?? paperEmptyOwner}
    private var paperOriginal:AdvancedBrushProfile?{paperSession?.saved}
    private var paperSourceID:String{paperSession?.values.source.id ?? ""}
    private var paperIncludeColour:Bool{paperSession?.values.includeColour ?? false}
    private var paperModalOpen:Bool{creating || duplicating || creatingCollection || removing || importFormatOpen || exportFormatOpen || tagEditingId != nil || showDeviceLibrary || importing || exporting || shareFile != nil}
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    @State private var tab:PresetStudioTab = .mine
    @State private var editorTab:PresetEditorTab = .settings
    @State private var selected:PresetCard?
    @State private var search=""
    @State private var category="All Presets"
    @State private var collectionFilter:Set<String>?
    @State private var collectionId:String?
    @State private var activeTag:String?
    @State private var tagEditingId:String?
    @State private var paperTagOwner:UUID?
    @State private var paperTagRecord:PaperPresetRecord?
    @State private var tagDraft:[String]=[]
    @State private var tagInput=""
    @FocusState private var tagInputFocused:Bool
    @State private var importFormatOpen=false
    @State private var exportFormatOpen=false
    @State private var exportForShare=false
    @State private var shareFile:PresetShareFile?
    @State private var shareDirectory:URL?
    @State private var showDeviceLibrary=false
    @State private var grid=true
    @State private var onlyFavorites=false
    @State private var previewMode="stroke"
    @State private var nameInput=""
    @State private var creating=false
    @State private var duplicating=false
    @State private var removing=false
    @State private var selectedTools:Set<String>=[]
    @State private var selectedBrushes:Set<String>=[]
    @State private var creatingCollection=false
    @State private var layoutRoute="brush-library"
    @State private var showLeft=true
    @State private var showRight=true
    @State private var showBottom=true
    @State private var showGuides=true
    @State private var importing=false
    @State private var exporting=false
    @State private var importBrushes=true
    @State private var portableFile:PresetPortableFile?
    @State private var message=""
    @FocusState private var nameFocused:Bool
    private var brushState:AdvancedBrushState{engine.advancedBrushState}
    private var state:AdvancedToolPresetState{engine.document.advancedToolPresetState ?? AdvancedToolPresetState()}
    private var profile:AdvancedBrushProfile{
        if paperEditing,let draft=paperSession{return paperPreviewProfile(draft.saved)}
        return brushState.selectedProfile
    }
    private var records:[PresetCard]{
        let brushes=(tab == .mine ? brushState.custom+brushState.imported:brushState.allProfiles).map{PresetCard(id:$0.id,name:$0.name,subtitle:$0.category,kind:.brush)}
        let vectors=state.vectorPresets.map{PresetCard(id:$0.id,name:$0.name,subtitle:"Vector · Geometry",kind:.vector)}
        let effects=state.effectPresets.map{PresetCard(id:$0.id,name:$0.name,subtitle:"Effect · Adjustment stack",kind:.effect)}
        let sets=state.toolSets.map{PresetCard(id:$0.id,name:$0.name,subtitle:"\($0.toolIds.count) tools",kind:.toolSet)}
        let layouts=state.layoutPresets.map{PresetCard(id:$0.id,name:$0.name,subtitle:"Workspace · "+$0.layout.routeId,kind:.layout)}
        switch tab{case .mine:return brushes+vectors+effects+sets+layouts;case .brush:return brushes;case .vector:return vectors;case .effects:return effects;case .sets:return sets;case .layouts:return layouts}
    }
    private var availableTags:[String]{
        var labels:[String]=[]
        for record in records{for label in engine.advancedToolPresetTags(record.id) where !labels.contains(where:{$0.compare(label,options:.caseInsensitive) == .orderedSame}){labels.append(label)}}
        return labels.sorted{$0.localizedCaseInsensitiveCompare($1) == .orderedAscending}
    }
    private var filtered:[PresetCard]{
        let searchMatches=search.isEmpty ? Set<String>():engine.advancedToolPresetIdsMatchingTag(search)
        return records.filter{item in
            let matchesTag=activeTag.map{tag in engine.advancedToolPresetTags(item.id).contains(where:{$0.compare(tag,options:.caseInsensitive) == .orderedSame})} ?? true
            let matchesSearch=search.isEmpty || searchMatches.contains(item.id) || item.name.localizedCaseInsensitiveContains(search) || item.subtitle.localizedCaseInsensitiveContains(search)
            return (collectionFilter?.contains(item.id) ?? true) && matchesTag && matchesSearch && (category=="All Presets" || item.subtitle==category || item.kind.rawValue==category) && (!onlyFavorites || engine.isAdvancedToolPresetFavorite(item.id))
        }
    }
    var body:some View{
        ZStack{
            if paper && !paperFullTools{paperPresetPage.accessibilityHidden(showDeviceLibrary).allowsHitTesting(!showDeviceLibrary)}else{
            VStack(spacing:metrics.gap){hero;tabs;HStack(spacing:metrics.gap){if layout.left{library.frame(width:metrics.x(515))};editor.frame(maxWidth:.infinity);if layout.right{details.frame(width:metrics.x(330))}}.frame(maxHeight:.infinity);if layout.bottom{footer}}
                .background(modern.background).foregroundStyle(modern.ink)
                .accessibilityHidden(showDeviceLibrary).allowsHitTesting(!showDeviceLibrary)
            }
            if showDeviceLibrary{
                StudioDevicePresetPanel(engine:$engine,metrics:metrics,onClose:{showDeviceLibrary=false},onApplied:{ensureSelection()})
            }
            if creating || duplicating || creatingCollection{creationOverlay}
            if removing{removeOverlay}
            if importFormatOpen{importFormatOverlay}
            if exportFormatOpen{exportFormatOverlay}
            if tagEditingId != nil{tagEditorOverlay}
            if !message.isEmpty{VStack{Spacer();Text(message).font(.caption).padding(9).modifier(ModernStudioPlate(radius:10)).padding(8).accessibilityIdentifier("advanced-presets-feedback")}.allowsHitTesting(false)}
        }.onAppear{
            paperViewActive=true;paperExitOwner=UUID();paperEmptyOwner=UUID()
            if let draft=paperSession{paperSession=draft.reowning()}
            if paper{previewExitGate?.register(owner:paperExitOwner,proposal:paperExitDecision)}
            if paperEditing{paperEnsureSelection()}else{ensureSelection()}
        }.onDisappear{
            paperViewActive=false;previewExitGate?.unregister(owner:paperExitOwner)
            paperEmptyOwner=UUID()
            if paperEditing{cancelCreation();cancelTags();removing=false;paperDeleteRequest=nil}
        }
            .onChange(of:tab){_ in if paperEditing{paperEnsureSelection()}else{ensureSelection()}}
            .onChange(of:paperFullTools){value in
                if paper{
                    paperEmptyOwner=UUID();if let draft=paperSession{paperSession=draft.reowning()}
                    previewExitGate?.register(owner:paperExitOwner,proposal:paperExitDecision)
                }
                if !value{paperEnsureSelection(reset:true)}
            }
            .onChange(of:brushState.custom){_ in if paper && !paperFullTools{paperEnsureSelection()}}
            .onChange(of:brushState.imported){_ in if paper && !paperFullTools{paperEnsureSelection()}}
            .fileExporter(isPresented:$exporting,document:portableFile,contentType:.json,defaultFilename:importBrushes ? "Grapsee-Brush-Pack":"Grapsee-Tool-Presets"){result in if case .success = result{toast("Portable preset pack exported")};portableFile=nil}
            .fileImporter(isPresented:$importing,allowedContentTypes:[.json]){importPack($0)}
            .sheet(item:$shareFile,onDismiss:{if let shareDirectory{try? FileManager.default.removeItem(at:shareDirectory)};shareDirectory=nil}){file in PresetShareSheet(url:file.url)}
    }
    private var paperPresetPage:some View{
        let owner=paperOwner
        return PaperAdvancedColumns(engine:$engine,page:.presets,onPage:onPageChange,onClose:onClose,onMore:onPaperMore,showLeft:layout.left,showRight:layout.right,center:{
            PaperModernZoom(value:paperZoom){paperPresetGallery}
        },inspector:{
            ScrollView(.vertical,showsIndicators:false){
                VStack(alignment:.leading,spacing:0){
                    if let selected{
                        let record=paperRecord(selected)
                        HStack{
                            PaperCopy(value:selected.name,size:16.5,bold:true,color:p.text).lineLimit(2)
                            Spacer(minLength:2)
                            Button{paperTargetAction(selected,record:record,owner:owner,needsDiscard:false){toggleFavorite(selected.id)}}label:{
                                let favorite=engine.isAdvancedToolPresetFavorite(selected.id)
                                GrapseePaperIcon(name:"Star",size:19,color:favorite ? p.action:p.text,fill:favorite ? p.action:nil)
                                    .frame(width:44,height:44).contentShape(Rectangle())
                            }.accessibilityLabel("Favorite preset").accessibilityIdentifier("advanced-preset-favorite-"+selected.id)
                                .accessibilityAddTraits(engine.isAdvancedToolPresetFavorite(selected.id) ? .isSelected:[])
                        }
                        if selected.kind == .brush,let original=paperOriginal{
                            paperBrushPresetControls(original)
                        }else{
                            PaperCopy(value:selected.subtitle,size:13,color:p.secondary)
                            PaperAdvancedPrimary(title:"Use preset",id:"advanced-preset-apply"){paperApply(owner:owner)}
                        }
                    }else{
                        PaperCopy(value:"No preset selected",size:15,bold:true,color:p.text)
                        PaperCopy(value:"Save a preset from your actual brush or workspace settings.",size:13,color:p.secondary)
                        PaperAdvancedPrimary(title:"Create preset",id:"advanced-preset-new-editor"){paperRequest(owner:owner){beginCreateNow()}}
                    }
                    DisclosureGroup(isExpanded:Binding(get:{paperMore},set:{value in
                        guard paperAccepts(owner) else{return}
                        if value{paperRequest(owner:owner){paperMore=true}}else{paperMore=false}
                    })){
                        tabs;library.frame(minHeight:280);editor.frame(minHeight:260);details.frame(minHeight:280)
                        if layout.bottom{footer}
                    }label:{PaperCopy(value:"More preset tools",size:13,bold:true,color:p.secondary).frame(minHeight:44)}
                    .accessibilityIdentifier("paper-preset-more")
                }.padding(.horizontal,18).padding(.vertical,15)
            }.accessibilityIdentifier("paper-preset-inspector")
        })
    }
    private var paperPresetGallery:some View{
        let owner=paperOwner
        return GeometryReader{geo in
            let tileWidth=geo.size.width<300 ? 1:2
            let available=Array(repeating:GridItem(.flexible(),spacing:9),count:tileWidth)
            VStack(alignment:.leading,spacing:0){
                HStack{
                    if paperSearch{
                        TextField("Search presets or tags",text:$search).font(GrapseePaperTypography.font(14))
                            .accessibilityIdentifier("advanced-presets-search")
                    }else{PaperCopy(value:"My presets",size:16,bold:true,color:p.text)}
                    Spacer(minLength:3)
                    Button{paperSearch.toggle();if !paperSearch{search=""}}label:{
                        GrapseePaperIcon(name:paperSearch ? "X":"Search",size:17,color:p.text).frame(width:44,height:44).contentShape(Rectangle())
                    }.accessibilityLabel(paperSearch ? "Close search":"Search presets").accessibilityIdentifier("paper-presets-search-toggle")
                }
                ScrollView(.vertical,showsIndicators:false){
                    LazyVGrid(columns:available,spacing:10){
                        ForEach(filtered){item in paperPresetCard(item)}
                    }
                    if filtered.isEmpty{
                        PaperCopy(value:"No matching saved presets.",size:13,color:p.secondary).padding(.vertical,14)
                        Button("Create preset"){paperRequest(owner:owner){beginCreateNow()}}.frame(minHeight:44).accessibilityIdentifier("paper-preset-create")
                    }
                }
            }.padding(.horizontal,12).padding(.vertical,5)
                .background(p.surface,in:RoundedRectangle(cornerRadius:5)).padding(.horizontal,14).padding(.vertical,12)
        }.accessibilityIdentifier("advanced-preset-library")
    }
    private func paperPresetCard(_ item:PresetCard)->some View{
        let owner=paperOwner,record=paperRecord(item)
        let storedProfile=item.kind == .brush ? brushState.allProfiles.first(where:{$0.id==item.id}):nil
        let sample=storedProfile.map{paperPreviewProfile($0)}
        let ink=(selected?.id==item.id && !paperIncludeColour ? nil:storedProfile?.presetColor) ?? engine.brush.color
        let sampleKey=sample.map{AdvancedBrushSample.signature(profile:$0,mode:"library",colour:ink,pixelWidth:380,pixelHeight:164)}
        let receipt=paperPreviewReceipts[item.id]
        let readiness:String
        if let sampleKey{readiness=receipt?.key==sampleKey ? (receipt?.status.rawValue ?? "Rendering"):"Rendering"}
        else{readiness="Saved "+item.kind.rawValue+" preset"}
        return HStack(spacing:0){
            Button{paperChoose(item,record:record,owner:owner)}label:{
                VStack(alignment:.leading,spacing:1){
                    if let sample{
                        AdvancedBrushSample(profile:sample,mode:"library",colour:ink,pixelWidth:380,pixelHeight:164,
                            paperReceipt:{paperPreviewReceipts[item.id]=$0}).frame(height:46)
                    }else{presetPreview(item).frame(height:46)}
                    PaperCopy(value:item.name,size:13,bold:true,color:p.text).lineLimit(2).minimumScaleFactor(0.8)
                }.padding(.leading,9).frame(maxWidth:.infinity,minHeight:80,alignment:.leading).contentShape(Rectangle())
            }.accessibilityIdentifier("advanced-preset-card-"+item.id)
                .accessibilityValue(readiness)
                .accessibilityAddTraits(selected?.id==item.id ? .isSelected:[])
            Menu{
                Button("Use preset"){paperUseTarget(item,record:record,owner:owner,saveAsNew:false)}
                Button(engine.isAdvancedToolPresetFavorite(item.id) ? "Remove favourite":"Add favourite"){paperTargetAction(item,record:record,owner:owner,needsDiscard:false){toggleFavorite(item.id)}}
                Button("Duplicate"){paperUseTarget(item,record:record,owner:owner,saveAsNew:true)}
                Button("Delete",role:.destructive){paperBeginDelete(item,record:record,owner:owner)}
            }label:{
                GrapseePaperIcon(name:"Ellipsis",size:16,color:p.text).frame(width:44,height:44).contentShape(Rectangle())
            }.accessibilityLabel("Preset options").accessibilityIdentifier("paper-preset-menu-"+item.id)
        }.frame(minHeight:96).background(selected?.id==item.id ? p.tint:p.fill,in:RoundedRectangle(cornerRadius:12))
    }
    private func paperBrushPresetControls(_ original:AdvancedBrushProfile)->some View{
        let owner=paperOwner,profiles=brushState.allProfiles
        return VStack(alignment:.leading,spacing:0){
            PaperAdvancedMenu(title:"Brush",items:profiles.map(\.id),selection:paperSourceID,
                label:{id in profiles.first(where:{$0.id==id})?.name ?? original.name},id:"paper-preset-brush",choose:{id in
                    guard let source=profiles.first(where:{$0.id==id}),brushState.allProfiles.first(where:{$0.id==id})==source else{return}
                    paperEdit(owner:owner){$0.source=source;$0.settings=source.settings}
                })
            PaperAdvancedSlider(title:"Size",value:paperValueBinding(owner:owner,\.settings.size,fallback:original.settings.size),range:0.5...512,step:0.5,scale:1,suffix:" px",id:"advanced-preset-slider-size")
            PaperAdvancedSlider(title:"Opacity",value:paperValueBinding(owner:owner,\.settings.opacity,fallback:original.settings.opacity),range:0...1,step:0.01,id:"advanced-preset-slider-opacity")
            PaperAdvancedToggle(title:"Include colour",value:paperValueBinding(owner:owner,\.includeColour,fallback:original.presetColor != nil),id:"paper-preset-include-colour")
            PaperAdvancedPrimary(title:"Use preset",id:"advanced-preset-apply"){paperApply(owner:owner)}
            if paperIncludeColour && original.presetColor==nil{PaperCopy(value:"This preset has no stored colour. Your current ink is retained.",size:11,color:p.secondary)}
            Button("Save as a new preset"){paperApply(owner:owner,saveAsNew:true)}.frame(minHeight:44).accessibilityIdentifier("paper-preset-save-as")
        }
    }
    private func paperRecord(_ item:PresetCard)->PaperPresetRecord?{
        switch item.kind{
        case .brush:return brushState.allProfiles.first{$0.id==item.id}.map(PaperPresetRecord.brush)
        case .vector:return state.vectorPresets.first{$0.id==item.id}.map(PaperPresetRecord.vector)
        case .effect:return state.effectPresets.first{$0.id==item.id}.map(PaperPresetRecord.effect)
        case .toolSet:return state.toolSets.first{$0.id==item.id}.map(PaperPresetRecord.toolSet)
        case .layout:return state.layoutPresets.first{$0.id==item.id}.map(PaperPresetRecord.layout)
        }
    }
    private func paperAccepts(_ owner:UUID)->Bool{
        paperEditing && paperViewActive && paperOwner==owner && !paperModalOpen && previewExitGate?.hasPending != true
    }
    private func paperEdit(owner:UUID,_ change:(inout PaperBrushPresetDraft.Values)->Void){
        guard paperAccepts(owner),var draft=paperSession,draft.edit(owner:owner,profiles:brushState.allProfiles,change) else{return}
        paperSession=draft
    }
    private func paperValueBinding<T>(owner:UUID,_ path:WritableKeyPath<PaperBrushPresetDraft.Values,T>,fallback:T)->Binding<T>{
        Binding(get:{paperSession?.incarnation==owner ? (paperSession?.values[keyPath:path] ?? fallback):fallback},set:{value in paperEdit(owner:owner){$0[keyPath:path]=value}})
    }
    private func paperExitDecision()->PaperPreviewExitDecision?{
        guard paperEditing,paperViewActive,let draft=paperSession,draft.dirty else{return nil}
        return .init(title:"Discard unapplied preset changes?",message:"Your temporary brush choices have not been applied or saved. Stay to continue editing, or discard them. Your saved preset and drawing are unchanged.",canApply:false,showsApply:false,apply:{false},discard:{
            guard paperEditing,paperViewActive,paperSession==draft else{return false}
            paperDiscardDraft(draft);return true
        })
    }
    private func paperDiscardDraft(_ draft:PaperBrushPresetDraft){
        if let next=draft.discarding(profiles:brushState.allProfiles),let item=records.first(where:{$0.kind == .brush && $0.id==next.saved.id}){
            selected=item;paperSelectedRecord = .brush(next.saved);paperSession=next
        }else{paperSelectNow(filtered.first)}
    }
    private func paperRequest(owner:UUID,_ action:@escaping()->Void){
        guard paperAccepts(owner) else{return}
        if paperSession?.dirty==true{
            guard let previewExitGate else{toast("Stay here or discard the unapplied preset changes first.");return}
            previewExitGate.request{guard paperEditing,paperViewActive,!paperModalOpen else{return};action()}
        }else{action()}
    }
    private func paperTargetAction(_ item:PresetCard,record:PaperPresetRecord?,owner:UUID,needsDiscard:Bool=true,_ action:@escaping()->Void){
        guard paperAccepts(owner),let record,paperRecord(item)==record else{if paperAccepts(owner){toast("The saved preset changed. Select it again.")};return}
        let perform={
            guard paperEditing,paperViewActive,paperRecord(item)==record else{toast("The saved preset changed. Select it again.");return}
            action()
        }
        if needsDiscard{paperRequest(owner:owner,perform)}else{perform()}
    }
    private func paperEnsureSelection(reset:Bool=false){
        // External store/history/filter updates may invalidate an old record,
        // but never silently erase a genuinely pending user draft.
        guard paperSession?.dirty != true else{return}
        if !reset,let selected,filtered.contains(where:{$0.id==selected.id}),paperRecord(selected)==paperSelectedRecord{
            if let draft=paperSession,draft.matchesSource(brushState.allProfiles)==false{paperSelectNow(selected)}
            return
        }
        paperSelectNow(filtered.first)
    }
    private func paperSelectNow(_ item:PresetCard?){
        paperEmptyOwner=UUID();paperSession=nil;paperSelectedRecord=nil;selected=nil
        guard let item,let record=paperRecord(item) else{return}
        selected=item;paperSelectedRecord=record
        if case .brush(let saved)=record{paperSession=PaperBrushPresetDraft(saved:saved,profiles:brushState.allProfiles)}
    }
    private func paperChoose(_ item:PresetCard,record:PaperPresetRecord?,owner:UUID){
        if paperAccepts(owner),selected==item,paperSelectedRecord==record,paperRecord(item)==record{return}
        paperTargetAction(item,record:record,owner:owner){paperSelectNow(item)}
    }
    private func paperUseTarget(_ item:PresetCard,record:PaperPresetRecord?,owner:UUID,saveAsNew:Bool){
        if paperAccepts(owner),selected==item,paperSelectedRecord==record,paperRecord(item)==record{
            if item.kind == .brush || !saveAsNew{paperApply(owner:owner,saveAsNew:saveAsNew)}else{paperDuplicateNonBrush(item,record:record)}
            return
        }
        paperTargetAction(item,record:record,owner:owner){
            paperSelectNow(item)
            if item.kind == .brush || !saveAsNew{paperApply(owner:paperOwner,saveAsNew:saveAsNew)}else{paperDuplicateNonBrush(item,record:record)}
        }
    }
    private func paperDuplicateNonBrush(_ item:PresetCard,record:PaperPresetRecord?){
        guard paperAccepts(paperOwner),let record,paperRecord(item)==record else{return}
        paperCaptureCreation(record:record);nameInput=item.name+" copy";duplicating=true
    }
    private func paperBeginDelete(_ item:PresetCard,record:PaperPresetRecord?,owner:UUID){
        paperTargetAction(item,record:record,owner:owner){
            guard let record,paperRecord(item)==record else{return}
            paperSelectNow(item)
            paperDeleteRequest=PaperPresetDeleteRequest(owner:paperOwner,item:item,record:record);removing=true
        }
    }
    private func paperApply(owner:UUID,saveAsNew:Bool=false){
        guard paperAccepts(owner),let selected,let record=paperSelectedRecord,paperRecord(selected)==record else{if paperAccepts(owner){toast("The preset changed. Select it again.")};return}
        if selected.kind != .brush{if !saveAsNew{applySelectedNow()};return}
        guard let draft=paperSession,draft.incarnation==owner,draft.matchesSaved(brushState.allProfiles),draft.matchesSource(brushState.allProfiles) else{toast("The saved preset or its source changed. Select it again.");return}
        if saveAsNew{
            paperPendingSave=draft;paperCaptureCreation(record:record)
            nameInput=draft.saved.name+" copy";creating=true;duplicating=false
        }else{
            var candidate=engine
            guard let accepted=draft.accepting(owner:owner,profiles:brushState.allProfiles),draft.apply(owner:owner,to:&candidate) else{toast(candidate.lastError ?? "Preset could not be applied");return}
            engine=candidate;paperSession=accepted;toast("Preset applied to the actual drawing tool")
        }
    }
    private func paperUpdateCustom(owner:UUID){
        guard paperAccepts(owner),let draft=paperSession,draft.saved.origin=="custom",draft.matchesSaved(brushState.allProfiles),draft.matchesSource(brushState.allProfiles) else{toast("The saved preset changed. Select it again.");return}
        var candidate=engine
        guard draft.apply(owner:owner,to:&candidate),candidate.saveAdvancedBrush(draft.saved.name,asNew:false,includeColor:draft.values.includeColour) else{toast(candidate.lastError ?? "Brush could not be saved");return}
        engine=candidate;paperSession=nil;paperSelectedRecord=nil
        if let item=records.first(where:{$0.kind == .brush && $0.id==draft.saved.id}){paperSelectNow(item)}else{paperEnsureSelection(reset:true)}
        toast("Custom brush updated")
    }
    private func paperPreviewProfile(_ saved:AdvancedBrushProfile)->AdvancedBrushProfile{
        guard selected?.id==saved.id,let draft=paperSession,draft.saved==saved else{return saved}
        var preview=saved;preview.settings=draft.values.settings;if draft.sourceOverride != nil{preview.baseToolId=draft.values.source.baseToolId};return preview
    }
    private var hero:some View{HStack(spacing:8){Image(systemName:"wand.and.stars").font(.system(size:metrics.font(45,floor:24))).foregroundStyle(modern.highlight);VStack(alignment:.leading,spacing:5){Text("Custom Tool Presets").font(.system(size:metrics.font(35,floor:22),weight:.semibold,design:.serif)).lineLimit(1);Text("Create, customise and organise drawing, brush, vector and effect presets.").font(.system(size:metrics.font(17,floor:11))).foregroundStyle(modern.secondary).lineLimit(2)};Spacer(minLength:1);ModernStudioIcon(icon:"externaldrive",label:"Library on this device",id:"advanced-presets-open-device-library",metrics:metrics){showDeviceLibrary=true};if !modern.enabled{Image("advanced_modern_presets_desk").resizable().scaledToFill().frame(width:metrics.x(610),height:max(62,metrics.x(105))).clipped().accessibilityHidden(true).allowsHitTesting(false)}}.padding(7).modifier(ModernStudioPlate(radius:14))}
    private func changeTab(_ item:PresetStudioTab,owner:UUID){
        let action={
            tab=item;category="All Presets";collectionId=nil;collectionFilter=nil;activeTag=nil;search=""
            if paperEditing{paperSelectNow(nil);paperEnsureSelection(reset:true)}else{selected=nil;ensureSelection()}
        }
        if paperEditing{paperRequest(owner:owner,action)}else{action()}
    }
    private func chooseCollection(_ set:AdvancedBrushCollection,owner:UUID){
        let action={
            if paperEditing,brushState.collections.first(where:{$0.id==set.id}) != set{toast("The preset collection changed.");return}
            tab = .brush;search="";category="All Presets";collectionId=set.id;collectionFilter=Set(set.brushIds)
            if paperEditing{paperSelectNow(nil);paperEnsureSelection(reset:true)}else{selected=nil;ensureSelection()}
        }
        if paperEditing{paperRequest(owner:owner,action)}else{action()}
    }
    private func newCollection(owner:UUID){
        let action={if paperEditing{paperCaptureCreation(record:nil)};nameInput="";selectedBrushes=[];creatingCollection=true}
        if paperEditing{paperRequest(owner:owner,action)}else{action()}
    }
    private func changeCategory(_ name:String,owner:UUID){
        let action={category=name;collectionId=nil;collectionFilter=nil;if paperEditing{paperEnsureSelection(reset:true)}else{ensureSelection()}}
        if paperEditing{paperRequest(owner:owner,action)}else{action()}
    }
    private var tabs:some View{let owner=paperOwner;return ScrollView(.horizontal,showsIndicators:false){HStack(spacing:5){ForEach(PresetStudioTab.allCases){item in ModernStudioButton(title:item.title,icon:item.icon,metrics:metrics,selected:tab==item,id:"advanced-presets-tab-"+item.rawValue){changeTab(item,owner:owner)}.frame(minWidth:max(90,metrics.x(192)))}}}.padding(5).modifier(ModernStudioPlate(radius:12))}
    private var library:some View{
        ModernStudioPanel(metrics:metrics,id:"advanced-preset-library",padding:9){VStack(alignment:.leading,spacing:5){HStack{Text("Preset Library (\(records.count))").font(.headline);Spacer();ModernStudioIcon(icon:"list.bullet",label:"List view",id:"advanced-presets-list",metrics:metrics,selected:!grid){grid=false};ModernStudioIcon(icon:"square.grid.2x2",label:"Grid view",id:"advanced-presets-grid",metrics:metrics,selected:grid){grid=true}};HStack{TextField("Search presets or tags",text:$search).textFieldStyle(.roundedBorder).accessibilityIdentifier("advanced-presets-search");ModernStudioIcon(icon:"star",label:"Favourites only",id:"advanced-presets-filter-favorite",metrics:metrics,selected:onlyFavorites){onlyFavorites.toggle()}};tagFilterMenu;ModernStudioRule();HStack(alignment:.top,spacing:6){categories.frame(width:max(92,metrics.x(185)));ScrollView(.vertical,showsIndicators:true){if grid{LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:6){ForEach(filtered){item in presetTile(item)}}}else{LazyVStack(spacing:4){ForEach(filtered){item in presetTile(item)}}};if filtered.isEmpty{Text("No matching saved presets. Create one from real current settings.").font(.caption).foregroundStyle(modern.secondary).padding(6)}}}.frame(maxHeight:.infinity)}}
    }
    private var categories:some View{let owner=paperOwner;return VStack(spacing:5){categoryButton("All Presets",count:records.count);ScrollView(.vertical,showsIndicators:false){VStack(spacing:4){ForEach(Array(Set(records.map(\.subtitle))).sorted(),id:\.self){name in categoryButton(name,count:records.filter{$0.subtitle==name}.count)};if tab == .brush || tab == .mine{ModernStudioRule();ForEach(brushState.collections){set in Button{chooseCollection(set,owner:owner)}label:{HStack{Image(systemName:"folder");Text(set.name).font(.caption).lineLimit(1);Spacer();Text("\(set.brushIds.count)").font(.caption2)}.padding(5).modifier(ModernStudioPlate(selected:collectionId==set.id,radius:7))}.accessibilityIdentifier("advanced-preset-brush-collection-"+set.id)}}}};ModernStudioButton(title:"New Collection",icon:"plus",metrics:metrics,id:"advanced-presets-collection"){newCollection(owner:owner)}}}
    private func categoryButton(_ name:String,count:Int)->some View{let owner=paperOwner;return Button{changeCategory(name,owner:owner)}label:{HStack{Image(systemName:"folder").foregroundStyle(modern.highlight);Text(name).font(.system(size:metrics.font(15,floor:10))).lineLimit(1).minimumScaleFactor(0.6);Spacer(minLength:2);Text("\(count)").font(.caption2)}.padding(6).modifier(ModernStudioPlate(selected:category==name,radius:8))}.accessibilityIdentifier("advanced-presets-category-"+name.lowercased().replacingOccurrences(of:" ",with:"-"))}
    private func presetTile(_ item:PresetCard)->some View{let owner=paperOwner,record=paperRecord(item);return VStack(alignment:.leading,spacing:3){Button{if paperEditing{paperChoose(item,record:record,owner:owner)}else{select(item)}}label:{VStack(alignment:.leading,spacing:4){presetPreview(item).frame(height:max(59,metrics.x(grid ? 96:63))).modifier(ModernStudioPlate(selected:selected?.id==item.id,radius:8));Text(item.name).font(.system(size:metrics.font(17,floor:11),weight:.semibold)).lineLimit(1).minimumScaleFactor(0.7);Text(item.subtitle).font(.caption2).lineLimit(1).minimumScaleFactor(0.64)}.padding(4).contentShape(Rectangle())}.accessibilityIdentifier("advanced-preset-card-"+item.id);Button{if paperEditing{paperTargetAction(item,record:record,owner:owner,needsDiscard:false){toggleFavorite(item.id)}}else{toggleFavorite(item.id)}}label:{Label(engine.isAdvancedToolPresetFavorite(item.id) ? "Favourited":"Favourite",systemImage:engine.isAdvancedToolPresetFavorite(item.id) ? "star.fill":"star").font(.caption2).foregroundStyle(modern.highlight)}.accessibilityLabel(engine.isAdvancedToolPresetFavorite(item.id) ? "Remove favourite":"Add favourite").accessibilityIdentifier("advanced-preset-favorite-"+item.id).accessibilityAddTraits(engine.isAdvancedToolPresetFavorite(item.id) ? .isSelected:[])}.padding(3).modifier(ModernStudioPlate(selected:selected?.id==item.id,radius:10))}
    @ViewBuilder private func presetPreview(_ item:PresetCard)->some View{
        switch item.kind{
        case .brush:if let brush=brushState.allProfiles.first(where:{$0.id==item.id}){ModernPresetBrushSample(profile:brush,mode:"library",color:engine.brush.color)}else{EmptyView()}
        case .vector:if let vector=state.vectorPresets.first(where:{$0.id==item.id}){VectorRegionPreview(region:vector.region,fill:vector.style.fillColor,stroke:vector.style.strokeColor)}else{EmptyView()}
        case .effect:if let effect=state.effectPresets.first(where:{$0.id==item.id}){PresetEffectSample(document:engine.document,stack:effect.stack)}else{EmptyView()}
        case .toolSet:if let set=state.toolSets.first(where:{$0.id==item.id}){VStack(spacing:4){Image(systemName:"square.grid.2x2").font(.system(size:25));Text("\(set.toolIds.count) actual tools").font(.caption2)}.foregroundStyle(modern.highlight)}
        case .layout:if let layout=state.layoutPresets.first(where:{$0.id==item.id}){LayoutPresetPreview(layout:layout.layout).padding(8)}
        }
    }
    private var editor:some View{
        let owner=paperOwner,record=selected.flatMap(paperRecord)
        return ModernStudioPanel(metrics:metrics,id:"advanced-preset-editor",padding:9){VStack(alignment:.leading,spacing:6){HStack{Image(systemName:selected?.kind == .brush ? "paintbrush":"square.grid.2x2").font(.system(size:metrics.font(34,floor:20))).foregroundStyle(modern.highlight);VStack(alignment:.leading,spacing:3){Text(selected?.name ?? "Create a Preset").font(.system(size:metrics.font(27,floor:17),weight:.semibold,design:.serif)).lineLimit(1);Text(selected?.subtitle ?? "Save real current settings").font(.caption).foregroundStyle(modern.secondary)};Spacer();if let selected{ModernStudioIcon(icon:engine.isAdvancedToolPresetFavorite(selected.id) ? "star.fill":"star",label:engine.isAdvancedToolPresetFavorite(selected.id) ? "Remove selected preset favourite":"Favourite selected preset",id:"advanced-preset-selected-favorite",metrics:metrics,selected:engine.isAdvancedToolPresetFavorite(selected.id)){if paperEditing{paperTargetAction(selected,record:record,owner:owner,needsDiscard:false){toggleFavorite(selected.id)}}else{toggleFavorite(selected.id)}}}};if selected?.kind == .brush{brushEditor}else{otherEditor}}}
    }
    private var brushEditor:some View{let owner=paperOwner;return VStack(spacing:6){ScrollView(.horizontal,showsIndicators:false){HStack(spacing:3){ForEach(PresetEditorTab.allCases){item in ModernStudioButton(title:item.title,metrics:metrics,selected:editorTab==item,id:"advanced-preset-editor-tab-"+item.rawValue){editorTab=item}.frame(minWidth:max(62,metrics.x(110)))}}};ModernPresetBrushSample(profile:profile,mode:previewMode,color:engine.brush.color).frame(height:max(64,metrics.x(101))).modifier(ModernStudioPlate(radius:9));ScrollView(.vertical,showsIndicators:true){VStack(alignment:.leading,spacing:6){switch editorTab{case .settings:brushSettings;case .dynamics:brushDynamics;case .shape:brushShape;case .texture:brushTexture;case .advanced:brushAdvanced}}};HStack(spacing:4){ModernStudioButton(title:"Save as New",icon:"plus",metrics:metrics,selected:true,id:"advanced-preset-brush-save-new"){if paperEditing{paperApply(owner:owner,saveAsNew:true)}else{nameInput=profile.name+" copy";creating=true;duplicating=false}};ModernStudioButton(title:"Update Custom",icon:"checkmark",metrics:metrics,id:"advanced-preset-brush-update",disabled:profile.origin != "custom"){if paperEditing{paperUpdateCustom(owner:owner)}else if engine.saveAdvancedBrush(profile.name,asNew:false){ensureSelection();toast("Custom brush updated")}else{toast(engine.lastError ?? "Brush could not be saved")}}}}}
    private var brushSettings:some View{let owner=paperOwner;return VStack(spacing:7){Label(DrawingCatalog.find(profile.baseToolId)?.name ?? "Raster brush",systemImage:"paintbrush").font(.caption).foregroundStyle(modern.secondary);slider("Brush Size",\.size,range:0.5...512,step:0.5,id:"size",suffix:" px");slider("Opacity",\.opacity,id:"opacity");slider("Flow",\.flow,id:"flow");slider("Hardness",\.hardness,id:"hardness");slider("Spacing",\.spacing,range:0.04...1,id:"spacing");slider("Smoothing",\.smoothing,id:"smoothing");ModernStudioValue(title:"Stabilization",value:Binding(get:{profile.settings.stabilization ?? 0},set:{value in updateBrush(owner:owner){$0.stabilization=value}}),range:0...1,step:0.01,metrics:metrics,id:"advanced-preset-stabilization",scale:100);slider("Angle",\.angle,range:-180...180,step:1,id:"angle",suffix:"°");slider("Roundness",\.roundness,range:0.05...1,id:"roundness")}}
    private var brushDynamics:some View{VStack(spacing:7){slider("Pressure Size",\.pressureSize,id:"pressure-size");slider("Pressure Opacity",\.pressureOpacity,id:"pressure-opacity");slider("Tilt Size",\.tiltSize,id:"tilt-size");slider("Tilt Opacity",\.tiltOpacity,id:"tilt-opacity");slider("Tilt Angle",\.tiltAngle,range:0...180,step:1,id:"tilt-angle",suffix:"°");slider("Speed Size",\.speedSize,id:"speed-size");slider("Speed Opacity",\.speedOpacity,id:"speed-opacity");slider("Speed Curve",\.speedCurve,range:0.25...4,step:0.05,id:"speed-curve",suffix:"×");ModernStudioToggle(title:"Rotate with stroke",value:brushBinding(\.rotateWithStroke),id:"advanced-preset-dynamic-rotation")}}
    private var brushShape:some View{let owner=paperOwner;return VStack(spacing:7){ModernStudioMenu(title:"Shape",values:AdvancedBrushCatalog.shapes,selection:profile.settings.shape,label:pretty,metrics:metrics,id:"advanced-preset-shape"){value in updateBrush(owner:owner){$0.shape=value}};slider("Roundness",\.roundness,range:0.05...1,id:"shape-roundness");slider("Angle",\.angle,range:-180...180,step:1,id:"shape-angle",suffix:"°");ModernStudioToggle(title:"Flip X",value:brushBinding(\.flipX),id:"advanced-preset-flip-x");ModernStudioToggle(title:"Flip Y",value:brushBinding(\.flipY),id:"advanced-preset-flip-y");slider("Scatter",\.scatter,id:"scatter");slider("Jitter",\.jitter,id:"jitter")}}
    private var brushTexture:some View{let owner=paperOwner;return VStack(spacing:7){ModernStudioToggle(title:"Texture enabled",value:brushBinding(\.textureEnabled),id:"advanced-preset-texture-enabled");ModernStudioMenu(title:"Texture",values:AdvancedBrushCatalog.textures,selection:profile.settings.textureKind,label:pretty,metrics:metrics,id:"advanced-preset-texture-kind"){value in updateBrush(owner:owner){$0.textureKind=value}};ModernStudioMenu(title:"Texture blend",values:AdvancedBrushCatalog.textureBlends,selection:profile.settings.textureBlend,label:pretty,metrics:metrics,id:"advanced-preset-texture-blend"){value in updateBrush(owner:owner){$0.textureBlend=value}};slider("Scale",\.textureScale,range:0.2...4,step:0.05,id:"texture-scale",suffix:"×");slider("Grain",\.grainStrength,id:"grain")}}
    private var brushAdvanced:some View{let owner=paperOwner;return VStack(alignment:.leading,spacing:7){Text("This preset uses the actual advanced brush engine. The studio records real pressure, tilt and texture settings." ).font(.caption);ModernStudioButton(title:"Open Full Brush Editor",icon:"paintbrush",metrics:metrics,id:"advanced-preset-full-brush-editor"){if paperEditing{guard paperAccepts(owner) else{return}};onPageChange(.brushEditor)};ModernStudioButton(title:"Reset draft",icon:"arrow.counterclockwise",metrics:metrics,id:"advanced-preset-reset"){if paperEditing{paperRequest(owner:owner){if let draft=paperSession{paperDiscardDraft(draft)}}}else if !engine.resetAdvancedBrush(){toast("Brush could not be reset")}};HStack{ModernStudioButton(title:"Undo brush edit",icon:"arrow.uturn.backward",metrics:metrics,id:"advanced-preset-brush-undo",disabled:!engine.canUndoAdvancedBrushEdit){if paperEditing{paperRequest(owner:owner){_ = engine.undoAdvancedBrushEdit();paperEnsureSelection(reset:true)}}else{_ = engine.undoAdvancedBrushEdit()}};ModernStudioButton(title:"Redo brush edit",icon:"arrow.uturn.forward",metrics:metrics,id:"advanced-preset-brush-redo",disabled:!engine.canRedoAdvancedBrushEdit){if paperEditing{paperRequest(owner:owner){_ = engine.redoAdvancedBrushEdit();paperEnsureSelection(reset:true)}}else{_ = engine.redoAdvancedBrushEdit()}}}}}
    private var otherEditor:some View{let owner=paperOwner,record=selected.flatMap(paperRecord);return VStack(alignment:.leading,spacing:8){if let selected{presetPreview(selected).frame(height:max(95,metrics.x(176))).modifier(ModernStudioPlate(radius:9));Text("Actual saved \(selected.kind.rawValue) preset").font(.caption).foregroundStyle(modern.secondary);ModernStudioButton(title:"Apply Preset",icon:"checkmark",metrics:metrics,selected:true,id:"advanced-preset-apply"){if paperEditing{paperApply(owner:owner)}else{applySelected()}};ModernStudioButton(title:"Delete Preset",icon:"trash",metrics:metrics,id:"advanced-preset-delete"){if paperEditing{paperBeginDelete(selected,record:record,owner:owner)}else{removing=true}}}else{Text("Select a saved preset, or create one from the actual current drawing state.").font(.caption).foregroundStyle(modern.secondary);ModernStudioButton(title:"Create New Preset",icon:"plus",metrics:metrics,selected:true,id:"advanced-preset-new-editor"){if paperEditing{paperRequest(owner:owner){beginCreateNow()}}else{beginCreate()}}};Spacer(minLength:1)}}
    private var details:some View{ModernStudioPanel(metrics:metrics,id:"advanced-preset-details",padding:8){ScrollView(.vertical,showsIndicators:true){VStack(alignment:.leading,spacing:6){HStack{Text("Preset Preview").font(.headline);Spacer();Image(systemName:"magnifyingglass").foregroundStyle(modern.highlight)};if let selected{if selected.kind == .brush{ModernPresetBrushSample(profile:profile,mode:previewMode,color:engine.brush.color).frame(maxHeight:metrics.height*0.34).modifier(ModernStudioPlate(radius:10));HStack(spacing:3){ForEach(["stroke","pressure","tip","speed"],id:\.self){mode in Button{previewMode=mode}label:{ModernPresetBrushSample(profile:profile,mode:mode,color:engine.brush.color).frame(height:max(35,metrics.x(60))).modifier(ModernStudioPlate(selected:previewMode==mode,radius:8))}.accessibilityIdentifier("advanced-preset-preview-"+mode)}}}else{presetPreview(selected).frame(maxHeight:metrics.height*0.35).modifier(ModernStudioPlate(radius:10))};ModernStudioRule();Text("Preset Details").font(.headline);detailRow("Type",pretty(selected.kind.rawValue));detailRow("Name",selected.name);if selected.kind == .brush{detailRow("Origin",pretty(profile.origin));detailRow("Tip",profile.settings.shape);detailRow("Size",String(format:"%.1f px",profile.settings.size))};detailRow("Storage","Local drawing");tagDetails(selected);shortcutControl(selected);Text("Brush packs contain brush definitions and collections. Tool Preset Packs carry tags and saved non-brush favourites. Import matching brush definitions first for their tags.").font(.caption2).foregroundStyle(modern.secondary)}else{Text("No saved preset selected").font(.caption).foregroundStyle(modern.secondary)};Spacer(minLength:1)}}}}
    private var tagFilterMenu:some View{
        let choices:[String?]=[nil]+availableTags.map{Optional($0)}
        return ModernStudioMenu(title:"Tags",values:choices,selection:activeTag,label:{$0 ?? "All tags"},metrics:metrics,id:"advanced-presets-tag-filter"){tag in activeTag=tag}
    }
    private func tagDetails(_ item:PresetCard)->some View{
        let owner=paperOwner,record=paperRecord(item)
        let tags=engine.advancedToolPresetTags(item.id)
        return VStack(alignment:.leading,spacing:4){
            HStack{
                Text("Tags").font(.caption.weight(.semibold))
                Spacer(minLength:2)
                ModernStudioIcon(icon:"plus",label:"Edit saved preset tags",id:"advanced-preset-tags-edit",metrics:metrics){if paperEditing{paperTargetAction(item,record:record,owner:owner,needsDiscard:false){paperTagOwner=UUID();paperTagRecord=record;beginTags(item.id)}}else{beginTags(item.id)}}
            }
            if tags.isEmpty{
                Text("No tags").font(.caption2).foregroundStyle(modern.secondary)
            }else{
                ScrollView(.horizontal,showsIndicators:false){
                    HStack(spacing:4){
                        ForEach(tags,id:\.self){tag in
                            Button{activeTag=tag}label:{Text(tag).font(.caption2).lineLimit(1).padding(6).modifier(ModernStudioPlate(selected:activeTag==tag,radius:7))}
                                .accessibilityLabel("Filter presets by tag "+tag).accessibilityIdentifier("advanced-preset-tag-"+tag)
                        }
                    }
                }
            }
        }.accessibilityIdentifier("advanced-preset-tags")
    }
    private var tagEditorOverlay:some View{
        let owner=paperTagOwner
        return ZStack{
            Color.black.opacity(0.58).ignoresSafeArea().onTapGesture{if acceptsTags(owner){cancelTags()}}
            VStack(alignment:.leading,spacing:8){
                HStack{Text("Edit preset tags").font(.headline);Spacer();ModernStudioIcon(icon:"xmark",label:"Cancel tags",id:"advanced-preset-tags-cancel",metrics:metrics){if acceptsTags(owner){cancelTags()}}}
                Text("Up to 12 unique labels. Tags are saved with the actual preset.").font(.caption).foregroundStyle(modern.secondary)
                HStack(spacing:6){
                    TextField("New tag",text:Binding(get:{tagInput},set:{if acceptsTags(owner){tagInput=$0}})).textFieldStyle(.roundedBorder).focused($tagInputFocused).submitLabel(.done).onSubmit{if acceptsTags(owner){addDraftTag();tagInputFocused=false}}.accessibilityIdentifier("advanced-preset-tag-input")
                    ModernStudioIcon(icon:"plus",label:"Add tag",id:"advanced-preset-tag-add",metrics:metrics,disabled:tagInput.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || tagDraft.count>=12){if acceptsTags(owner){addDraftTag();tagInputFocused=false}}
                }
                ScrollView(.vertical,showsIndicators:true){
                    VStack(spacing:5){
                        ForEach(tagDraft,id:\.self){label in
                            HStack{Text(label).font(.caption).lineLimit(2);Spacer();ModernStudioIcon(icon:"xmark",label:"Remove tag "+label,id:"advanced-preset-tag-remove-"+label,metrics:metrics){if acceptsTags(owner){tagDraft.removeAll{$0==label}}}}.padding(5).modifier(ModernStudioPlate(radius:8))
                        }
                        if tagDraft.isEmpty{Text("No tags. Add a label to organise this preset.").font(.caption2).foregroundStyle(modern.secondary)}
                    }
                }.frame(maxHeight:max(60,metrics.height*0.34))
                ModernStudioButton(title:"Save Tags",icon:"checkmark",metrics:metrics,selected:true,id:"advanced-preset-tags-save"){if acceptsTags(owner){saveTags()}}
            }.padding(14).frame(width:min(440,metrics.width*0.62)).modifier(ModernStudioPlate(radius:15)).accessibilityAddTraits(.isModal)
        }
    }
    private func beginTags(_ id:String){tagEditingId=id;tagDraft=engine.advancedToolPresetTags(id);tagInput=""}
    private func addDraftTag(){
        let value=tagInput.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !value.isEmpty,value.utf8.count<=48,tagDraft.count<12,!tagDraft.contains(where:{$0.compare(value,options:.caseInsensitive) == .orderedSame})else{toast("Use a new label of up to 48 UTF-8 bytes, with at most 12 tags.");return}
        tagDraft.append(value);tagInput=""
    }
    private func acceptsTags(_ owner:UUID?)->Bool{
        if !paperEditing{return true}
        return paperViewActive && owner != nil && paperTagOwner==owner
    }
    private func cancelTags(){paperTagOwner=nil;paperTagRecord=nil;tagEditingId=nil;tagDraft=[];tagInput="";tagInputFocused=false}
    private func saveTags(){
        guard let id=tagEditingId else{return}
        if paperEditing{
            guard let item=selected,item.id==id,let original=paperTagRecord,paperRecord(item)==original else{toast("The saved preset changed. No tags were saved.");return}
        }
        if !tagInput.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty{addDraftTag();guard tagInput.isEmpty else{return}}
        tagInputFocused=false
        if engine.setAdvancedToolPresetTags(id,tags:tagDraft){cancelTags();if let activeTag,!availableTags.contains(where:{$0.compare(activeTag,options:.caseInsensitive) == .orderedSame}){self.activeTag=nil};toast("Preset tags saved")}else{toast(engine.lastError ?? "Tags could not be saved")}
    }
    private func shortcutControl(_ item:PresetCard)->some View{
        let owner=paperOwner,record=paperRecord(item)
        let current=state.shortcuts?.first(where:{$0.value==item.id})?.key ?? "none"
        return ModernStudioMenu(title:"Canvas shortcut",values:["none"]+Array("abcdefghijklmnopqrstuvwxyz0123456789").map(String.init),selection:current,label:{key in key=="none" ? "None":key.uppercased()},metrics:metrics,id:"advanced-preset-shortcut"){
            key in
            let action={if !engine.setAdvancedToolPresetShortcut(item.id,key:key=="none" ? nil:key){toast(engine.lastError ?? "Shortcut could not be saved")}}
            if paperEditing{paperTargetAction(item,record:record,owner:owner,needsDiscard:false,action)}else{action()}
        }
    }
    private var importFormatOverlay:some View{
        ZStack{Color.black.opacity(0.52).ignoresSafeArea().onTapGesture{importFormatOpen=false}
            VStack(spacing:10){HStack{Text("Import portable preset pack").font(.headline);Spacer();ModernStudioIcon(icon:"xmark",label:"Close",id:"advanced-preset-import-close",metrics:metrics){importFormatOpen=false}}
                ModernStudioButton(title:"Brush definitions & collections",icon:"paintbrush",metrics:metrics,id:"advanced-preset-import-brush"){importBrushes=true;importFormatOpen=false;importing=true}
                Text("For custom brush tags, first import the matching brush definitions; then import the Tool Preset Pack.").font(.caption2).foregroundStyle(modern.secondary)
                ModernStudioButton(title:"Tool Preset Pack · tags & saved stars",icon:"square.grid.2x2",metrics:metrics,id:"advanced-preset-import-tool"){importBrushes=false;importFormatOpen=false;importing=true}
            }.padding(14).frame(width:min(440,metrics.width*0.62)).modifier(ModernStudioPlate(radius:14)).accessibilityAddTraits(.isModal)
        }
    }
    private var exportFormatOverlay:some View{
        ZStack{Color.black.opacity(0.52).ignoresSafeArea().onTapGesture{exportFormatOpen=false}
            VStack(alignment:.leading,spacing:10){
                HStack{Text(exportForShare ? "Share portable preset pack":"Export portable preset pack").font(.headline);Spacer();ModernStudioIcon(icon:"xmark",label:"Close",id:"advanced-preset-export-close",metrics:metrics){exportFormatOpen=false}}
                ModernStudioButton(title:"Brush definitions & collections",icon:"paintbrush",metrics:metrics,id:"advanced-preset-export-brush"){exportFormatOpen=false;preparePack(brushPack:true,asShare:exportForShare)}
                Text("Brush pack does not include tag metadata; its matching brush IDs must exist when importing tags.").font(.caption2).foregroundStyle(modern.secondary)
                ModernStudioButton(title:"Tool Preset Pack · tags & saved stars",icon:"square.grid.2x2",metrics:metrics,id:"advanced-preset-export-tool"){exportFormatOpen=false;preparePack(brushPack:false,asShare:exportForShare)}
                Text("Includes actual vector, effect, tool and layout records, tags and non-brush favourites. No cloud connection required.").font(.caption2).foregroundStyle(modern.secondary)
            }.padding(14).frame(width:min(440,metrics.width*0.62)).modifier(ModernStudioPlate(radius:14)).accessibilityAddTraits(.isModal)
        }
    }
    private func toggleFavorite(_ id:String){if !engine.toggleAdvancedToolPresetFavorite(id){toast(engine.lastError ?? "Favourite could not be updated")}}
    private func detailRow(_ name:String,_ value:String)->some View{HStack{Text(name).foregroundStyle(modern.secondary);Spacer(minLength:4);Text(value).lineLimit(1).minimumScaleFactor(0.64)}.font(.caption).padding(.vertical,3)}
    private var footer:some View{let owner=paperOwner,item=selected,record=selected.flatMap(paperRecord);return HStack(spacing:5){ModernStudioButton(title:"Create New Preset",icon:"plus",metrics:metrics,selected:true,id:"advanced-presets-create"){if paperEditing{paperRequest(owner:owner){beginCreateNow()}}else{beginCreate()}};ModernStudioButton(title:"Duplicate",icon:"doc.on.doc",metrics:metrics,id:"advanced-presets-duplicate",disabled:selected==nil){if paperEditing,let item{paperUseTarget(item,record:record,owner:owner,saveAsNew:true)}else if !paperEditing{nameInput=(selected?.name ?? "Preset")+" copy";duplicating=true}};ModernStudioButton(title:"Import…",icon:"square.and.arrow.down",metrics:metrics,id:"advanced-presets-import"){if paperEditing{paperRequest(owner:owner){importFormatOpen=true}}else{importFormatOpen=true}};ModernStudioButton(title:"Export…",icon:"square.and.arrow.up",metrics:metrics,id:"advanced-presets-export"){if paperEditing{paperRequest(owner:owner){exportPack()}}else{exportPack()}};ModernStudioButton(title:"Share pack",icon:"square.and.arrow.up",metrics:metrics,id:"advanced-presets-share"){if paperEditing{paperRequest(owner:owner){exportPack(asShare:true)}}else{exportPack(asShare:true)}};Spacer(minLength:4);ModernStudioButton(title:"Save Local Library",icon:"checkmark",metrics:metrics,selected:true,id:"advanced-presets-save-local",action:onSave)}.padding(6).modifier(ModernStudioPlate(radius:13))}
    private var creationOverlay:some View{let owner=paperCreationOwner;return ZStack{Color.black.opacity(0.52).ignoresSafeArea().onTapGesture{cancelCreation(owner:owner)};VStack(alignment:.leading,spacing:7){HStack{Text(creatingCollection ? "New Brush Collection":duplicating ? "Duplicate Preset":"Create Preset").font(.headline);Spacer();ModernStudioIcon(icon:"xmark",label:"Close",id:"advanced-preset-create-close",metrics:metrics){cancelCreation(owner:owner)}};TextField("Name",text:creationBinding(owner:owner,$nameInput)).textFieldStyle(.roundedBorder).focused($nameFocused).submitLabel(.done).accessibilityIdentifier("advanced-preset-name");ScrollView{VStack(alignment:.leading,spacing:6){if creatingCollection{ForEach(brushState.allProfiles){item in Toggle(item.name,isOn:Binding(get:{selectedBrushes.contains(item.id)},set:{value in guard acceptsCreation(owner) else{return};if value{selectedBrushes.insert(item.id)}else{selectedBrushes.remove(item.id)}})).tint(modern.accent).accessibilityIdentifier("advanced-preset-collection-brush-"+item.id)}}else if tab == .sets{ForEach(DrawingCatalog.tools,id:\.id){tool in Toggle(tool.name,isOn:Binding(get:{selectedTools.contains(tool.id)},set:{value in guard acceptsCreation(owner) else{return};if value{selectedTools.insert(tool.id)}else{selectedTools.remove(tool.id)}})).tint(modern.accent).accessibilityIdentifier("advanced-preset-set-tool-"+tool.id)}}else if tab == .layouts{ModernStudioMenu(title:"Workspace",values:AdvancedDrawingWorkspace.availablePages.filter{$0 != .presets}.map(\.rawValue),selection:layoutRoute,label:pretty,metrics:metrics,id:"advanced-preset-layout-route"){if acceptsCreation(owner){layoutRoute=$0}};ModernStudioToggle(title:"Left panel",value:creationBinding(owner:owner,$showLeft),id:"advanced-preset-layout-left");ModernStudioToggle(title:"Right panel",value:creationBinding(owner:owner,$showRight),id:"advanced-preset-layout-right");ModernStudioToggle(title:"Bottom bar",value:creationBinding(owner:owner,$showBottom),id:"advanced-preset-layout-bottom");ModernStudioToggle(title:"Guide overlay",value:creationBinding(owner:owner,$showGuides),id:"advanced-preset-layout-guides")}else if tab == .vector{Text("Save the actual selected editable vector path and its style.").font(.caption)}else if tab == .effects{Text("Save the actual active layer image effect stack.").font(.caption)}else{Text("Save the current actual advanced brush settings.").font(.caption);if paper && !paperFullTools && paperPendingSave==nil{Toggle("Include current ink colour",isOn:creationBinding(owner:owner,$paperCreationColour)).frame(minHeight:44).accessibilityIdentifier("paper-preset-create-colour")}}}};ModernStudioButton(title:"Create",icon:"checkmark",metrics:metrics,selected:true,id:"advanced-preset-create-confirm"){savePreset(owner:owner)}}.padding(15).frame(width:min(450,metrics.width*0.6),height:min(430,metrics.height*0.81)).modifier(ModernStudioPlate(radius:18)).accessibilityAddTraits(.isModal)}}
    private var removeOverlay:some View{
        let paperRequest=paperDeleteRequest
        return ZStack{
            Color.black.opacity(0.52).ignoresSafeArea().onTapGesture{cancelDelete(paperRequest)}
            VStack(spacing:8){
                Text("Delete saved preset?").font(.headline)
                Text("Existing artwork is not changed.").font(.caption)
                ModernStudioButton(title:"Delete",icon:"trash",metrics:metrics,selected:true,id:"advanced-preset-delete-confirm"){confirmDelete(paperRequest)}
                ModernStudioButton(title:"Cancel",metrics:metrics,id:"advanced-preset-delete-cancel"){cancelDelete(paperRequest)}
            }.padding(15).frame(width:min(390,metrics.width*0.54)).modifier(ModernStudioPlate(radius:18))
        }
    }
    private func cancelDelete(_ request:PaperPresetDeleteRequest?){
        if paperEditing{guard paperViewActive,let request,paperDeleteRequest==request,paperOwner==request.owner else{return}}
        removing=false;paperDeleteRequest=nil
    }
    private func confirmDelete(_ request:PaperPresetDeleteRequest?){
        if paperEditing{
            guard paperViewActive,let request,paperDeleteRequest==request,paperOwner==request.owner else{return}
            removing=false;paperDeleteRequest=nil
            guard paperRecord(request.item)==request.record else{toast("The saved preset changed. No preset was deleted.");return}
            let success=request.item.kind == .brush ? engine.deleteAdvancedBrush(request.item.id):engine.deleteAdvancedToolPreset(request.item.id)
            if success{paperSelectNow(nil);paperEnsureSelection(reset:true);toast("Preset removed")}else{toast(engine.lastError ?? "Preset could not be removed")}
        }else{removing=false;deleteSelected()}
    }
    private func slider(_ label:String,_ path:WritableKeyPath<AdvancedBrushSettings,Double>,range:ClosedRange<Double> = 0...1,step:Double=0.01,id:String,suffix:String="%")->some View{ModernStudioValue(title:label,value:brushBinding(path),range:range,step:step,metrics:metrics,id:"advanced-preset-slider-"+id,scale:suffix=="%" ? 100:1,suffix:suffix)}
    private func brushBinding<T>(_ path:WritableKeyPath<AdvancedBrushSettings,T>)->Binding<T>{
        let owner=paperOwner,initial=profile.settings[keyPath:path]
        return Binding(get:{if paperEditing,paperOwner != owner{return initial};return profile.settings[keyPath:path]},set:{value in updateBrush(owner:owner){$0[keyPath:path]=value}})
    }
    private func updateBrush(owner:UUID,_ edit:(inout AdvancedBrushSettings)->Void){
        if paperEditing{paperEdit(owner:owner){edit(&$0.settings)};return}
        var settings=profile.settings;edit(&settings);if !engine.updateAdvancedBrushSettings(settings){toast(engine.lastError ?? "Brush setting could not be applied")}
    }
    private func ensureSelection(){if paperEditing{paperEnsureSelection();return};if let previous=selected,filtered.contains(previous){return};if let brush=filtered.first(where:{$0.id==brushState.selectedId}){select(brush)}else if let first=filtered.first{select(first)}else{selected=nil}}
    private func select(_ item:PresetCard){if paperEditing{paperChoose(item,record:paperRecord(item),owner:paperOwner);return};selected=item;if item.kind == .brush{if !engine.selectAdvancedBrush(item.id){toast(engine.lastError ?? "Brush unavailable")}}}
    private func beginCreate(){if paperEditing{paperRequest(owner:paperOwner){beginCreateNow()}}else{beginCreateNow()}}
    private func paperCaptureCreation(record:PaperPresetRecord?){
        paperCreationOwner=UUID();paperCreationTarget=record;paperCreationBase=engine.document;paperCreationSelection=engine.selection
    }
    private func beginCreateNow(){if paperEditing{paperCaptureCreation(record:nil);paperCreationColour=paperIncludeColour};paperPendingSave=nil;nameInput="";selectedTools=[];creating=true;duplicating=false;if !AdvancedDrawingWorkspace.availablePages.contains(where:{$0.rawValue==layoutRoute}){layoutRoute=AdvancedDrawingWorkspace.availablePages.first?.rawValue ?? "brush-library"}}
    private func acceptsCreation(_ owner:UUID?)->Bool{
        if !paperEditing{return true}
        return paperViewActive && owner != nil && paperCreationOwner==owner
    }
    private func creationBinding<T>(owner:UUID?,_ value:Binding<T>)->Binding<T>{
        Binding(get:{value.wrappedValue},set:{next in if acceptsCreation(owner){value.wrappedValue=next}})
    }
    private func cancelCreation(owner:UUID?){if paperEditing{guard paperViewActive,owner != nil,paperCreationOwner==owner else{return}};cancelCreation()}
    private func cancelCreation(){paperCreationOwner=nil;paperCreationTarget=nil;paperCreationBase=nil;paperCreationSelection=nil;paperPendingSave=nil;creating=false;duplicating=false;creatingCollection=false;nameFocused=false}
    private func savePreset(owner:UUID?){if paperEditing{
        guard paperViewActive,owner != nil,paperCreationOwner==owner else{return}
        guard paperCreationBase==engine.document,paperCreationSelection==engine.selection else{toast("The drawing changed. Close and open the preset action again.");return}
    };let name=nameInput.trimmingCharacters(in:.whitespacesAndNewlines);guard !name.isEmpty else{toast("Enter a preset name");return};let result:Bool
        if let pending=paperPendingSave{
            guard paperEditing,paperSession==pending,pending.matchesSaved(brushState.allProfiles),pending.matchesSource(brushState.allProfiles) else{toast("The preset changed. Select it again.");return}
            var candidate=engine
            guard pending.apply(owner:pending.incarnation,to:&candidate),
                candidate.saveAdvancedBrush(name,asNew:true,includeColor:pending.values.includeColour)else{toast(candidate.lastError ?? "Preset could not be saved");return}
            engine=candidate;result=true
        }else if creatingCollection{result=engine.createAdvancedBrushCollection(name,brushIds:brushState.allProfiles.filter{selectedBrushes.contains($0.id)}.map(\.id))}
        else if duplicating,let item=selected{
            if paperEditing{guard let target=paperCreationTarget,paperRecord(item)==target else{toast("The preset changed. Select it again.");return}}
            if item.kind == .brush{
                if paperEditing{toast("Select the saved brush and use Save as a new preset.");return}
                else{result=engine.saveAdvancedBrush(name,asNew:true)}
            }else{result=engine.duplicateAdvancedToolPreset(item.id,name:name)}
        }else if tab == .brush || tab == .mine{if paperEditing{result=engine.saveAdvancedBrush(name,asNew:true,includeColor:paperCreationColour)}else{result=engine.saveAdvancedBrush(name,asNew:true)}}
        else if tab == .vector{guard engine.selection.count==1,let id=engine.selection.first else{toast("Select one editable vector path first");return};result=engine.saveAdvancedVectorPreset(name,objectId:id)}
        else if tab == .effects{result=engine.saveAdvancedEffectPreset(name)}
        else if tab == .sets{result=engine.saveAdvancedToolSet(name,toolIds:DrawingCatalog.tools.filter{selectedTools.contains($0.id)}.map(\.id))}
        else{result=engine.saveAdvancedLayoutPreset(name,layout:AdvancedWorkspaceLayout(routeId:layoutRoute,showLeftPanel:showLeft,showRightPanel:showRight,showBottomBar:showBottom,showGuides:showGuides))}
        if result{cancelCreation();selected=nil;if paperEditing{paperSession=nil;paperSelectedRecord=nil;paperEmptyOwner=UUID();paperEnsureSelection(reset:true)}else{ensureSelection()};toast("Actual local preset saved") }else{toast(engine.lastError ?? "Preset could not be saved")}
    }
    private func applySelected(){if paperEditing{paperApply(owner:paperOwner)}else{applySelectedNow()}}
    private func applySelectedNow(){guard let selected else{return};let success:Bool
        switch selected.kind{case .brush:success=engine.selectAdvancedBrush(selected.id);case .vector:success=engine.applyAdvancedVectorPreset(selected.id);case .effect:success=engine.applyAdvancedEffectPreset(selected.id);case .toolSet:success=engine.applyAdvancedToolSet(selected.id);case .layout:success=engine.applyAdvancedLayoutPreset(selected.id)}
        if success{if selected.kind == .layout,let item=state.layoutPresets.first(where:{$0.id==selected.id}),let page=AdvancedDrawingPage(rawValue:item.layout.routeId){onPageChange(page)};toast("Preset applied") }else{toast(engine.lastError ?? "Preset could not be applied")}
    }
    private func deleteSelected(){guard let selected else{return};let success=selected.kind == .brush ? engine.deleteAdvancedBrush(selected.id):engine.deleteAdvancedToolPreset(selected.id);if success{self.selected=nil;if paper && !paperFullTools{paperEnsureSelection(reset:true)}else{ensureSelection()};toast("Preset removed") }else{toast(engine.lastError ?? "Preset could not be removed")}}
    private func exportPack(asShare:Bool=false){exportForShare=asShare;exportFormatOpen=true}
    private func preparePack(brushPack:Bool,asShare:Bool){
        do{
            importBrushes=brushPack
            let ids:[String]
            if let selected,selected.kind == .brush{ids=[selected.id]}else{ids=brushState.custom.map(\.id)+brushState.imported.map(\.id)}
            let data=try importBrushes ? engine.exportAdvancedBrushes(ids):engine.exportAdvancedToolPresets()
            if asShare{
                let directory=FileManager.default.temporaryDirectory.appendingPathComponent("Grapsee-presets-"+UUID().uuidString,isDirectory:true)
                try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:false)
                let url=directory.appendingPathComponent(importBrushes ? "Grapsee-Brush-Pack.json":"Grapsee-Tool-Presets.json")
                do{try data.write(to:url,options:[.atomic,.completeFileProtection]);shareDirectory=directory;shareFile=PresetShareFile(url:url)}
                catch{try? FileManager.default.removeItem(at:directory);throw error}
            }else{portableFile=PresetPortableFile(data:data);exporting=true}
        }catch{toast((error as? LocalizedError)?.errorDescription ?? "Preset pack could not be exported")}
    }
    private func importPack(_ result:Result<URL,Error>){guard case .success(let url)=result else{return};let brushPack=importBrushes,snapshot=engine.document;Task{@MainActor in do{let bytes=try await Task.detached(priority:.userInitiated){let access=url.startAccessingSecurityScopedResource();defer{if access{url.stopAccessingSecurityScopedResource()}};let size=try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0;guard (1...4*1024*1024).contains(size)else{throw CocoaError(.fileReadTooLarge)};let data=try Data(contentsOf:url,options:.mappedIfSafe);guard data.count<=4*1024*1024 else{throw CocoaError(.fileReadTooLarge)};return data}.value;guard engine.document==snapshot else{toast("Drawing changed during import");return};let result=brushPack ? engine.importAdvancedBrushes(bytes):engine.importAdvancedToolPresets(bytes);if result{selected=nil;ensureSelection();toast("Actual portable presets imported")}else{toast(engine.lastError ?? "Invalid preset file")}}catch{toast("Preset pack could not be opened")}}}
    private func pretty(_ value:String)->String{value.replacingOccurrences(of:"-",with:" ").capitalized}
    private func toast(_ value:String){message=value;Task{@MainActor in try? await Task.sleep(nanoseconds:2_400_000_000);if message==value{message=""}}}
}
private struct ModernPresetBrushSample:View{
    var modern=ModernStudioAppearance()
    let profile:AdvancedBrushProfile,mode:String,color:String
    var paperPalette:GrapseePaperPalette?=nil
    @State private var image:UIImage?
    private var key:SampleKey{.init(profile:profile,mode:mode,color:color)}
    var body:some View{ZStack{if paperPalette==nil{modern.background;GridBackground()};if let image{Image(uiImage:image).resizable().scaledToFit()}}.clipShape(RoundedRectangle(cornerRadius:8)).task(id:key){let profile=profile,mode=mode,color=color;let data=await Task.detached(priority:.utility){DrawingStudioRenderer.advancedBrushPreview(profile:profile,width:380,height:164,mode:mode,color:color)?.pngData()}.value;guard !Task.isCancelled else{return};image=data.flatMap{UIImage(data:$0)}}.accessibilityHidden(true)}
    private struct SampleKey:Equatable{let profile:AdvancedBrushProfile,mode:String,color:String}
}
private struct GridBackground:View{
    var modern=ModernStudioAppearance()
    var body:some View{Canvas{context,size in var path=Path();for x in stride(from:CGFloat(0),to:size.width,by:14){path.move(to:CGPoint(x:x,y:0));path.addLine(to:CGPoint(x:x,y:size.height))};for y in stride(from:CGFloat(0),to:size.height,by:14){path.move(to:CGPoint(x:0,y:y));path.addLine(to:CGPoint(x:size.width,y:y))};context.stroke(path,with:.color(modern.border.opacity(0.42)),lineWidth:0.5)}.accessibilityHidden(true)}}
private struct LayoutPresetPreview:View{
    var modern=ModernStudioAppearance()
    let layout:AdvancedWorkspaceLayout;var body:some View{VStack(spacing:3){HStack(spacing:3){if layout.showLeftPanel{RoundedRectangle(cornerRadius:3).fill(modern.accent.opacity(0.55)).frame(width:17)};RoundedRectangle(cornerRadius:4).fill(modern.raised).overlay{if layout.showGuides{GridBackground()}};if layout.showRightPanel{RoundedRectangle(cornerRadius:3).fill(modern.accent.opacity(0.55)).frame(width:28)}};if layout.showBottomBar{RoundedRectangle(cornerRadius:3).fill(modern.accent.opacity(0.55)).frame(height:12)}}.accessibilityHidden(true)}}
private struct PresetEffectSample:View{
    var modern=ModernStudioAppearance()
    let document:DrawingDocument,stack:AdvancedEffectStack;@State private var image:UIImage?;var body:some View{ZStack{modern.background;if let image{Image(uiImage:image).resizable().scaledToFit()}}.task(id:stack){let snapshot=document,value=stack;let data=try? await Task.detached(priority:.utility){var copy=DrawingEngine(document:snapshot);guard copy.setAdvancedImageEffects(value)else{return nil as Data?};return try DrawingStudioRenderer.framePreviewData(document:copy.document,frameId:copy.document.activeFrameId,maximumSide:200)}.value;guard !Task.isCancelled else{return};image=data.flatMap{UIImage(data:$0)}}.accessibilityHidden(true)}}


private struct PresetShareFile:Identifiable{let id=UUID(),url:URL}
private struct PresetShareSheet:UIViewControllerRepresentable{
    let url:URL
    func makeUIViewController(context:Context)->UIActivityViewController{UIActivityViewController(activityItems:[url],applicationActivities:nil)}
    func updateUIViewController(_ controller:UIActivityViewController,context:Context){}
}

// App-private cross-drawing shelf. Portable backups are separate from per-drawing brush/tool packs.
private extension UTType{
    static let studioPresetBackup = UTType(exportedAs:"com.grapsee.notes.studio-preset-library",conformingTo:.json)
}
private struct StudioPresetBackupFile:FileDocument{
    static var readableContentTypes:[UTType]{[.studioPresetBackup]}
    let data:Data
    init(_ data:Data){self.data=data}
    init(configuration:ReadConfiguration)throws{
        guard let d=configuration.file.regularFileContents,(1...AdvancedStudioPresetLibrary.maxBytes).contains(d.count)else{throw AdvancedPresetLibraryFiles.Failure.tooLarge}
        _ = try AdvancedStudioPresetLibrary.decode(d);data=d
    }
    func fileWrapper(configuration:WriteConfiguration)throws->FileWrapper{FileWrapper(regularFileWithContents:data)}
}
private struct StudioPresetLibraryConfirmation{
    let title:String,detail:String,replacement:AdvancedStudioPresetLibrary?,previous:Data?
}
@MainActor private struct StudioDevicePresetPanel:View{
    var modern=ModernStudioAppearance()
    @Binding var engine:DrawingEngine
    let metrics:AdvancedMetrics,onClose:()->Void,onApplied:()->Void
    @State private var stored:AdvancedStudioPresetLibrary?
    @State private var raw:Data?
    @State private var loaded=false
    @State private var busy=false
    @State private var pending:StudioPresetLibraryConfirmation?
    @State private var incoming:AdvancedStudioPresetLibrary?
    @State private var importing=false
    @State private var exporting=false
    @State private var backup:StudioPresetBackupFile?
    @State private var message=""
    private let store=AdvancedPresetLibraryFiles.shared
    private func summary(_ l:AdvancedStudioPresetLibrary)->String{
        let b=l.brushes,t=l.tools
        return "\(b.editableCount) brushes · \(t.vectorPresets.count) vectors · \(t.effectPresets.count) effects · \(t.toolSets.count) tool sets · \(t.layoutPresets.count) layouts · \(b.collections.count) collections"
    }
    private func itemNames(_ l:AdvancedStudioPresetLibrary)->[String]{
        let b=l.brushes,t=l.tools
        var items=(b.custom+b.imported).map{"Brush · "+$0.name}
        items += b.collections.map{"Collection · "+$0.name}
        items += t.vectorPresets.map{"Vector · "+$0.name};items += t.effectPresets.map{"Effect · "+$0.name}
        items += t.toolSets.map{"Tool set · "+$0.name};items += t.layoutPresets.map{"Layout · "+$0.name}
        return items
    }
    var body:some View{
        ZStack{
            Color.black.opacity(0.57).ignoresSafeArea().onTapGesture{if !busy{onClose()}}
            VStack(alignment:.leading,spacing:7){
                HStack{Label("On this device",systemImage:"externaldrive").font(.headline);Spacer()
                    ModernStudioIcon(icon:"arrow.clockwise",label:"Reload library",id:"advanced-device-presets-reload",metrics:metrics,disabled:busy){Task{await reload()}}
                    ModernStudioIcon(icon:"xmark",label:"Close",id:"advanced-device-presets-close",metrics:metrics,disabled:busy,action:onClose)
                }
                ModernStudioRule()
                ScrollView{VStack(alignment:.leading,spacing:8){
                    Text("Reuse saved presets across drawings on this device. Nothing syncs to a server. Artwork and your active brush settings are not copied.").font(.caption).foregroundStyle(modern.secondary)
                    if busy{ProgressView().accessibilityLabel("Working on device library")}
                    if let l=stored{Text(summary(l)).font(.caption.weight(.semibold)).accessibilityIdentifier("advanced-device-presets-summary")
                        Text("\(l.tools.shortcuts?.count ?? 0) shortcuts · \(l.tools.tags?.count ?? 0) tagged presets · \(l.brushes.favorites.count+(l.tools.favorites?.count ?? 0)) favourites").font(.caption2)
                        let names=itemNames(l)
                        if !names.isEmpty{DisclosureGroup("View saved items (\(names.count))"){ForEach(Array(names.enumerated()),id:\.offset){_,name in Text(name).font(.caption).frame(maxWidth:.infinity,alignment:.leading)}}}
                    }else if loaded && raw==nil{Text("No device library yet. Save the presets from this drawing to start one.").font(.caption).accessibilityIdentifier("advanced-device-presets-empty")}
                    if !message.isEmpty{Text(message).font(.caption).fixedSize(horizontal:false,vertical:true).accessibilityIdentifier("advanced-device-presets-feedback")}
                    if let pending{
                        Text(pending.title).font(.subheadline.bold());Text(pending.detail).font(.caption)
                        HStack{
                            ModernStudioButton(title:"Cancel",metrics:metrics,id:"advanced-device-presets-cancel-confirm"){self.pending=nil}
                            ModernStudioButton(title:pending.replacement==nil ? "Clear library":"Replace library",icon:pending.replacement==nil ? "trash":"arrow.triangle.2.circlepath",metrics:metrics,id:"advanced-device-presets-confirm"){confirm(pending)}
                        }
                    }else{
                        ModernStudioButton(title:"Save drawing presets to library",icon:"tray.and.arrow.down",metrics:metrics,selected:true,id:"advanced-device-presets-save",disabled:!loaded || (raw != nil && stored==nil)){merge(engine.captureAdvancedStudioPresetLibrary())}
                        ModernStudioButton(title:"Apply library to this drawing",icon:"tray.and.arrow.up",metrics:metrics,id:"advanced-device-presets-apply",disabled:stored==nil){applyStored()}
                        if raw != nil{
                            ModernStudioButton(title:"Replace library with this drawing…",icon:"arrow.triangle.2.circlepath",metrics:metrics,id:"advanced-device-presets-replace"){requestReplace(engine.captureAdvancedStudioPresetLibrary())}
                        }
                        ModernStudioRule()
                        if let incoming{
                            Text("Backup preview").font(.subheadline.bold());Text(summary(incoming)).font(.caption).accessibilityIdentifier("advanced-device-presets-import-summary")
                            ModernStudioButton(title:"Merge backup into library",icon:"square.stack.3d.up",metrics:metrics,id:"advanced-device-presets-merge-import",disabled:raw != nil && stored==nil){merge(incoming)}
                            ModernStudioButton(title:"Replace library with backup…",icon:"arrow.triangle.2.circlepath",metrics:metrics,id:"advanced-device-presets-replace-import"){requestReplace(incoming)}
                            ModernStudioButton(title:"Discard preview",metrics:metrics,id:"advanced-device-presets-discard-import"){self.incoming=nil}
                        }else{
                            HStack{
                                ModernStudioButton(title:"Export backup",icon:"square.and.arrow.up",metrics:metrics,id:"advanced-device-presets-export",disabled:stored==nil){if stored != nil,let raw{backup=StudioPresetBackupFile(raw);exporting=true}}
                                ModernStudioButton(title:"Import backup",icon:"square.and.arrow.down",metrics:metrics,id:"advanced-device-presets-import",disabled:!loaded){importing=true}
                            }
                        }
                        if raw != nil{ModernStudioButton(title:"Clear device library…",icon:"trash",metrics:metrics,id:"advanced-device-presets-clear"){pending = .init(title:"Clear the library from this device?",detail:"This removes only the shared device copy. Presets already in a drawing stay there.",replacement:nil,previous:raw)}}
                    }
                }.disabled(busy).frame(maxWidth:.infinity,alignment:.leading)}
            }.padding(14).frame(width:min(530,metrics.width*0.77),height:min(475,metrics.height*0.90)).modifier(ModernStudioPlate(radius:17))
            .accessibilityElement(children:.contain).accessibilityAddTraits(.isModal).accessibilityIdentifier("advanced-device-presets-panel")
        }
        .task{await reload()}
        .fileImporter(isPresented:$importing,allowedContentTypes:[.studioPresetBackup,.json,.data]){result in importBackup(result)}
        .fileExporter(isPresented:$exporting,document:backup,contentType:.studioPresetBackup,defaultFilename:"Grapsee-Studio.gslibrary"){result in
            if case .success=result{message="Backup exported."}else if case .failure(let e)=result,(e as NSError).code != NSUserCancelledError{message=e.localizedDescription};backup=nil
        }
    }
    private func reload()async{guard !busy else{return};busy=true;defer{busy=false};pending=nil;incoming=nil
        do{let data=try await store.read();raw=data;loaded=true
            if let data{do{stored=try await Task.detached(priority:.userInitiated){try AdvancedStudioPresetLibrary.decode(data)}.value;message=""}catch{stored=nil;message="Stored library cannot be decoded. It has not been overwritten. "+error.localizedDescription}}
            else{stored=nil;message=""}
        }catch{loaded=false;stored=nil;raw=nil;message=error.localizedDescription}
    }
    private func merge(_ l:AdvancedStudioPresetLibrary){
        guard !busy,loaded else{return}
        guard l != .empty else{message="No saved presets, collections or custom metadata to add.";return}
        let base=stored ?? .empty,previous=raw
        busy=true;Task{@MainActor in defer{busy=false};do{
            let (joined,new)=try await Task.detached(priority:.userInitiated){let joined=try base.merging(l);return (joined,try joined.encoded())}.value
            let saved=try await store.replace(with:new,expecting:previous)
            raw=saved;stored=joined;incoming=nil;message=(previous != nil && joined==base ? "Already in the device library. ":"Saved to the device library. ")+summary(joined)
        }catch{message=error.localizedDescription}}
    }
    private func requestReplace(_ l:AdvancedStudioPresetLibrary){pending = .init(title:"Replace the device library?",detail:"Existing device-only items will be removed. New library: "+summary(l)+". Open drawings are not changed.",replacement:l,previous:raw)}
    private func confirm(_ request:StudioPresetLibraryConfirmation){
        guard !busy else{return};busy=true;Task{@MainActor in defer{busy=false;pending=nil};do{
            if let l=request.replacement{let bytes=try await Task.detached(priority:.userInitiated){try l.encoded()}.value;let result=try await store.replace(with:bytes,expecting:request.previous);raw=result;stored=l;message="Device library replaced. "+summary(l)}
            else{try await store.clear(expecting:request.previous);raw=nil;stored=nil;message="Device library cleared. Your drawing presets were kept."}
            incoming=nil
        }catch{message=error.localizedDescription}}
    }
    private func applyStored(){
        guard !busy,let stored else{return}
        guard stored != .empty else{message="This library has no saved presets or metadata.";return}
        let snapshot=engine.document,previous=engine.captureAdvancedStudioPresetLibrary()
        busy=true;Task{@MainActor in defer{busy=false};do{
            let edit=try await Task.detached(priority:.userInitiated){
                try AdvancedStudioPresetInstall.prepare(document:snapshot,library:stored)
            }.value
            // Same-document check in the engine protects newer drawing or preference edits.
            guard engine.applyAdvancedStudioPresetInstall(edit)else{message=engine.lastError ?? "The drawing changed. Review and apply the library again.";return}
            onApplied();message=engine.captureAdvancedStudioPresetLibrary()==previous ? "These presets are already available in this drawing.":"The library's saved presets are available in this drawing. Current tools and artwork were preserved."
        }catch{message=error.localizedDescription}}
    }
    private func importBackup(_ result:Result<URL,Error>){
        guard case .success(let url)=result else{if case .failure(let e)=result,(e as NSError).code != NSUserCancelledError{message=e.localizedDescription};return}
        guard !busy else{return};busy=true;Task{@MainActor in defer{busy=false};do{
            let lib=try await Task.detached(priority:.userInitiated){
                let scoped=url.startAccessingSecurityScopedResource();defer{if scoped{url.stopAccessingSecurityScopedResource()}}
                return try AdvancedStudioPresetLibrary.decode(AdvancedPresetLibraryFiles.boundedRead(url,limit:AdvancedStudioPresetLibrary.maxBytes))
            }.value
            incoming=lib;message="Backup read. Review before saving; your device library has not changed."
        }catch{message=error.localizedDescription}}
    }
}

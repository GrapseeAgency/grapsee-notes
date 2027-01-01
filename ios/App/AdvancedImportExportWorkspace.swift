import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import ImageIO
import Vision
import VisionKit

private enum AdvancedOutputFormat:String,CaseIterable,Identifiable,Sendable{
    case png,jpg,svg,psd,pdf,gdraw,gif,mp4,webm,pngSequence="png-sequence"
    var id:String{rawValue}
    var title:String{self == .pngSequence ? "PNG Sequence":rawValue.uppercased()}
    var icon:String{switch self{case .png,.jpg:return "photo";case .svg:return "point.topleft.down.curvedto.point.bottomright.up";case .psd:return "square.3.layers.3d";case .pdf:return "doc.richtext";case .gdraw:return "doc.zipper";case .gif,.mp4,.webm:return "film";case .pngSequence:return "photo.on.rectangle.angled"}}
    var raster:Bool{self == .png || self == .jpg || self == .pdf}
    var animation:Bool{[.gif,.mp4,.webm,.pngSequence].contains(self)}
}
private struct ImportAsset:Identifiable,Equatable,Sendable{
    let id:String,name:String,kind:String,object:DrawingObject,layerId:String
}
private struct ExportJob:Identifiable,Sendable{
    let id=UUID()
    let title:String
    let document:DrawingDocument
    let asset:ImportAsset?
    let format:AdvancedOutputFormat
    let width:Int,height:Int
    let quality:Double
    let transparent:Bool
    let preserveLayers:Bool
    let embedColourProfile:Bool
    let plan:AdvancedExportPlan
}
private struct CheckedExportItem:Sendable{let url:URL,width:Int,height:Int,frames:Int?}
private struct PreparedExportBatch:Identifiable,Sendable{
    let id=UUID(),directory:URL,files:[URL],byteCount:Int,dimensionReceipts:[String]
}
private enum LocalAssetKind:String,Sendable{
    case image,pdf,obj
    var contentTypes:[UTType]{switch self{case .image:return [.image];case .pdf:return [.pdf,UTType(filenameExtension:"ai") ?? .data];case .obj:return [UTType(filenameExtension:"obj") ?? .data]}}
}
private enum AdvancedImportRoute:String,Identifiable{case camera,scan;var id:String{rawValue}}
private struct NormalizedStudioImage:Sendable{
    let name:String,kind:String,bytes:Data,width:Int,height:Int,recognizedText:String?
}

/// Reference 17. Real imported objects and bounded export snapshots. The OS
/// Files picker provides local/cloud providers; no invented sign-in or sync.
@MainActor
struct AdvancedImportExportWorkspace:View{
    var modern=ModernStudioAppearance()
    @Binding var engine:DrawingEngine
    @Environment(\.advancedLayoutVisibility) private var layout
    let metrics:AdvancedMetrics
    let onPageChange:(AdvancedDrawingPage)->Void
    let onNativeImport:(String)->Void
    let onClose:()->Void
    let onPaperMore:()->Void
    let paperZoom:Double
    let paperFullTools:Bool
    let paperExportRequest:Int
    @Environment(\.grapseePaperEnabled) private var paper
    @Environment(\.colorScheme) private var scheme
    @State private var paperFPS=24
    @State private var paperRange="All frames"
    @State private var paperMore=false
    @State private var operationGeneration=UUID()
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    @State private var exportMode=false
    @State private var imageImporter=false
    @State private var assetKind:LocalAssetKind = .image
    @State private var libraryDialog=false
    @State private var importRoute:AdvancedImportRoute?
    @State private var sourceDialog=false
    @State private var selectedAssetId:String?
    @State private var useAsset=false
    @State private var queue:[ExportJob]=[]
    @State private var format:AdvancedOutputFormat = .png
    @State private var resolution="Original"
    @State private var width=1080
    @State private var height=1536
    @State private var quality=1.0
    @State private var transparency=false
    @State private var preserveLayers=true
    @State private var embedColourProfile=true
    @State private var queueGrid=true
    @State private var exportAdvanced=false
    @State private var busy=false
    @State private var receipt=""
    @State private var message=""
    @State private var shareBatch:PreparedExportBatch?
    @State private var cleanup:URL?
    @State private var recognizedText:String?
    @State private var capturedScan:[NormalizedStudioImage]=[]
    @State private var showRecognized=false
    private var doc:DrawingDocument{engine.document}
    private var assets:[ImportAsset]{doc.activeFrame.layers.flatMap{layer in layer.objects.compactMap{item in
        guard item.shape != "region-cut" else{return nil}
        let isImage=item.kind=="image" && item.imageBase64 != nil
        let importedVector=item.advancedAssetKind=="svg" && !isImage
        guard isImage || importedVector else{return nil}
        let name=item.advancedAssetName ?? (isImage ? "Imported image "+String(item.id.prefix(7)):"SVG vector "+String(item.id.prefix(7)))
        return ImportAsset(id:item.id,name:name,kind:importedVector ? "svg":item.advancedAssetKind ?? "image",object:item,layerId:layer.id)
    }}}
    private var selectedAsset:ImportAsset?{assets.first{$0.id==selectedAssetId}}
    private var selectedAssetIndex:Int?{assets.firstIndex{$0.id==selectedAssetId}}
    var body:some View{
        ZStack{
            if paper && !paperFullTools{paperImportExportPage}else{
            HStack(spacing:metrics.gap){
                if layout.left{importPanel.frame(width:metrics.x(321))}
                VStack(spacing:metrics.gap){HStack(spacing:metrics.gap){assetLibrary.frame(width:metrics.x(342));previewPanel.frame(maxWidth:.infinity)}.frame(maxHeight:.infinity);if layout.bottom{queuePanel.frame(height:max(106,metrics.height*0.34))}}.frame(maxWidth:.infinity,maxHeight:.infinity)
                if layout.right{exportPanel.frame(width:metrics.x(361))}
            }.background(modern.background).foregroundStyle(modern.ink)
            }
            if sourceDialog{sourceOverlay}
            if libraryDialog{libraryOverlay}
            if exportAdvanced{advancedOverlay}
            if showRecognized{scanOverlay}
            if busy{Color.black.opacity(0.35).ignoresSafeArea();ProgressView("Working with actual files…").padding(15).modifier(ModernStudioPlate(radius:14))}
            if !message.isEmpty{VStack{Spacer();Text(message).font(.caption).padding(10).modifier(ModernStudioPlate(radius:9)).padding(8).accessibilityIdentifier("advanced-import-export-feedback")}.allowsHitTesting(false)}
        }.onAppear{
            syncDimensions();if selectedAssetId==nil{selectedAssetId=assets.last?.id}
            if paper{exportMode=true;paperFPS=doc.advancedAnimationState?.fps ?? 24;if doc.advancedAnimationState != nil{format = .mp4}}
        }.onChange(of:doc.id){_ in useAsset=false;selectedAssetId=assets.last?.id;syncDimensions();paperFPS=doc.advancedAnimationState?.fps ?? 24;paperRange="All frames"}
            .onChange(of:paperExportRequest){_ in if paper{exportMode=true;exportQueue()}}
            .onDisappear{operationGeneration=UUID()}.onChange(of:format){_ in if !resolutionChoices.contains(resolution){syncDimensions()}}.onChange(of:assets){items in if !items.contains(where:{$0.id==selectedAssetId}){selectedAssetId=items.last?.id}}
            .fileImporter(isPresented:$imageImporter,allowedContentTypes:assetKind.contentTypes,allowsMultipleSelection:true){readImages($0)}
            .fullScreenCover(item:$importRoute){route in
                if route == .camera{NativeStudioCamera(onImage:{image in importRoute=nil;prepareCapture(image,scan:false)},onCancel:{importRoute=nil})}
                else{NativeStudioScanner(onScan:{scan in importRoute=nil;prepareScan(scan)},onCancel:{importRoute=nil},onError:{message in importRoute=nil;toast(message)})}
            }
            .sheet(item:$shareBatch,onDismiss:{if let cleanup{try? FileManager.default.removeItem(at:cleanup)};cleanup=nil}){batch in NativeBatchShare(urls:batch.files)}
    }
    private var paperAvailableFormats:[AdvancedOutputFormat]{
        AdvancedOutputFormat.allCases.filter{$0 != .webm || webmAvailable}
    }
    private func paperFormatName(_ value:AdvancedOutputFormat)->String{
        switch value{case .mp4:return "MP4 video";case .webm:return "WebM video";case .gif:return "GIF animation";default:return value.title}
    }
    private var paperRangeChoices:[String]{doc.advancedAnimationState != nil ? ["All frames","Current scene"]:["All frames","Current frame"]}
    private var paperImportExportPage:some View{
        PaperAdvancedColumns(engine:$engine,page:.importExport,onPage:onPageChange,onClose:onClose,onMore:onPaperMore,showLeft:layout.left,showRight:layout.right,center:{
            VStack(alignment:.leading,spacing:4){
                PaperModernZoom(value:paperZoom){paperExportPreview}
                    .frame(maxHeight:.infinity)
                if exportMode{
                    HStack{
                        PaperCopy(value:useAsset ? (selectedAsset?.name ?? "No selected image"):doc.title,size:15,bold:true,color:p.text).lineLimit(1)
                        Spacer(minLength:4)
                        PaperCopy(value:paperExportMetadata,size:12,color:p.secondary).lineLimit(1).minimumScaleFactor(0.72)
                    }.accessibilityIdentifier("paper-export-metadata")
                }else{
                    Button("Show current drawing"){selectedAssetId=nil;useAsset=false;syncDimensions()}.font(GrapseePaperTypography.font(13,bold:true))
                        .frame(minHeight:44).accessibilityIdentifier("advanced-import-preview-drawing")
                }
            }.padding(.horizontal,18).padding(.vertical,10)
        },inspector:{
            ScrollView(.vertical,showsIndicators:false){
                VStack(alignment:.leading,spacing:0){
                    PaperAdvancedSegments(items:[false,true],selection:exportMode,title:{$0 ? "Export":"Import"},
                        id:{$0 ? "paper-export-mode":"paper-import-mode"},choose:{exportMode=$0})
                    if exportMode{paperExportControls}else{paperImportControls}
                    DisclosureGroup(isExpanded:$paperMore){
                        if exportMode{exportPanel.frame(minHeight:280);queuePanel.frame(minHeight:160)}
                        else{importPanel.frame(minHeight:280);assetLibrary.frame(minHeight:200)}
                    }label:{PaperCopy(value:exportMode ? "More export options":"More import options",size:13,bold:true,color:p.secondary).frame(minHeight:44)}
                    .accessibilityIdentifier("paper-import-export-more")
                }.padding(.horizontal,18).padding(.vertical,15)
            }.accessibilityIdentifier("advanced-export-settings")
        })
    }
    private var paperExportPreview:some View{
        GeometryReader{geo in
            let aspect=CGFloat(doc.width)/CGFloat(max(1,doc.height))
            let width=min(max(1,geo.size.width*0.84),max(1,geo.size.height-8)*aspect)
            let height=width/max(0.01,aspect)
            ZStack{
                p.surface
                if exportMode && useAsset && selectedAsset==nil{
                    PaperCopy(value:"The selected image is unavailable. Choose an available raster image.",size:13,color:p.secondary)
                        .accessibilityIdentifier("paper-export-asset-preview-failure")
                }else if (!exportMode || useAsset),let selectedAsset{
                    PaperImportedAssetPreview(asset:selectedAsset,exportFormat:exportMode && useAsset ? format:nil,transparent:transparency)
                }else{
                    PaperExportDocumentPreview(document:doc,exportFormat:exportMode ? format:nil,transparent:transparency,preserveLayers:preserveLayers)
                }
            }.frame(width:width,height:height).clipShape(RoundedRectangle(cornerRadius:5))
                .frame(maxWidth:.infinity,maxHeight:.infinity)
        }.accessibilityElement(children:.contain)
            .accessibilityIdentifier("paper-export-preview")
    }
    private var paperExportMetadata:String{
        if useAsset{return selectedAsset.map{assetInfo($0)} ?? "No available raster source"}
        if format.animation{
            if let state=paperTimeline(){return "\(state.scenes.reduce(0){$0+$1.clips.count}) frames · \(state.fps) fps"}
            return "\(doc.frames.count) frames"
        }
        return "\(doc.width) × \(doc.height) px"
    }
    private var paperExportControls:some View{
        VStack(alignment:.leading,spacing:0){
            PaperAdvancedMenu(title:"Format",items:paperAvailableFormats,selection:format,label:paperFormatName,id:"paper-export-format",choose:{value in
                format=value
                if format.animation{useAsset=false;syncDimensions()}
            })
            PaperAdvancedMenu(title:"Resolution",items:resolutionChoices,selection:resolution,
                label:{value in paperResolutionName(value)},id:"advanced-export-resolution",choose:chooseResolution)
            if resolution=="Custom"{HStack{integerField("W",$width,id:"advanced-export-width");integerField("H",$height,id:"advanced-export-height")}}
            if format.animation{
                PaperAdvancedMenu(title:"Frame rate",items:AdvancedAnimationState.allowedFps,selection:paperFPS,label:{"\($0) fps"},id:"paper-export-fps",choose:{paperFPS=$0})
                PaperAdvancedMenu(title:"Range",items:paperRangeChoices,selection:paperRangeChoices.contains(paperRange) ? paperRange:"All frames",label:{$0},id:"paper-export-range",choose:{paperRange=$0})
            }
            PaperAdvancedPrimary(title:queue.isEmpty ? (format == .mp4 || format == .webm ? "Export video":format.animation ? "Export animation":"Export "+format.title):"Export \(queue.count) items",
                id:"advanced-export-submit",disabled:busy){exportQueue()}
            if !receipt.isEmpty{PaperCopy(value:receipt,size:11,color:p.secondary).accessibilityIdentifier("advanced-export-receipt")}
        }
    }
    private func paperResolutionName(_ value:String)->String{
        if value==resolution{return "\(width) × \(height)"}
        switch value{case "Original":return "\(doc.width) × \(doc.height) (original)"
        case "1080p":return "1920 × 1080"
        case "4K":return "3840 × 2160"
        default:return value}
    }
    private var paperImportControls:some View{
        VStack(alignment:.leading,spacing:4){
            PaperAdvancedPrimary(title:"Import from Files",id:"paper-import-files",disabled:busy){sourceDialog=true}
            Button("Import image"){chooseAssets(.image)}.frame(minHeight:44).accessibilityIdentifier("paper-import-image")
            Button("Import SVG"){onNativeImport("svg")}.frame(minHeight:44).accessibilityIdentifier("paper-import-svg")
            Button("Import PSD"){onNativeImport("psd")}.frame(minHeight:44).accessibilityIdentifier("paper-import-psd")
            Button("Existing assets"){libraryDialog=true}.frame(minHeight:44).accessibilityIdentifier("paper-import-assets")
            if let selectedAsset{PaperCopy(value:selectedAsset.name,size:13,bold:true,color:p.text)}
        }
    }
    /// Use an immutable validated export-only timeline. Neither selecting FPS
    /// nor selecting a range mutates the drawing, its frames or undo history.
    private func paperTimeline()->AdvancedAnimationState?{
        if var timeline=doc.advancedAnimationState{
            if paperRange=="Current scene",let scene=timeline.activeScene{
                timeline.scenes=[scene];timeline.playheadMs=min(timeline.playheadMs,scene.durationMs)
            }
            timeline.fps=paperFPS
            return timeline.isValid ? timeline:nil
        }
        let frames=paperRange=="Current frame" ? [doc.activeFrame]:doc.frames
        var start=0
        let clips=frames.map{frame in
            defer{start+=frame.durationMs}
            return AdvancedFrameClip(frameId:frame.id,startMs:start,durationMs:frame.durationMs)
        }
        guard start>0 else{return nil}
        let scene=AdvancedAnimationScene(name:"Export",durationMs:start,clips:clips)
        let state=AdvancedAnimationState(scenes:[scene],activeSceneId:scene.id,fps:paperFPS)
        return state.isValid ? state:nil
    }
    private var importPanel:some View{
        ModernStudioPanel(metrics:metrics,id:"advanced-import-panel",padding:10){VStack(alignment:.leading,spacing:7){
            HStack(spacing:4){ModernStudioButton(title:"Import",metrics:metrics,selected:!exportMode,id:"advanced-io-tab-import"){exportMode=false};ModernStudioButton(title:"Export",metrics:metrics,selected:exportMode,id:"advanced-io-tab-export"){exportMode=true}}
            Text(exportMode ? "Choose Export Source":"Import Assets").font(.headline)
            Text(exportMode ? "Queue your actual drawing or a local imported image.":"Bring local files, references and resources into your project.").font(.caption).foregroundStyle(modern.secondary)
            ScrollView(.vertical,showsIndicators:true){VStack(spacing:5){
                if exportMode{
                    actionCard("Current drawing","Actual editable project",icon:"doc",id:"advanced-export-source-drawing"){useAsset=false;syncDimensions()}
                    actionCard("Selected asset","Original imported image object",icon:"photo",id:"advanced-export-source-asset"){if selectedAsset?.object.imageBase64 != nil{useAsset=true;syncDimensions()}else{toast("Choose an actual imported image first")}}
                    actionCard("Add to export queue","Snapshots the selected source",icon:"plus",id:"advanced-export-add-source"){addJob()}
                }else{
                    actionCard("From Device","Images, documents, SVG, PSD, projects",icon:"folder",id:"advanced-import-device"){sourceDialog=true}
                    actionCard("From Cloud","Choose a provider in iOS Files",icon:"cloud",id:"advanced-import-cloud"){sourceDialog=true}
                    actionCard("From Camera","Capture a real image",icon:"camera",id:"advanced-import-camera"){
                        if UIImagePickerController.isSourceTypeAvailable(.camera){importRoute = .camera}else{toast("Camera is unavailable on this device")}
                    }
                    actionCard("From Scan / OCR","Scan a document and read text",icon:"doc.viewfinder",id:"advanced-import-scan"){
                        if VNDocumentCameraViewController.isSupported{importRoute = .scan}else{toast("Document camera is unavailable on this device")}
                    }
                    actionCard("From Clipboard","Paste image or supported SVG",icon:"doc.on.clipboard",id:"advanced-import-clipboard"){pasteClipboard()}
                    actionCard("From Library","Brushes, textures, stamps, shapes, local 3D preview",icon:"photo.on.rectangle",id:"advanced-import-library"){libraryDialog=true}
                }
                Image("advanced_modern_import_lantern").resizable().scaledToFit().accessibilityHidden(true).allowsHitTesting(false)
            }}
        }}
    }
    private func actionCard(_ title:String,_ subtitle:String,icon:String,id:String,action:@escaping()->Void)->some View{Button(action:action){HStack(spacing:7){Image(systemName:icon).font(.system(size:metrics.font(27,floor:17))).foregroundStyle(modern.highlight).frame(width:max(32,metrics.x(49)),height:max(36,metrics.x(54)));VStack(alignment:.leading,spacing:3){Text(title).font(.system(size:metrics.font(19,floor:12),weight:.semibold));Text(subtitle).font(.system(size:metrics.font(14,floor:10))).foregroundStyle(modern.secondary).lineLimit(2)};Spacer(minLength:1);Image(systemName:"chevron.right").font(.caption)}.padding(5).frame(minHeight:metrics.hit(66)).modifier(ModernStudioPlate(radius:10)).contentShape(Rectangle())}.accessibilityIdentifier(id)}
    private var assetLibrary:some View{
        ModernStudioPanel(metrics:metrics,id:"advanced-imported-assets",padding:8){VStack(alignment:.leading,spacing:6){HStack{Text("Imported Assets (\(assets.count))").font(.headline).lineLimit(1).minimumScaleFactor(0.7);Spacer();ModernStudioIcon(icon:queueGrid ? "square.grid.2x2":"list.bullet",label:"Change asset list layout",id:"advanced-assets-layout",metrics:metrics){queueGrid.toggle()};ModernStudioIcon(icon:"plus",label:"Import assets",id:"advanced-import-assets-add",metrics:metrics){sourceDialog=true}};ModernStudioRule();ScrollView(.vertical,showsIndicators:true){if queueGrid{LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:6){ForEach(assets){item in assetCard(item)}}}else{LazyVStack(spacing:4){ForEach(assets){item in assetCard(item)}}};if assets.isEmpty{VStack(spacing:8){Image(systemName:"folder").font(.system(size:33)).foregroundStyle(modern.secondary);Text("No imported assets yet").font(.caption);ModernStudioButton(title:"Choose Files",icon:"plus",metrics:metrics,selected:true,id:"advanced-import-empty"){sourceDialog=true}}.padding(8)}}}}
    }
    private func assetCard(_ item:ImportAsset)->some View{Button{selectedAssetId=item.id;useAsset=false}label:{VStack(alignment:.leading,spacing:4){ImportedAssetPreview(asset:item,document:doc).frame(height:max(55,metrics.x(queueGrid ? 108:72))).modifier(ModernStudioPlate(selected:item.id==selectedAssetId,radius:9));Text(item.name).font(.system(size:metrics.font(15,floor:10))).lineLimit(1).minimumScaleFactor(0.65);Text(item.kind.uppercased()).font(.caption2).foregroundStyle(modern.secondary)}.padding(4).modifier(ModernStudioPlate(selected:item.id==selectedAssetId,radius:9))}.accessibilityIdentifier("advanced-import-asset-"+item.id).accessibilityAddTraits(item.id==selectedAssetId ? .isSelected:[])}
    private var previewPanel:some View{
        ModernStudioPanel(metrics:metrics,id:"advanced-asset-preview",padding:8){VStack(alignment:.leading,spacing:5){HStack{Text(selectedAsset?.name ?? doc.title).font(.headline).lineLimit(1).minimumScaleFactor(0.68);Spacer(minLength:2);Text(selectedAsset.map{assetInfo($0)} ?? "\(doc.width) × \(doc.height) px").font(.caption2).foregroundStyle(modern.secondary).lineLimit(1).minimumScaleFactor(0.65)};ZStack{modern.background;if let selectedAsset{ImportedAssetPreview(asset:selectedAsset,document:doc)}else{StudioDocumentPreview(document:doc)}}.clipShape(RoundedRectangle(cornerRadius:10)).frame(maxWidth:.infinity,maxHeight:.infinity).overlay(alignment:.center){HStack{ModernStudioIcon(icon:"chevron.left",label:"Previous asset",id:"advanced-import-preview-prev",metrics:metrics,disabled:assets.count<2){navigateAsset(-1)};Spacer();ModernStudioIcon(icon:"chevron.right",label:"Next asset",id:"advanced-import-preview-next",metrics:metrics,disabled:assets.count<2){navigateAsset(1)}}.padding(4)};ScrollView(.horizontal,showsIndicators:false){HStack(spacing:4){ForEach(assets){item in Button{selectedAssetId=item.id}label:{ImportedAssetPreview(asset:item,document:doc).frame(width:max(44,metrics.x(67)),height:max(36,metrics.x(49))).modifier(ModernStudioPlate(selected:item.id==selectedAssetId,radius:6))}.accessibilityIdentifier("advanced-import-preview-thumb-"+item.id)}}};ModernStudioButton(title:"Use current drawing instead",icon:"doc",metrics:metrics,id:"advanced-import-preview-drawing"){selectedAssetId=nil;useAsset=false;syncDimensions()}}}
    }
    private var queuePanel:some View{
        ModernStudioPanel(metrics:metrics,id:"advanced-export-queue",padding:8){VStack(spacing:5){HStack{Label("Batch Export Queue (\(queue.count))",systemImage:"square.3.layers.3d").font(.headline);Spacer(minLength:2);ModernStudioButton(title:"Add Item",icon:"plus",metrics:metrics,selected:true,id:"advanced-export-queue-add"){addJob()}.frame(width:max(72,metrics.x(117)));ModernStudioButton(title:"Remove All",icon:"trash",metrics:metrics,id:"advanced-export-queue-clear",disabled:queue.isEmpty){queue=[];receipt=""}.frame(width:max(74,metrics.x(122)))};ModernStudioRule();ScrollView(.vertical,showsIndicators:true){VStack(spacing:4){ForEach(queue){job in queueRow(job)};if queue.isEmpty{Text("Queue an actual source with its chosen export settings.").font(.caption).foregroundStyle(modern.secondary)}};if !receipt.isEmpty{Text(receipt).font(.caption2).foregroundStyle(modern.highlight).accessibilityIdentifier("advanced-export-receipt")}}}}
    }
    private func queueRow(_ job:ExportJob)->some View{HStack(spacing:5){Image(systemName:job.format.icon).foregroundStyle(modern.highlight);Text(job.title).font(.caption).lineLimit(1);Spacer(minLength:2);Text("\(job.plan.encodedWidth) × \(job.plan.encodedHeight)").font(.caption2);Image(systemName:"arrow.right").font(.caption2);Text(job.format.title).font(.caption).padding(4).modifier(ModernStudioPlate(selected:true,radius:5));Text(job.format == .jpg ? "\(Int(job.quality*100))%":"Snapshot").font(.caption2);ModernStudioIcon(icon:"xmark",label:"Remove queue item",id:"advanced-export-queue-remove-"+job.id.uuidString,metrics:metrics){queue.removeAll{$0.id==job.id}}}.padding(5).modifier(ModernStudioPlate(radius:7))}
    private var exportPanel:some View{
        ModernStudioPanel(metrics:metrics,id:"advanced-export-settings",padding:10){VStack(alignment:.leading,spacing:6){Text("Export Settings").font(.headline);ScrollView(.vertical,showsIndicators:true){VStack(alignment:.leading,spacing:8){Text("Format").font(.caption.weight(.semibold));formatGrid;ModernStudioRule();Text("Resolution").font(.caption.weight(.semibold));ModernStudioMenu(title:"",values:resolutionChoices,selection:resolution,label:{$0},metrics:metrics,id:"advanced-export-resolution"){chooseResolution($0)};HStack(spacing:4){integerField("W",$width,id:"advanced-export-width");integerField("H",$height,id:"advanced-export-height")}.disabled(resolution=="Original" || resolution.hasPrefix("Fit "));if format.animation{Text("Animation preserves aspect ratio; MP4 and available WebM may pad odd dimensions by one pixel. Choose an explicit fit size if the original exceeds 2048 px.").font(.caption2).foregroundStyle(modern.secondary)};Text("Colour Profile").font(.caption.weight(.semibold));Label("sRGB · native export",systemImage:"circle.grid.cross").font(.caption).padding(6).modifier(ModernStudioPlate(radius:8));if format == .png || format == .jpg{ModernStudioToggle(title:"Embed sRGB ICC profile",value:$embedColourProfile,id:"advanced-export-embed-colour-profile")};if format == .jpg{ModernStudioValue(title:"Quality",value:$quality,range:0.1...1,step:0.01,metrics:metrics,id:"advanced-export-quality",scale:100)}else{Text("Lossless or native format quality").font(.caption2).foregroundStyle(modern.secondary)};if format == .psd{ModernStudioToggle(title:"Preserve editable PSD layers",value:$preserveLayers,id:"advanced-export-preserve-layers")};if format == .png || format == .svg{ModernStudioToggle(title:"Transparent background",value:$transparency,id:"advanced-export-transparent")};ModernStudioButton(title:"Advanced Options",icon:"slider.horizontal.3",metrics:metrics,id:"advanced-export-advanced"){exportAdvanced=true};Text(useAsset ? "Source: selected image":"Source: current drawing").font(.caption2).foregroundStyle(modern.secondary)}};ModernStudioButton(title:queue.isEmpty ? "Export Current Source":"Export \(queue.count) Items",icon:"square.and.arrow.up",metrics:metrics,selected:true,id:"advanced-export-submit",disabled:busy){exportQueue()};ModernStudioButton(title:"Add to Batch Queue",icon:"plus",metrics:metrics,id:"advanced-export-add-item",disabled:queue.count>=8){addJob()}}}
    }
    private var formatGrid:some View{LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:4),count:3),spacing:4){ForEach(AdvancedOutputFormat.allCases){item in Button{if item == .webm && !webmAvailable{toast("WebM requires an available native encoder; choose MP4, GIF or PNG sequence")}else{format=item}}label:{VStack(spacing:3){Image(systemName:item.icon).font(.system(size:metrics.font(27,floor:15))).foregroundStyle(modern.highlight);Text(item.title).font(.system(size:metrics.font(15,floor:10),weight:.semibold)).lineLimit(1).minimumScaleFactor(0.6);Text(formatSubtitle(item)).font(.caption2).lineLimit(1).minimumScaleFactor(0.6)}.frame(maxWidth:.infinity,minHeight:metrics.hit(66)).padding(3).modifier(ModernStudioPlate(selected:format==item,radius:9))}.accessibilityIdentifier("advanced-export-format-"+item.rawValue)};Button{format = .svg;toast("Illustrator interchange uses real SVG. Proprietary .ai is not generated.")}label:{VStack(spacing:3){Image(systemName:"point.topleft.down.curvedto.point.bottomright.up").foregroundStyle(modern.highlight);Text("AI / SVG").font(.caption.weight(.semibold));Text("Interchange").font(.caption2)}.frame(maxWidth:.infinity,minHeight:metrics.hit(66)).modifier(ModernStudioPlate(radius:9))}.accessibilityIdentifier("advanced-export-format-ai-interchange")}}
    private func formatSubtitle(_ value:AdvancedOutputFormat)->String{switch value{case .png:return "Lossless";case .jpg:return "Smaller image";case .svg:return "Vector / raster";case .psd:return "Layers";case .pdf:return "Document";case .gdraw:return "Editable";case .gif,.mp4:return "Animation";case .webm:return webmAvailable ? "Native video":"Encoder unavailable";case .pngSequence:return "Frames"}}
    private var sourceOverlay:some View{ZStack{Color.black.opacity(0.55).ignoresSafeArea().onTapGesture{sourceDialog=false};VStack(alignment:.leading,spacing:9){HStack{Text("Choose import format").font(.headline);Spacer();ModernStudioIcon(icon:"xmark",label:"Close",id:"advanced-import-source-close",metrics:metrics){sourceDialog=false}};Text("Files uses accessible device and document providers. PDF/compatible Illustrator pages become images; OBJ becomes a geometry-only 2D preview.").font(.caption);ScrollView(.vertical){VStack(spacing:6){ModernStudioButton(title:"Image files",icon:"photo",metrics:metrics,id:"advanced-import-images"){sourceDialog=false;chooseAssets(.image)};ModernStudioButton(title:"Editable SVG",icon:"point.topleft.down.curvedto.point.bottomright.up",metrics:metrics,id:"advanced-import-svg"){sourceDialog=false;onNativeImport("svg")};ModernStudioButton(title:"PDF / PDF-compatible Illustrator",icon:"doc.richtext",metrics:metrics,id:"advanced-import-pdf"){sourceDialog=false;chooseAssets(.pdf)};ModernStudioButton(title:"OBJ local 2D preview",icon:"cube",metrics:metrics,id:"advanced-import-obj"){sourceDialog=false;chooseAssets(.obj)};ModernStudioButton(title:"Layered Photoshop PSD",icon:"square.3.layers.3d",metrics:metrics,id:"advanced-import-psd"){sourceDialog=false;onNativeImport("psd")};ModernStudioButton(title:"Grapsee editable project",icon:"doc",metrics:metrics,id:"advanced-import-gdraw"){sourceDialog=false;onNativeImport("project")}}}}.padding(16).frame(maxHeight:metrics.height*0.82).frame(width:min(430,metrics.width*0.55)).modifier(ModernStudioPlate(radius:18)).accessibilityAddTraits(.isModal)}}
    private var advancedOverlay:some View{ZStack{Color.black.opacity(0.55).ignoresSafeArea().onTapGesture{exportAdvanced=false};VStack(alignment:.leading,spacing:8){HStack{Text("Advanced Export Options").font(.headline);Spacer();ModernStudioIcon(icon:"xmark",label:"Close",id:"advanced-export-options-close",metrics:metrics){exportAdvanced=false}};Text("Raster output is normalized sRGB. SVG may contain raster layers where vector rendering is not lossless. Editable PSD is supported for compatible RGB 8-bit layers. Gdraw preserves native content. Animation export uses real scene timing and supported codec limits.").font(.caption);ModernStudioToggle(title:"Use selected imported image",value:Binding(get:{useAsset},set:{value in if !value || selectedAsset?.object.imageBase64 != nil{useAsset=value;syncDimensions()}else{toast("Select an imported raster asset first")}}),id:"advanced-export-use-asset");ModernStudioButton(title:"Done",icon:"checkmark",metrics:metrics,selected:true,id:"advanced-export-options-done"){exportAdvanced=false}}.padding(15).frame(width:min(430,metrics.width*0.6)).modifier(ModernStudioPlate(radius:18)).accessibilityAddTraits(.isModal)}}
    private var scanOverlay:some View{ZStack{Color.black.opacity(0.55).ignoresSafeArea().onTapGesture{showRecognized=false};VStack(alignment:.leading,spacing:8){HStack{Text("Scan result").font(.headline);Spacer();ModernStudioIcon(icon:"xmark",label:"Close",id:"advanced-scan-close",metrics:metrics){showRecognized=false}};if let text=recognizedText,!text.isEmpty{ScrollView{Text(text).font(.caption)}.frame(maxHeight:100);ModernStudioButton(title:"Insert recognized text",icon:"textformat",metrics:metrics,selected:true,id:"advanced-scan-insert-text"){if engine.insertText(text){showRecognized=false;toast("Recognized text inserted as editable text")}else{toast("Text could not be inserted")}}}else{Text("No text recognized in this image.").font(.caption)};ModernStudioButton(title:"Insert \(capturedScan.count) scanned page(s)",icon:"photo",metrics:metrics,id:"advanced-scan-insert-image"){if !capturedScan.isEmpty{insertImages(capturedScan);showRecognized=false}}}.padding(15).frame(width:min(460,metrics.width*0.61)).modifier(ModernStudioPlate(radius:18)).accessibilityAddTraits(.isModal)}}
    private var libraryOverlay:some View{
        ZStack{Color.black.opacity(0.55).ignoresSafeArea().onTapGesture{libraryDialog=false}
            VStack(spacing:8){HStack{Text("Local creative resources").font(.headline);Spacer();ModernStudioIcon(icon:"xmark",label:"Close",id:"advanced-import-library-close",metrics:metrics){libraryDialog=false}}
                ModernStudioButton(title:"Brush library",icon:"paintbrush",metrics:metrics,id:"advanced-import-library-brushes"){libraryDialog=false;onPageChange(.brushLibrary)}
                ModernStudioButton(title:"Textures and stamps",icon:"leaf",metrics:metrics,id:"advanced-import-library-materials"){libraryDialog=false;onPageChange(.materials)}
                ModernStudioButton(title:"Editable shapes",icon:"square.on.circle",metrics:metrics,id:"advanced-import-library-shapes"){libraryDialog=false;onPageChange(.shapes)}
                ModernStudioButton(title:"Local OBJ 2D preview",icon:"cube",metrics:metrics,id:"advanced-import-library-obj"){libraryDialog=false;chooseAssets(.obj)}
                Text("Geometry-only OBJ files are rendered off-line. No 3D model editing or external materials.").font(.caption2).foregroundStyle(modern.secondary)
            }.padding(15).frame(width:min(440,metrics.width*0.6)).modifier(ModernStudioPlate(radius:14)).accessibilityAddTraits(.isModal)
        }
    }
    private func chooseAssets(_ kind:LocalAssetKind){assetKind=kind;imageImporter=true}
    private func readImages(_ result:Result<[URL],Error>){
        guard case .success(let urls)=result,!urls.isEmpty else{return}
        guard urls.count<=8 else{toast("Choose at most eight files per import");return}
        let snapshot=doc,kind=assetKind;busy=true
        Task{@MainActor in
            defer{busy=false}
            do{
                let prepared=try await Task.detached(priority:.userInitiated){
                    var result:[NormalizedStudioImage]=[]
                    for url in urls{
                        let permitted=url.startAccessingSecurityScopedResource();defer{if permitted{url.stopAccessingSecurityScopedResource()}}
                        let props=try url.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey])
                        let limit=kind == .obj ? 4*1024*1024:32*1024*1024
                        guard props.isRegularFile==true,let size=props.fileSize,(1...limit).contains(size)else{throw CocoaError(.fileReadTooLarge)}
                        let bytes=try Data(contentsOf:url,options:.mappedIfSafe)
                        guard bytes.count<=limit else{throw CocoaError(.fileReadTooLarge)}
                        switch kind{
                        case .image:result.append(try NativeAssetCodec.normalize(data:bytes,name:url.lastPathComponent,kind:"image",ocr:false))
                        case .pdf:result.append(contentsOf:try NativeAssetCodec.pdfPages(bytes,name:url.lastPathComponent,remaining:8-result.count))
                        case .obj:result.append(try NativeAssetCodec.objPreview(bytes,name:url.lastPathComponent))
                        }
                        guard result.count<=8 else{throw DrawingGeometryError.invalid("Import at most eight image or document pages at once; no partial import was made.")}
                    }
                    return result
                }.value
                guard doc==snapshot else{toast("Drawing changed while importing. Try again.");return}
                insertImages(prepared)
            }catch{toast((error as? LocalizedError)?.errorDescription ?? "Choose valid local files within the size limits. Nothing was imported.")}
        }
    }
    private func prepareCapture(_ image:UIImage,scan:Bool,sourceKind:String?=nil){guard let data=image.jpegData(compressionQuality:0.93)else{toast("Image could not be read");return};let snapshot=doc;busy=true;Task{@MainActor in defer{busy=false};do{let value=try await Task.detached(priority:.userInitiated){try NativeAssetCodec.normalize(data:data,name:scan ? "Scanned document":sourceKind=="clipboard" ? "Clipboard image":"Camera capture",kind:sourceKind ?? (scan ? "scan":"camera"),ocr:scan)}.value;guard doc==snapshot else{toast("Drawing changed while preparing capture. Try again.");return};if scan{capturedScan=[value];recognizedText=value.recognizedText;showRecognized=true}else{insertImages([value])}}catch{toast("Capture could not be normalized")}}}
    private func prepareScan(_ scan:[Data]){
        guard !scan.isEmpty,scan.count<=8 else{toast("Scan at most eight pages per import");return}
        let snapshot=doc;busy=true
        Task{@MainActor in
            defer{busy=false}
            do{
                let values=try await Task.detached(priority:.userInitiated){
                    try scan.enumerated().map{index,data in try NativeAssetCodec.normalize(data:data,name:"Scanned page "+String(index+1),kind:"scan",ocr:true)}
                }.value
                guard doc==snapshot else{toast("Drawing changed while preparing scan. Try again.");return}
                capturedScan=values
                recognizedText=String(values.compactMap(\.recognizedText).filter{!$0.isEmpty}.joined(separator:"\n\n").prefix(10_000))
                showRecognized=true
            }catch{toast("Scan could not be normalized; no page was imported")}
        }
    }
    private func pasteClipboard(){if let image=UIPasteboard.general.image{prepareCapture(image,scan:false,sourceKind:"clipboard");return};if let text=UIPasteboard.general.string,text.trimmingCharacters(in:.whitespacesAndNewlines).hasPrefix("<svg") || text.hasPrefix("<?xml"){
        let snapshot=doc;busy=true;Task{@MainActor in defer{busy=false};do{let data=Data(text.utf8);guard data.count<=2*1024*1024 else{throw CocoaError(.fileReadTooLarge)};let objects=try await Task.detached(priority:.userInitiated){try DrawingSVGImport.editableObjects(data,canvasWidth:snapshot.width,canvasHeight:snapshot.height)}.value;guard doc==snapshot else{toast("Drawing changed while importing clipboard");return};if let objects,!objects.isEmpty{let stamped=objects.map{object in var copy=object;copy.advancedAssetName="Clipboard SVG";copy.advancedAssetKind="svg";return copy};if engine.insertObjects(stamped){toast("Editable SVG inserted")}else{toast(engine.lastError ?? "SVG could not be inserted")}}else{toast("Clipboard SVG is not supported as editable geometry. Import the file to use its supported raster fallback.")}}catch{toast("Clipboard SVG could not be read")}}
        }else{toast("Clipboard has no supported image or SVG")}}
    private func insertImages(_ values:[NormalizedStudioImage]){
        let w=Double(doc.width),h=Double(doc.height);var objects:[DrawingObject]=[]
        for value in values{let scale=min(w*0.7/Double(value.width),h*0.7/Double(value.height)),nx=Double(value.width)*scale/w,ny=Double(value.height)*scale/h;var object=DrawingObject(kind:"image",toolId:"import.image",points:[.init(x:(1-nx)/2,y:(1-ny)/2),.init(x:(1+nx)/2,y:(1+ny)/2)],imageBase64:value.bytes.base64EncodedString());object.advancedAssetName=value.name;object.advancedAssetKind=value.kind;objects.append(object)}
        if !objects.isEmpty,engine.insertObjects(objects){selectedAssetId=objects.last?.id;toast("\(objects.count) actual image assets imported. Undo is available.")}else{toast(engine.lastError ?? "Images could not be imported; unlock/show the layer or reduce document size")}
    }
    private func navigateAsset(_ delta:Int){guard !assets.isEmpty else{return};let index=selectedAssetIndex ?? 0;selectedAssetId=assets[(index+delta+assets.count)%assets.count].id;if useAsset{syncDimensions()}}
    private func assetInfo(_ item:ImportAsset)->String{if let data=item.object.imageBase64.flatMap({Data(base64Encoded:$0)}),let dimensions=NativeAssetCodec.dimensions(data){return "\(dimensions.0) × \(dimensions.1) · \(data.count/1024) KiB"};return "Editable vector"}
    private func syncDimensions(){if useAsset,let item=selectedAsset,let data=item.object.imageBase64.flatMap({Data(base64Encoded:$0)}),let d=NativeAssetCodec.dimensions(data){width=d.0;height=d.1}else{width=doc.width;height=doc.height};resolution="Original"}
    private var resolutionChoices:[String]{
        format.animation && (paper || doc.advancedAnimationState != nil) ? ["Original","Fit 2048","Fit 1080","Fit 720","Custom"]:["Original","Custom","1080p","4K"]
    }
    private func chooseResolution(_ value:String){
        resolution=value
        switch value{
        case "Original":syncDimensions()
        case "1080p":width=1920;height=1080
        case "4K":width=3840;height=2160
        case "Fit 2048","Fit 1080","Fit 720":
            let side=Int(value.replacingOccurrences(of:"Fit ",with:"")) ?? 720
            let factor=min(1,Double(side)/Double(max(doc.width,doc.height)))
            width=max(1,Int((Double(doc.width)*factor).rounded()));height=max(1,Int((Double(doc.height)*factor).rounded()))
        default:break
        }
    }
    private var webmAvailable:Bool{AdvancedAnimationExportMedia.availableVideoFormats.contains("webm")}
    private func job()->ExportJob?{
        guard format != .webm || webmAvailable else{toast("No linked and available native WebM encoder");return nil}
        let asset=useAsset ? selectedAsset:nil
        if useAsset && asset?.object.imageBase64==nil{toast("Select a supported raster image asset");return nil}
        if asset != nil && !format.raster{toast("Choose PNG, JPG or PDF for a raster asset. Export the drawing for vector/project formats.");return nil}
        let sourceDimensions:(Int,Int)
        if let asset,let bytes=asset.object.imageBase64.flatMap({Data(base64Encoded:$0)}),let dimensions=NativeAssetCodec.dimensions(bytes){sourceDimensions=dimensions}else{sourceDimensions=(doc.width,doc.height)}
        var snapshot=doc
        if paper && format.animation{
            guard let timeline=paperTimeline()else{toast("The chosen frame range or timing is outside supported export limits.");return nil}
            snapshot.advancedAnimationState=timeline
            guard snapshot.isValid else{toast("The export snapshot is not valid.");return nil}
        }
        let timeline=snapshot.advancedAnimationState
        let sampleCount=format.animation ? timeline?.exportSamples(maxFrames:format == .gif ? 120:7200)?.count:nil
        do{
            let plan=try AdvancedExportPlan.make(format:format.rawValue,sourceWidth:sourceDimensions.0,sourceHeight:sourceDimensions.1,requestedWidth:width,requestedHeight:height,preserveLayers:preserveLayers,legacyFrameCount:doc.frames.count,timelineSampleCount:sampleCount,hasTimeline:timeline != nil,layerCount:doc.activeFrame.layers.count,webmAvailable:webmAvailable)
            return ExportJob(title:asset?.name ?? doc.title,document:snapshot,asset:asset,format:format,width:plan.width,height:plan.height,quality:quality,transparent:transparency,preserveLayers:preserveLayers,embedColourProfile:embedColourProfile,plan:plan)
        }catch{toast((error as? LocalizedError)?.errorDescription ?? "Export dimensions could not be validated");return nil}
    }
    private func addJob(){guard queue.count<8,let job=job()else{return};queue.append(job);toast("Immutable export snapshot added")}
    private func exportQueue(){
        let selected=queue.isEmpty ? job().map{[$0]} ?? []:queue
        guard !busy,!selected.isEmpty else{return}
        let generation=operationGeneration
        busy=true
        Task{@MainActor in
            defer{busy=false}
            do{
                let batch=try await Task.detached(priority:.userInitiated){try await NativeBatchExporter.prepare(selected)}.value
                guard generation==operationGeneration else{try? FileManager.default.removeItem(at:batch.directory);return}
                receipt="Rendered \(batch.files.count) actual files · \(batch.byteCount) bytes · "+batch.dimensionReceipts.joined(separator:"; ")
                cleanup=batch.directory;shareBatch=batch
            }catch{if generation==operationGeneration{toast((error as? LocalizedError)?.errorDescription ?? "Export failed; no source artwork was changed")}}
        }
    }
    private func integerField(_ title:String,_ value:Binding<Int>,id:String)->some View{HStack{Text(title).font(.caption2);TextField(title,value:value,format:.number.grouping(.never)).keyboardType(.numberPad).multilineTextAlignment(.trailing).accessibilityIdentifier(id);Text("px").font(.caption2)}.padding(5).modifier(ModernStudioPlate(radius:8))}
    private func toast(_ value:String){message=value;Task{@MainActor in try? await Task.sleep(nanoseconds:2_400_000_000);if message==value{message=""}}}
}

private enum NativeAssetCodec{
    static func dimensions(_ data:Data)->(Int,Int)?{guard let source=CGImageSourceCreateWithData(data as CFData,nil),let props=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],let w=props[kCGImagePropertyPixelWidth] as? NSNumber,let h=props[kCGImagePropertyPixelHeight] as? NSNumber else{return nil};return (w.intValue,h.intValue)}
    static func objPreview(_ data:Data,name:String)throws->NormalizedStudioImage{
        let preview=try AdvancedObjPreview.render(data,width:768,height:768)
        var rgba=Data(capacity:preview.pixels.count*4)
        for pixel in preview.pixels{rgba.append(UInt8((pixel>>16)&255));rgba.append(UInt8((pixel>>8)&255));rgba.append(UInt8(pixel&255));rgba.append(UInt8((pixel>>24)&255))}
        let png=try DrawingStudioRenderer.pngData(raster:DrawingRgbaRaster(width:preview.width,height:preview.height,rgba:rgba))
        return try normalize(data:png,name:boundedDrawingAssetLabel(name,characterLimit:100,suffix:" · OBJ 2D preview"),kind:"3d-render",ocr:false)
    }
    static func pdfPages(_ data:Data,name:String,remaining:Int)throws->[NormalizedStudioImage]{
        guard data.count<=32*1024*1024,data.prefix(5)==Data("%PDF-".utf8),
              let provider=CGDataProvider(data:data as CFData),let document=CGPDFDocument(provider),
              !document.isEncrypted || document.isUnlocked else{
            throw DrawingGeometryError.invalid("Choose an unlocked PDF or PDF-compatible Illustrator file. Proprietary non-PDF AI is not supported.")
        }
        guard document.numberOfPages>0,document.numberOfPages<=remaining else{
            throw DrawingGeometryError.invalid("Import at most eight document pages at once. Split larger PDFs first; no page was imported.")
        }
        var pages:[NormalizedStudioImage]=[]
        for index in 1...document.numberOfPages{
            guard let page=document.page(at:index)else{throw CocoaError(.fileReadCorruptFile)}
            let crop=page.getBoxRect(.cropBox)
            let rotated=abs(page.rotationAngle)%180==90
            let declaredWidth=rotated ? crop.height:crop.width,declaredHeight=rotated ? crop.width:crop.height
            guard declaredWidth.isFinite,declaredHeight.isFinite,declaredWidth>0,declaredHeight>0 else{throw CocoaError(.fileReadCorruptFile)}
            let displayScale=min(1600/max(declaredWidth,declaredHeight),2)
            let width=max(1,Int((declaredWidth*displayScale).rounded())),height=max(1,Int((declaredHeight*displayScale).rounded()))
            guard let space=CGColorSpace(name:CGColorSpace.sRGB),let context=CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:0,space:space,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)else{throw CocoaError(.fileReadCorruptFile)}
            let bounds=CGRect(x:0,y:0,width:width,height:height)
            context.setFillColor(UIColor.white.cgColor);context.fill(bounds)
            context.concatenate(page.getDrawingTransform(.cropBox,rect:bounds,rotate:0,preserveAspectRatio:true))
            context.drawPDFPage(page)
            guard let image=context.makeImage(),let png=UIImage(cgImage:image).pngData()else{throw CocoaError(.fileReadCorruptFile)}
            let title=boundedDrawingAssetLabel(name,characterLimit:90,suffix:" · Page "+String(index)+" (image)")
            pages.append(try normalize(data:png,name:title,kind:"pdf",ocr:false))
        }
        return pages
    }
    static func normalize(data:Data,name:String,kind:String,ocr:Bool)throws->NormalizedStudioImage{
        guard (1...32*1024*1024).contains(data.count),let source=CGImageSourceCreateWithData(data as CFData,nil)else{throw CocoaError(.fileReadCorruptFile)}
        for limit in [1600,1200,900,640,480]{if let cg=CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:limit] as CFDictionary),let bytes=UIImage(cgImage:cg).pngData(),bytes.count<=2*1024*1024{
            var recognized:String?
            if ocr{let request=VNRecognizeTextRequest();request.recognitionLevel = .accurate;request.usesLanguageCorrection=true;let handler=VNImageRequestHandler(cgImage:cg,options:[:]);try? handler.perform([request]);recognized=String((request.results ?? []).compactMap{$0.topCandidates(1).first?.string}.joined(separator:"\n").prefix(10_000))}
            let originalType=CGImageSourceGetType(source).map{String($0)} ?? ""
            let resolvedKind:String
            if kind != "image"{resolvedKind=kind}else if originalType==UTType.jpeg.identifier{resolvedKind="jpeg"}else if originalType==UTType.png.identifier{resolvedKind="png"}else if originalType.contains("heic") || originalType.contains("heif"){resolvedKind="heic"}else if originalType.lowercased().contains("webp"){resolvedKind="webp"}else{resolvedKind="png"}
            let label=kind=="image" && resolvedKind=="png" && originalType != UTType.png.identifier ? boundedDrawingAssetLabel(name,characterLimit:100,suffix:" (normalized PNG)"):boundedDrawingAssetLabel(name,characterLimit:120)
            return NormalizedStudioImage(name:label,kind:resolvedKind,bytes:bytes,width:cg.width,height:cg.height,recognizedText:recognized)
        }};throw CocoaError(.fileReadTooLarge)
    }
}
private struct ImportedAssetPreview:View{
    var modern=ModernStudioAppearance()
    let asset:ImportAsset,document:DrawingDocument
    @State private var image:UIImage?
    var body:some View{ZStack{modern.background;if let image{Image(uiImage:image).resizable().scaledToFit()}else if let vector=asset.object.vectorRegion{VectorRegionPreview(region:vector,fill:asset.object.advancedVectorStyle?.fillColor,stroke:asset.object.advancedVectorStyle?.strokeColor)}else{Image(systemName:"photo").foregroundStyle(modern.secondary)}}.clipped().clipShape(RoundedRectangle(cornerRadius:6)).task(id:asset.object){let raw=asset.object.imageBase64;let bytes=await Task.detached(priority:.utility){raw.flatMap{Data(base64Encoded:$0)}}.value;guard !Task.isCancelled else{return};image=bytes.flatMap{UIImage(data:$0)}}.accessibilityHidden(true)}
}
private struct StudioDocumentPreview:View{
    var modern=ModernStudioAppearance()
    let document:DrawingDocument
    @State private var image:UIImage?
    var body:some View{ZStack{modern.background;if let image{Image(uiImage:image).resizable().scaledToFit()}}.task(id:document){let snapshot=document;let bytes=try? await Task.detached(priority:.utility){try DrawingStudioRenderer.framePreviewData(document:snapshot,frameId:snapshot.activeFrameId,maximumSide:600)}.value;guard !Task.isCancelled else{return};image=bytes.flatMap{UIImage(data:$0)}}.accessibilityHidden(true)}
}
/// Paper preview pixels use the existing export source/rendering rules at a
/// bounded display size. They never change the document or the native encoder.
private enum PaperExportPreviewPixels{
    static func whiteComposite(_ image:CGImage)throws->CGImage{
        guard let space=CGColorSpace(name:CGColorSpace.sRGB),
            let context=CGContext(data:nil,width:image.width,height:image.height,bitsPerComponent:8,bytesPerRow:0,
                space:space,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)else{throw CocoaError(.fileReadCorruptFile)}
        let bounds=CGRect(x:0,y:0,width:CGFloat(image.width),height:CGFloat(image.height))
        // Match the existing raster file exporter: an opaque requested
        // output fills the backdrop white, including originally clear paper.
        context.setFillColor(UIColor.white.cgColor);context.fill(bounds)
        context.interpolationQuality = .high;context.draw(image,in:bounds)
        guard let output=context.makeImage()else{throw CocoaError(.fileWriteUnknown)}
        return output
    }
    static func asset(_ asset:ImportAsset,opaque:Bool)throws->(CGImage,Int,Int){
        guard let raw=asset.object.imageBase64,let bytes=Data(base64Encoded:raw),(24...2097152).contains(bytes.count),
            let source=CGImageSourceCreateWithData(bytes as CFData,[kCGImageSourceShouldCache:false] as CFDictionary),
            let properties=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
            let w=properties[kCGImagePropertyPixelWidth] as? NSNumber,let h=properties[kCGImagePropertyPixelHeight] as? NSNumber,
            (1...4096).contains(w.intValue),(1...4096).contains(h.intValue),
            let image=CGImageSourceCreateThumbnailAtIndex(source,0,[
                kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:false,
                kCGImageSourceThumbnailMaxPixelSize:600,kCGImageSourceShouldCache:true,kCGImageSourceShouldCacheImmediately:true
            ] as CFDictionary),(1...601).contains(image.width),(1...601).contains(image.height)else{throw CocoaError(.fileReadCorruptFile)}
        let scale=min(1,600.0/Double(max(w.intValue,h.intValue)))
        let expectedW=max(1,Int((Double(w.intValue)*scale).rounded())),expectedH=max(1,Int((Double(h.intValue)*scale).rounded()))
        guard abs(image.width-expectedW)<=1,abs(image.height-expectedH)<=1 else{throw CocoaError(.fileReadCorruptFile)}
        // The real exporter reads raw first-image pixels, never EXIF display
        // rotation; the bounded preview follows the same orientation.
        return (opaque ? try whiteComposite(image):image,w.intValue,h.intValue)
    }
}

/// Paper export preview uses the actual decoded current-document rendering.
/// Animation formats sample real scene time; static formats sample the active
/// frame. The existing transparency/raster backdrop choice is also respected.
private struct PaperExportDocumentPreview:View{
    let document:DrawingDocument
    let exportFormat:AdvancedOutputFormat?
    let transparent:Bool
    let preserveLayers:Bool
    @Environment(\.colorScheme) private var scheme
    @State private var image:UIImage?
    @State private var displayed:Key?
    @State private var generation=UUID()
    @State private var failed=false
    private struct Key:Equatable,Sendable{
        let document:DrawingDocument
        let exportFormat:AdvancedOutputFormat?
        let transparent:Bool
        let preserveLayers:Bool
        var animation:AdvancedAnimationState?{exportFormat?.animation==true ? document.advancedAnimationState:nil}
        var rasterized:Bool{exportFormat?.raster==true || (exportFormat == .psd && !preserveLayers)}
        var opaqueRaster:Bool{rasterized && (exportFormat == .jpg || !transparent)}
        var frameName:String?{
            if let animation{
                guard let scene=animation.activeScene else{return nil}
                let id=scene.frameAt(animation.playheadMs)
                return document.frames.first(where:{$0.id==id})?.name
            }
            return document.activeFrame.name
        }
        var reading:String{
            var value="\(document.title), \(document.width) × \(document.height) pixels"
            if let name=frameName{value += "; "+name}
            if let animation{value += "; \(animation.playheadMs) milliseconds"}
            if (rasterized && transparent && !opaqueRaster) || (exportFormat == .svg && transparent){value += "; Transparent background option"}
            return value
        }
    }
    private var key:Key{.init(document:document,exportFormat:exportFormat,transparent:transparent,preserveLayers:preserveLayers)}
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    var body:some View{
        ZStack{
            p.surface
            if displayed==key,let image{
                Image(uiImage:image).resizable().scaledToFit()
                    .accessibilityLabel("Rendered current drawing")
                    .accessibilityValue(key.reading)
                    .accessibilityIdentifier("paper-export-rendered-image")
            }else if displayed==key && failed{
                PaperCopy(value:"The current drawing could not be previewed.",size:13,color:p.secondary)
                    .accessibilityIdentifier("paper-export-preview-failure")
            }else{ProgressView("Rendering actual drawing…").font(.caption)}
        }.task(id:key){
            guard !Task.isCancelled else{return}
            let snapshot=key,owner=UUID()
            generation=owner
            let worker:Task<CGImage,Error> = Task.detached(priority:.utility){
                try Task.checkCancellation()
                let bytes:Data
                if let animation=snapshot.animation{
                    guard let scene=animation.activeScene else{throw CocoaError(.fileReadCorruptFile)}
                    // Animation previews match the actual playhead with no
                    // display onion. The editable active frame is independent.
                    let rendered=try DrawingStudioRenderer.renderAdvancedAnimation(document:snapshot.document,state:animation,sceneId:scene.id,
                        timeMs:animation.playheadMs,maximumSide:600,onion:false)
                    guard let data=rendered.pngData()else{throw CocoaError(.fileWriteUnknown)}
                    bytes=data
                }else{
                    var source=snapshot.document
                    // SVG exporter explicitly chooses its paper flag; other
                    // raster formats use the actual transparent renderer flag.
                    if snapshot.exportFormat == .svg{source.transparentPaper=snapshot.transparent}
                    bytes=try DrawingStudioRenderer.framePreviewData(document:source,frameId:source.activeFrameId,maximumSide:600,
                        transparent:snapshot.rasterized && snapshot.transparent)
                }
                try Task.checkCancellation()
                guard let decoded=PaperNativePreviewPixels.decode(bytes,maximumSide:600)else{throw CocoaError(.fileReadCorruptFile)}
                try Task.checkCancellation()
                return snapshot.opaqueRaster ? try PaperExportPreviewPixels.whiteComposite(decoded):decoded
            }
            do{
                let result=try await withTaskCancellationHandler(operation:{try await worker.value},onCancel:{worker.cancel()})
                guard !Task.isCancelled,generation==owner else{return}
                image=UIImage(cgImage:result);failed=false;displayed=snapshot
            }catch{
                guard !Task.isCancelled,generation==owner else{return}
                image=nil;failed=true;displayed=snapshot
            }
        }
    }
}

/// A selected imported asset is a separate actual export source, not the
/// drawing's active frame. Only decoded pixels for its current identity and
/// output choice may be presented; the legacy asset grid is unchanged.
private struct PaperImportedAssetPreview:View{
    let asset:ImportAsset
    let exportFormat:AdvancedOutputFormat?
    let transparent:Bool
    @Environment(\.colorScheme) private var scheme
    @State private var image:UIImage?
    @State private var actualSize:CGSize?
    @State private var displayed:Key?
    @State private var generation=UUID()
    @State private var failed=false
    private struct Key:Equatable,Sendable{
        let asset:ImportAsset
        let exportFormat:AdvancedOutputFormat?
        let transparent:Bool
        var rasterAllowed:Bool{exportFormat==nil || exportFormat?.raster==true}
        var opaque:Bool{exportFormat != nil && (exportFormat == .jpg || !transparent)}
    }
    private var key:Key{.init(asset:asset,exportFormat:exportFormat,transparent:transparent)}
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    var body:some View{
        ZStack{
            p.surface
            if !key.rasterAllowed || (exportFormat != nil && asset.object.imageBase64==nil){
                PaperCopy(value:"Choose PNG, JPG or PDF for a supported raster asset.",size:13,color:p.secondary)
            }else if asset.object.imageBase64==nil{
                if let vector=asset.object.vectorRegion{
                    VectorRegionPreview(region:vector,fill:asset.object.advancedVectorStyle?.fillColor,stroke:asset.object.advancedVectorStyle?.strokeColor)
                }else{PaperCopy(value:"This editable asset has no standalone raster preview.",size:13,color:p.secondary)}
            }else if displayed==key,let image,let actualSize{
                Image(uiImage:image).resizable().scaledToFit()
                    .accessibilityLabel("Rendered imported image")
                    .accessibilityValue(asset.name+", \(Int(actualSize.width)) × \(Int(actualSize.height)) pixels"+(exportFormat != nil && transparent && !key.opaque ? "; Transparent background option":""))
                    .accessibilityIdentifier("paper-export-rendered-asset")
            }else if displayed==key && failed{
                PaperCopy(value:"The selected image could not be previewed.",size:13,color:p.secondary)
                    .accessibilityIdentifier("paper-export-asset-preview-failure")
            }else{ProgressView("Decoding selected image…").font(.caption)}
        }.task(id:key){
            guard !Task.isCancelled else{return}
            let snapshot=key,owner=UUID()
            generation=owner
            guard snapshot.rasterAllowed,snapshot.asset.object.imageBase64 != nil else{return}
            let worker:Task<(CGImage,Int,Int),Error> = Task.detached(priority:.utility){
                try Task.checkCancellation()
                let result=try PaperExportPreviewPixels.asset(snapshot.asset,opaque:snapshot.opaque)
                try Task.checkCancellation()
                return result
            }
            do{
                let result=try await withTaskCancellationHandler(operation:{try await worker.value},onCancel:{worker.cancel()})
                guard !Task.isCancelled,generation==owner else{return}
                image=UIImage(cgImage:result.0);actualSize=CGSize(width:CGFloat(result.1),height:CGFloat(result.2));failed=false;displayed=snapshot
            }catch{
                guard !Task.isCancelled,generation==owner else{return}
                image=nil;actualSize=nil;failed=true;displayed=snapshot
            }
        }
    }
}

private enum NativeBatchExporter{
    static func prepare(_ jobs:[ExportJob])async throws->PreparedExportBatch{
        guard !jobs.isEmpty,jobs.count<=8 else{throw CocoaError(.fileWriteUnknown)}
        let directory=FileManager.default.temporaryDirectory.appendingPathComponent("Grapsee-export-"+UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:false)
        var urls:[URL]=[],receipts:[String]=[],total=0
        do{
            for (index,job) in jobs.enumerated(){
                let stem=safeStem(job.title)+"-"+String(index+1)
                let entries=try await render(job,stem:stem,directory:directory)
                for item in entries{
                    let bytes=try item.url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0
                    guard bytes>0 else{throw DrawingGeometryError.invalid("Native encoder returned an empty file.")}
                    total+=bytes;guard total<=160*1024*1024 else{throw CocoaError(.fileWriteOutOfSpace)}
                    urls.append(item.url)
                    let frames=item.frames.map{" · \($0) frames"} ?? ""
                    receipts.append("\(job.format.title) \(item.width) × \(item.height)"+frames)
                }
            }
            guard !urls.isEmpty else{throw CocoaError(.fileWriteUnknown)}
            return PreparedExportBatch(directory:directory,files:urls,byteCount:total,dimensionReceipts:receipts)
        }catch{try? FileManager.default.removeItem(at:directory);throw error}
    }
    private static func render(_ job:ExportJob,stem:String,directory:URL)async throws->[CheckedExportItem]{
        let data:Data,ext=job.format.rawValue
        switch job.format{
        case .png,.jpg,.pdf:
            let cg=try raster(job)
            if job.format == .pdf{let bounds=CGRect(x:0,y:0,width:job.width,height:job.height);data=UIGraphicsPDFRenderer(bounds:bounds).pdfData{context in context.beginPage();UIImage(cgImage:cg).draw(in:bounds)}}
            else{
                let encoded=try encode(cg,type:job.format == .jpg ? UTType.jpeg.identifier:UTType.png.identifier,quality:job.quality,dpi:job.document.resolutionDpi ?? 300)
                let profile:Data?
                if job.embedColourProfile{
                    guard let space=CGColorSpace(name:CGColorSpace.sRGB),let icc=space.copyICCData()else{throw DrawingGeometryError.invalid("Native sRGB ICC profile is unavailable; choose export without embedding.")}
                    profile=icc as Data
                }else{profile=nil}
                data=try job.format == .jpg ? AdvancedImageProfileMetadata.jpeg(encoded,profile:profile):AdvancedImageProfileMetadata.png(encoded,profile:profile)
            }
        case .svg:
            var snapshot=job.document;snapshot.transparentPaper=job.transparent
            let raw=try DrawingStudioRenderer.svgData(document:snapshot)
            if job.width==snapshot.width && job.height==snapshot.height{data=raw}else{guard var svg=String(data:raw,encoding:.utf8)else{throw CocoaError(.fileWriteUnknown)};let widthPattern="width=\"\(snapshot.width)\"",heightPattern="height=\"\(snapshot.height)\"";guard let widthRange=svg.range(of:widthPattern)else{throw CocoaError(.fileWriteUnknown)};svg.replaceSubrange(widthRange,with:"width=\"\(job.width)\"");guard let heightRange=svg.range(of:heightPattern)else{throw CocoaError(.fileWriteUnknown)};svg.replaceSubrange(heightRange,with:"height=\"\(job.height)\"");data=Data(svg.utf8)}
        case .psd:
            if job.preserveLayers{data=try DrawingLayeredPsdMedia.encode(job.document)}else{let cg=try raster(job);data=try DrawingPsdCodec.encode(try rgba(cg))}
        case .gdraw:data=try DrawingDocumentCodec.encode(job.document)
        case .gif:
            if let state=job.document.advancedAnimationState{
                let destination=directory.appendingPathComponent(stem+".gif")
                let result=try await AdvancedAnimationExportMedia.export(document:job.document,state:state,format:"gif",maximumSide:job.plan.rendererMaximumSide,destination:destination,renderer:try animationRenderer(job))
                return [try checkedAnimation(result,plan:job.plan)]
            }else{data=try DrawingStudioRenderer.gifData(document:job.document)}
        case .mp4,.webm,.pngSequence:
            guard job.format != .webm || AdvancedAnimationExportMedia.availableVideoFormats.contains("webm") else{throw DrawingGeometryError.invalid("No linked and available native WebM encoder")}
            guard let state=job.document.advancedAnimationState else{throw DrawingGeometryError.invalid("Create an actual timeline before animation export")}
            let destination=directory.appendingPathComponent(stem+(job.format == .pngSequence ? ".zip":"."+job.format.rawValue))
            let result=try await AdvancedAnimationExportMedia.export(document:job.document,state:state,format:job.format.rawValue,maximumSide:job.plan.rendererMaximumSide,destination:destination,renderer:try animationRenderer(job))
            return [try checkedAnimation(result,plan:job.plan)]
        }
        guard !data.isEmpty else{throw DrawingGeometryError.invalid("Native encoder returned an empty file.")}
        let actual=try actualDimensions(data,format:job.format,expected:job.plan)
        let url=directory.appendingPathComponent(stem+"."+ext)
        try data.write(to:url,options:[.atomic,.completeFileProtection])
        return [CheckedExportItem(url:url,width:actual.0,height:actual.1,frames:actual.2)]
    }
    private static func checkedAnimation(_ result:AdvancedAnimationExportReceipt,plan:AdvancedExportPlan)throws->CheckedExportItem{
        guard result.width==plan.encodedWidth,result.height==plan.encodedHeight,result.frames==plan.frames,result.sourceDurationMs>0,result.encodedDurationMs>0 else{
            throw DrawingGeometryError.invalid("Actual animation output dimensions, frame count or duration differed from the selected export plan.")
        }
        return .init(url:result.url,width:result.width,height:result.height,frames:result.frames)
    }
    private static func animationRenderer(_ job:ExportJob)throws->@Sendable(DrawingDocument,AdvancedAnimationState,String,Int,Int)throws->UIImage{
        let plan=job.plan
        guard let state=job.document.advancedAnimationState else{throw DrawingGeometryError.invalid("No actual animation timeline.")}
        let projection=try AdvancedAnimationMedia.prepare(document:job.document,state:state)
        return {_,_,scene,time,side in
            let rendered=try DrawingStudioRenderer.renderAdvancedAnimation(projection:projection,sceneId:scene,timeMs:time,maximumSide:side,onion:false)
            guard let cg=rendered.cgImage,abs(cg.width-plan.width)<=1,abs(cg.height-plan.height)<=1 else{throw DrawingGeometryError.invalid("Native renderer did not produce the selected animation dimensions.")}
            if cg.width==plan.width && cg.height==plan.height{return rendered}
            let format=UIGraphicsImageRendererFormat();format.scale=1;format.opaque=false
            let size=CGSize(width:plan.width,height:plan.height)
            return UIGraphicsImageRenderer(size:size,format:format).image{_ in rendered.draw(in:CGRect(origin:.zero,size:size))}
        }
    }
    private static func actualDimensions(_ data:Data,format:AdvancedOutputFormat,expected:AdvancedExportPlan)throws->(Int,Int,Int?){
        let result:(Int,Int,Int?)
        switch format{
        case .png,.jpg,.gif:
            guard let source=CGImageSourceCreateWithData(data as CFData,nil),CGImageSourceGetCount(source)>0,let props=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],let w=props[kCGImagePropertyPixelWidth] as? NSNumber,let h=props[kCGImagePropertyPixelHeight] as? NSNumber else{throw CocoaError(.fileReadCorruptFile)}
            result=(w.intValue,h.intValue,format == .gif ? CGImageSourceGetCount(source):nil)
        case .psd:
            guard data.count>=26,data.prefix(4)==Data("8BPS".utf8)else{throw CocoaError(.fileReadCorruptFile)}
            func u32(_ offset:Int)->Int{data[offset..<(offset+4)].reduce(0){($0<<8)|Int($1)}}
            result=(u32(18),u32(14),nil)
        case .pdf:
            guard let provider=CGDataProvider(data:data as CFData),let doc=CGPDFDocument(provider),let page=doc.page(at:1),doc.numberOfPages==1 else{throw CocoaError(.fileReadCorruptFile)}
            let b=page.getBoxRect(.mediaBox);guard b.width.isFinite,b.height.isFinite,b.width>0,b.height>0 else{throw CocoaError(.fileReadCorruptFile)}
            result=(Int(b.width.rounded()),Int(b.height.rounded()),nil)
        case .gdraw:
            let doc=try DrawingDocumentCodec.decode(data);result=(doc.width,doc.height,nil)
        case .svg:
            guard let source=String(data:data,encoding:.utf8),let start=source.range(of:"<svg"),let end=source[start.lowerBound...].firstIndex(of:">")else{throw CocoaError(.fileReadCorruptFile)}
            let root=source[start.lowerBound...end]
            guard root.contains("width=\"\(expected.width)\""),root.contains("height=\"\(expected.height)\"")else{throw DrawingGeometryError.invalid("Native SVG root dimensions did not match the selected resolution.")}
            result=(expected.width,expected.height,nil)
        case .mp4,.pngSequence,.webm:throw DrawingGeometryError.invalid("Animation must return its verified native encoding receipt.")
        }
        guard result.0==expected.encodedWidth,result.1==expected.encodedHeight,result.2==expected.frames else{
            throw DrawingGeometryError.invalid("Actual encoded dimensions or frame count differ from the selected export plan.")
        }
        return result
    }
    private static func raster(_ job:ExportJob)throws->CGImage{
        let raw:Data;if let asset=job.asset,let bytes=asset.object.imageBase64.flatMap({Data(base64Encoded:$0)}){raw=bytes}else{raw=try DrawingStudioRenderer.pngData(document:job.document,transparent:job.transparent)}
        guard let source=CGImageSourceCreateWithData(raw as CFData,nil),let image=CGImageSourceCreateImageAtIndex(source,0,nil)else{throw CocoaError(.fileReadCorruptFile)}
        if job.asset==nil && (image.width != job.document.width || image.height != job.document.height){throw DrawingGeometryError.invalid("Native raster did not preserve the original drawing dimensions.")}
        guard let space=CGColorSpace(name:CGColorSpace.sRGB),let context=CGContext(data:nil,width:job.width,height:job.height,bitsPerComponent:8,bytesPerRow:0,space:space,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)else{throw CocoaError(.fileReadCorruptFile)}
        if job.format == .jpg || !job.transparent{context.setFillColor(UIColor.white.cgColor);context.fill(CGRect(x:0,y:0,width:job.width,height:job.height))};context.interpolationQuality = .high;context.draw(image,in:CGRect(x:0,y:0,width:job.width,height:job.height));guard let value=context.makeImage()else{throw CocoaError(.fileWriteUnknown)};return value
    }
    private static func encode(_ image:CGImage,type:String,quality:Double,dpi:Int)throws->Data{let data=NSMutableData();guard let destination=CGImageDestinationCreateWithData(data as CFMutableData,type as CFString,1,nil)else{throw CocoaError(.fileWriteUnknown)};var values:[CFString:Any]=[kCGImagePropertyDPIWidth:dpi,kCGImagePropertyDPIHeight:dpi];if type==UTType.jpeg.identifier{values[kCGImageDestinationLossyCompressionQuality]=quality};CGImageDestinationAddImage(destination,image,values as CFDictionary);guard CGImageDestinationFinalize(destination)else{throw CocoaError(.fileWriteUnknown)};return data as Data}
    private static func rgba(_ image:CGImage)throws->DrawingRgbaRaster{let w=image.width,h=image.height;var data=Data(count:w*h*4);let ok=data.withUnsafeMutableBytes{(raw:UnsafeMutableRawBufferPointer)->Bool in guard let address=raw.baseAddress,let space=CGColorSpace(name:CGColorSpace.sRGB),let context=CGContext(data:address,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:space,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue|CGBitmapInfo.byteOrder32Big.rawValue)else{return false};context.draw(image,in:CGRect(x:0,y:0,width:w,height:h));for i in stride(from:0,to:w*h*4,by:4){let a=Int(raw[i+3]);if a>0 && a<255{for c in 0..<3{raw[i+c]=UInt8(min(255,(Int(raw[i+c])*255+a/2)/a))}}};return true};guard ok else{throw CocoaError(.fileWriteUnknown)};return DrawingRgbaRaster(width:w,height:h,rgba:data)}
    private static func safeStem(_ title:String)->String{let stem=String(title.map{($0.isLetter || $0.isNumber || $0=="-" || $0=="_") ? $0:"_"}.prefix(70));return stem.isEmpty ? "Drawing":stem}
}
private struct NativeBatchShare:UIViewControllerRepresentable{let urls:[URL];func makeUIViewController(context:Context)->UIActivityViewController{UIActivityViewController(activityItems:urls,applicationActivities:nil)};func updateUIViewController(_ vc:UIActivityViewController,context:Context){}}
private struct NativeStudioCamera:UIViewControllerRepresentable{
    let onImage:(UIImage)->Void,onCancel:()->Void
    func makeCoordinator()->Coordinator{Coordinator(self)}
    func makeUIViewController(context:Context)->UIImagePickerController{let picker=UIImagePickerController();picker.sourceType = .camera;picker.delegate=context.coordinator;return picker}
    func updateUIViewController(_ vc:UIImagePickerController,context:Context){}
    final class Coordinator:NSObject,UIImagePickerControllerDelegate,UINavigationControllerDelegate{let parent:NativeStudioCamera;init(_ parent:NativeStudioCamera){self.parent=parent};func imagePickerControllerDidCancel(_ picker:UIImagePickerController){parent.onCancel()};func imagePickerController(_ picker:UIImagePickerController,didFinishPickingMediaWithInfo info:[UIImagePickerController.InfoKey:Any]){if let image=info[.originalImage] as? UIImage{parent.onImage(image)}else{parent.onCancel()}}}
}
private struct NativeStudioScanner:UIViewControllerRepresentable{
    let onScan:([Data])->Void,onCancel:()->Void,onError:(String)->Void
    func makeCoordinator()->Coordinator{Coordinator(self)}
    func makeUIViewController(context:Context)->VNDocumentCameraViewController{let controller=VNDocumentCameraViewController();controller.delegate=context.coordinator;return controller}
    func updateUIViewController(_ controller:VNDocumentCameraViewController,context:Context){}
    final class Coordinator:NSObject,VNDocumentCameraViewControllerDelegate{
        let parent:NativeStudioScanner
        init(_ parent:NativeStudioScanner){self.parent=parent}
        func documentCameraViewControllerDidCancel(_ controller:VNDocumentCameraViewController){parent.onCancel()}
        func documentCameraViewController(_ controller:VNDocumentCameraViewController,didFailWithError error:Error){parent.onError("Document scan could not be completed")}
        func documentCameraViewController(_ controller:VNDocumentCameraViewController,didFinishWith scan:VNDocumentCameraScan){
            guard (1...8).contains(scan.pageCount) else{parent.onError("Scan at most eight pages per import");return}
            var pages:[Data]=[]
            for index in 0..<scan.pageCount {
                guard let bytes=scan.imageOfPage(at:index).jpegData(compressionQuality:0.93),bytes.count<=32*1024*1024 else{parent.onError("A scanned page exceeds the local import limit; no page was imported");return}
                pages.append(bytes)
            }
            parent.onScan(pages)
        }
    }
}

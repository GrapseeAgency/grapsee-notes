import SwiftUI
import UniformTypeIdentifiers
import UIKit

private struct StickerFile: FileDocument {
    static var type: UTType { UTType(filenameExtension:"gsticker",conformingTo:.data) ?? .data }
    static var readableContentTypes: [UTType] { [type] }
    var bytes: Data
    init(_ bytes: Data) {self.bytes=bytes}
    init(configuration: ReadConfiguration) throws {
        guard let value=configuration.file.regularFileContents,(1...AdvancedStickerFiles.maximumBytes).contains(value.count)
        else {throw AdvancedStickerFiles.Failure.tooLarge}
        bytes=value
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {FileWrapper(regularFileWithContents:bytes)}
}

@MainActor
struct AdvancedStickerShelfView: View {
    @Binding var engine: DrawingEngine
    let metrics: AdvancedMetrics
    let close: () -> Void
    @State private var records: [AdvancedStickerFiles.Record]=[]
    @State private var currentID: UUID?
    @State private var current: AdvancedSticker?
    @State private var preview: UIImage?
    @State private var name=""
    @State private var feedback=""
    @State private var busy=false
    @State private var importing=false
    @State private var exporting=false
    @State private var confirmDelete=false
    @State private var exportFile: StickerFile?
    @State private var exportName="Sticker.gsticker"
    @State private var x=0.5
    @State private var y=0.5
    @State private var scale=1.0
    @State private var section=0
    private var layer: DrawingLayer {engine.document.activeLayer}
    private var fileStore: AdvancedStickerFiles { .shared }

    var body: some View {
        ZStack {
            Color.black.opacity(0.5).ignoresSafeArea()
            VStack(alignment:.leading,spacing:7) {
                HStack {Label("My Stickers",systemImage:"square.on.square.dashed").font(.headline);Spacer()
                    AdvancedIconButton(symbol:"xmark",label:"Close stickers",id:"advanced-sticker-close",metrics:metrics,disabled:busy){close()}
                }
                HStack(spacing:5) {
                    AdvancedChip(title:"My shelf (\(records.count))",symbol:"square.grid.2x2",metrics:metrics,selected:section==0,id:"advanced-sticker-browse"){section=0}
                    AdvancedChip(title:"From selection",symbol:"lasso",metrics:metrics,selected:section==1,id:"advanced-sticker-create"){section=1}
                    AdvancedIconButton(symbol:"square.and.arrow.down",label:"Import a sticker",id:"advanced-sticker-import",metrics:metrics,disabled:busy){importing=true}
                }
                AdvancedRule()
                if section==1 {capturePanel} else {libraryPanel}
                if !feedback.isEmpty {Text(feedback).font(.caption).foregroundStyle(AdvancedTheme.secondary).accessibilityIdentifier("advanced-sticker-feedback")}
            }
            .padding(13).frame(width:min(690,metrics.width*0.82),height:min(560,metrics.height*0.9))
            .modifier(AdvancedPlate(radius:18)).accessibilityAddTraits(.isModal)
            .disabled(busy)
            if busy {ProgressView().padding(12).modifier(AdvancedPlate(radius:10))}
            if confirmDelete {deletePanel}
        }.task {await refresh()}
         .onChange(of:currentID) {_ in confirmDelete=false}
         .fileImporter(isPresented:$importing,allowedContentTypes:[StickerFile.type,.data]) { result in
            if case .success(let url)=result {importLocal(url)}
         }
         .fileExporter(isPresented:$exporting,document:exportFile,contentType:StickerFile.type,defaultFilename:exportName) { result in
            exportFile=nil
            if case .success=result {feedback="Exported the editable sticker."}
            else if case .failure(let error)=result, (error as NSError).code != NSUserCancelledError {feedback=error.localizedDescription}
         }
    }
    private var capturePanel: some View {
        ScrollView {LazyVStack(alignment:.leading,spacing:4) {
            Text("Choose artwork on \(layer.name). Each chosen object stays editable in the sticker.").font(.caption)
            TextField("Sticker name",text:$name).textFieldStyle(.roundedBorder).accessibilityIdentifier("advanced-sticker-name")
            AdvancedChip(title:"Save \(engine.selection.count) selected object\(engine.selection.count == 1 ? "" : "s")",symbol:"plus.square",metrics:metrics,selected:true,id:"advanced-sticker-save"){capture()}
                .disabled(engine.selection.isEmpty || name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            if layer.objects.isEmpty {Text("Draw on the canvas first.").font(.caption)}
            ForEach(Array(layer.objects.reversed())) { object in
                let selected=engine.selection.contains(object.id)
                Button {toggle(object)} label: {
                    HStack {Image(systemName:selected ? "checkmark.circle.fill":"circle")
                        Text(object.advancedAssetName ?? (object.text.isEmpty ? DrawingCatalog.find(object.toolId)?.name ?? object.kind.capitalized : String(object.text.prefix(60))))
                        Spacer();Text(object.kind.capitalized).font(.caption2)
                    }.padding(7).frame(minHeight:40).modifier(AdvancedPlate(selected:selected,radius:8,subtle:true))
                }.accessibilityIdentifier("advanced-sticker-source-"+object.id).accessibilityAddTraits(selected ? .isSelected:[])
                .disabled(!layer.visible || object.objectVisible==false || ["erase","blend"].contains(object.kind) || ["canvas","region-cut"].contains(object.shape))
            }
        }}
    }
    private var libraryPanel: some View {
        HStack(alignment:.top,spacing:8) {
            ScrollView {LazyVStack(alignment:.leading,spacing:5) {
                if records.isEmpty {Text("Your shelf is empty. Capture selected artwork or import a .gsticker file.").font(.caption)}
                ForEach(records) { row in
                    Button {select(row.id)} label: {HStack {Image(systemName:"square.on.square");Text(row.name).lineLimit(2);Spacer()}
                        .padding(7).frame(minHeight:42).modifier(AdvancedPlate(selected:currentID==row.id,radius:9,subtle:true))}
                    .accessibilityIdentifier("advanced-sticker-entry-"+row.id.uuidString)
                }
            }}.frame(maxWidth:.infinity,alignment:.leading)
            if let current {
                ScrollView {VStack(alignment:.leading,spacing:5) {
                    Text(current.name).font(.headline).lineLimit(2)
                    if let preview { Image(uiImage:preview).resizable().scaledToFit().frame(maxWidth:.infinity).frame(height:80).background(AdvancedTheme.paper).accessibilityLabel("Actual sticker preview") }
                    Text("\(current.marks.count) editable objects").font(.caption)
                    AdvancedValueSlider(title:"Centre X",value:$x,bounds:0...1,step:0.01,metrics:metrics,id:"advanced-sticker-x",displayScale:100)
                    AdvancedValueSlider(title:"Centre Y",value:$y,bounds:0...1,step:0.01,metrics:metrics,id:"advanced-sticker-y",displayScale:100)
                    AdvancedValueSlider(title:"Scale",value:$scale,bounds:0.05...4,step:0.05,metrics:metrics,id:"advanced-sticker-scale",displayScale:100)
                    AdvancedChip(title:"Insert on \(layer.name)",symbol:"plus.square.on.square",metrics:metrics,selected:true,id:"advanced-sticker-insert"){insert(current)}
                    HStack {AdvancedChip(title:"Export",symbol:"square.and.arrow.up",metrics:metrics,id:"advanced-sticker-export"){exportSelected()};AdvancedIconButton(symbol:"trash",label:"Remove sticker from shelf",id:"advanced-sticker-remove",metrics:metrics){confirmDelete=true}}
                }}.frame(maxWidth:.infinity)
            }
        }.frame(maxHeight:.infinity,alignment:.top)
    }
    private var deletePanel: some View {
        ZStack {Color.black.opacity(0.5).ignoresSafeArea()
            VStack(spacing:6) {Text("Remove this sticker from your shelf?").font(.headline)
                Text("Copies already inserted into drawings will stay.").font(.caption)
                AdvancedChip(title:"Remove from shelf",symbol:"trash",metrics:metrics,id:"advanced-sticker-remove-confirm"){removeSelected()}
                AdvancedChip(title:"Keep",metrics:metrics,id:"advanced-sticker-remove-cancel"){confirmDelete=false}
            }.padding(12).frame(maxWidth:350).modifier(AdvancedPlate(radius:16))
        }
    }
    private func toggle(_ object: DrawingObject) {
        if engine.selection.contains(object.id) {
            let remaining=engine.selection.subtracting([object.id]);engine.clearSelection()
            for id in remaining {_ = engine.selectAdvancedObject(id,additive:true)}
        } else if !engine.selectAdvancedObject(object.id,additive:true) {feedback="This object depends on underlying pixels and cannot be captured independently."}
    }
    private func refresh(_ requested: UUID? = nil) async {
        do {
            records=try await fileStore.list()
            if let id=requested ?? currentID ?? records.first?.id,records.contains(where:{$0.id==id}) {select(id)}
            else {currentID=nil;current=nil;preview=nil}
        } catch {feedback=error.localizedDescription}
    }
    private func select(_ id: UUID) {
        currentID=id;current=nil;preview=nil
        Task {@MainActor in do {
            let bytes=try await fileStore.bytes(id:id)
            let item=try await Task.detached(priority:.utility){try AdvancedSticker.decode(bytes)}.value
            guard currentID==id else{return};current=item
            let thumbnail=try? await Task.detached(priority:.utility) {
                let fitted=item.previewArtwork
                return try DrawingStudioRenderer.framePreviewData(document:fitted,frameId:fitted.activeFrameId,maximumSide:196)
            }.value
            guard currentID==id else{return};preview=thumbnail.flatMap{UIImage(data:$0)}
        } catch {if currentID==id {feedback=error.localizedDescription}}}
    }
    private func capture() {
        guard !busy else{return};let snapshot=engine,title=name;busy=true
        Task {@MainActor in defer {busy=false}
            do {
                let (label,bytes)=try await Task.detached(priority:.userInitiated){let item=try AdvancedSticker.capture(engine:snapshot,name:title);return (item.name,try item.encode())}.value
                let row=try await fileStore.put(name:label,bytes:bytes)
                section=0;name="";feedback="Saved selected artwork as an editable sticker.";await refresh(row.id)
            } catch {feedback=error.localizedDescription}
        }
    }
    private func insert(_ sticker: AdvancedSticker) {
        do {if try sticker.insert(into:&engine,at:DrawingPoint(x:x,y:y),scale:scale){feedback="Inserted editable artwork. Undo removes this insertion."}
            else {feedback=engine.lastError ?? "Choose an editable destination layer."}
        } catch {feedback=error.localizedDescription}
    }
    private func importLocal(_ url: URL) {
        guard !busy else{return};busy=true
        Task {@MainActor in defer{busy=false};do {
            let (label,bytes)=try await Task.detached(priority:.userInitiated){()throws->(String,Data) in
                let scoped=url.startAccessingSecurityScopedResource();defer{if scoped{url.stopAccessingSecurityScopedResource()}}
                let fd=try FileHandle(forReadingFrom:url);defer{try? fd.close()}
                let bytes=try AdvancedStickerFiles.readBounded(fd),item=try AdvancedSticker.decode(bytes)
                return (item.name,try item.encode())
            }.value
            let row=try await fileStore.put(name:label,bytes:bytes);section=0;feedback="Imported editable sticker.";await refresh(row.id)
        }catch{feedback=error.localizedDescription}}
    }
    private func exportSelected() {
        guard !busy,let id=currentID,let record=records.first(where:{$0.id==id})else{return};busy=true
        Task {@MainActor in defer{busy=false};do{
            let bytes=try await fileStore.bytes(id:id)
            let safe=record.name.components(separatedBy:CharacterSet(charactersIn:"/\\:").union(.controlCharacters)).joined(separator:"-")
            exportName=(safe.isEmpty ? "Sticker" : String(safe.prefix(72)))+".gsticker"
            exportFile=StickerFile(bytes);exporting=true
        }catch{feedback=error.localizedDescription}}
    }
    private func removeSelected() {
        confirmDelete=false;guard let id=currentID else{return};busy=true
        Task {@MainActor in defer{busy=false};do{try await fileStore.remove(id:id);currentID=nil;current=nil;preview=nil;feedback="Sticker removed from shelf.";await refresh()}
            catch{feedback=error.localizedDescription}}
    }
}

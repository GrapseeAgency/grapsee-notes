import SwiftUI
import Combine
import UIKit
import UniformTypeIdentifiers
import VisionKit
import AVFoundation
import QuickLook
import ImageIO
import Vision
import CoreImage
import CoreTransferable
import PhotosUI

@MainActor
private final class EditorVoiceRecorder: NSObject, ObservableObject, AVAudioRecorderDelegate {
    @Published private(set) var recording = false
    @Published private(set) var preparing = false
    private var recorder: AVAudioRecorder?
    private var fileURL: URL?
    private var token: UUID?
    private var stopping = false
    private var completion: ((Result<NoteAttachment, Error>) -> Void)?

    func toggle(_ completion: @escaping (Result<NoteAttachment, Error>) -> Void) {
        if recording {
            guard !stopping else { return }
            stopping = true; recorder?.stop()
            return
        }
        guard token == nil else { return }
        let id = UUID()
        token = id; preparing=true; self.completion = completion
        AVAudioSession.sharedInstance().requestRecordPermission { [weak self] granted in
            DispatchQueue.main.async {
                guard let self, self.token == id else { return }
                guard granted else { self.finish(.failure(EditorMediaError.microphoneDenied)); return }
                self.preparing=false;self.start()
            }
        }
    }

    func stopForInterruption() {
        if recording,!stopping {stopping=true;recorder?.stop()}
        else if preparing {cancel()}
    }

    private func start() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .default)
            try session.setActive(true)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
            fileURL = url
            let value = try AVAudioRecorder(url: url, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 22050,
                AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 48000
            ])
            recorder = value; value.delegate = self
            guard value.record(forDuration: 300) else { throw EditorMediaError.unavailable }
            recording = true
        } catch { finish(.failure(error)) }
    }

    nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        let identity = ObjectIdentifier(recorder)
        Task { @MainActor [weak self] in
            guard let self, self.token != nil, let current=self.recorder, ObjectIdentifier(current)==identity else { return }
            let token=self.token
            do {
                guard flag, let fileURL = self.fileURL else { throw EditorMediaError.unavailable }
                // The final recording can be 10 MB. Keep the recorder in its
                // stopping state until the private data is staged off-main.
                let bytes = try await Task.detached(priority:.userInitiated){try EditorMedia.readLocal(fileURL)}.value
                guard self.token==token else{return}
                self.finish(.success(NoteAttachment(name: "Voice recording.m4a", data: bytes,addedAt:Date(),sourceKind:.audio)))
            } catch { if self.token==token{self.finish(.failure(error))} }
        }
    }
    nonisolated func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) {
        let identity=ObjectIdentifier(recorder)
        Task { @MainActor [weak self] in
            guard let self, self.token != nil, let current=self.recorder, ObjectIdentifier(current)==identity else { return }
            self.finish(.failure(EditorMediaError.unavailable))
        }
    }
    private func finish(_ result: Result<NoteAttachment, Error>) {
        let callback = completion
        cancel()
        callback?(result)
    }
    func cancel() {
        let ownedSession = recorder != nil || fileURL != nil
        token = nil; completion = nil
        recorder?.delegate = nil; recorder?.stop(); recorder = nil
        if let fileURL { try? FileManager.default.removeItem(at: fileURL) }
        fileURL = nil; recording = false; preparing=false; stopping = false
        if ownedSession { try? AVAudioSession.sharedInstance().setActive(false) }
    }
}

private enum EditorMediaError: LocalizedError {
    case unavailable, invalidFile, invalidCover, microphoneDenied, cameraUnsupported
    var errorDescription: String? {
        switch self {
        case .unavailable: return "The selected media operation could not finish."
        case .invalidFile: return "Choose a readable, nonempty file no larger than 10 MB."
        case .invalidCover: return "Choose a readable still image no larger than 10 MB. Very large or damaged images cannot be used as a cover."
        case .microphoneDenied: return "Microphone access was not granted. You can allow it in Settings."
        case .cameraUnsupported: return "Document scanning is unavailable on this device."
        }
    }
}

enum EditorMedia {
    static func readLocal(_ url: URL) throws -> Data {
        let resource = try url.resourceValues(forKeys: [.isRegularFileKey,.fileSizeKey])
        let bound = 10*1024*1024
        guard resource.isRegularFile == true, let size = resource.fileSize, size > 0, size <= bound else {
            throw EditorMediaError.invalidFile
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var bytes = Data()
        while bytes.count <= bound {
            guard let chunk = try handle.read(upToCount: min(64*1024, bound+1-bytes.count)), !chunk.isEmpty else { break }
            bytes.append(chunk)
        }
        guard bytes.count == size, bytes.count <= bound else { throw EditorMediaError.invalidFile }
        return bytes
    }
    private static func readSelectedBytes(_ url:URL)throws->Data {
        let scoped=url.startAccessingSecurityScopedResource()
        defer{if scoped{url.stopAccessingSecurityScopedResource()}}
        let coordinator=NSFileCoordinator(filePresenter:nil)
        var error:NSError?,result:Result<Data,Error>?
        coordinator.coordinate(readingItemAt:url,options:.withoutChanges,error:&error){readable in
            result=Result{try readLocal(readable)}
        }
        if let error{throw error}
        guard let result else{throw EditorMediaError.invalidFile}
        return try result.get()
    }
    static func readSelected(_ url: URL,sourceKind:NoteAttachmentKind = .file) throws -> NoteAttachment {
        let name=url.lastPathComponent
        guard !name.isEmpty,name.utf16.count<=120 else{throw EditorMediaError.invalidFile}
        return NoteAttachment(name:name,data:try readSelectedBytes(url),addedAt:Date(),sourceKind:sourceKind)
    }
    // Decode the actual selected image off-main, downsample its still first
    // frame and encode a new metadata-free bounded PNG. No source URL, name,
    // EXIF or external photo access is retained in the note.
    static func readCover(_ url:URL)throws->NoteCoverImage {
        return try coverThumbnail(try readSelectedBytes(url))
    }
    static func coverThumbnail(_ bytes:Data)throws->NoteCoverImage{
        guard let source=CGImageSourceCreateWithData(bytes as CFData,
                [kCGImageSourceShouldCache:false] as CFDictionary),
              CGImageSourceGetCount(source)>0,
              let properties=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
              let width=properties[kCGImagePropertyPixelWidth] as? NSNumber,
              let height=properties[kCGImagePropertyPixelHeight] as? NSNumber,
              width.intValue>0,height.intValue>0,width.intValue<=12000,height.intValue<=12000,
              Int64(width.intValue)*Int64(height.intValue)<=40_000_000 else{throw EditorMediaError.invalidCover}
        for maximum in [NoteCoverImage.maximumDimension,768,512,384] {
            let options:[CFString:Any]=[
                kCGImageSourceCreateThumbnailFromImageAlways:true,
                kCGImageSourceCreateThumbnailWithTransform:true,
                kCGImageSourceThumbnailMaxPixelSize:maximum,
                kCGImageSourceShouldCacheImmediately:true
            ]
            guard let image=CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary) else{continue}
            let output=NSMutableData()
            guard let destination=CGImageDestinationCreateWithData(output as CFMutableData,UTType.png.identifier as CFString,1,nil) else{continue}
            CGImageDestinationAddImage(destination,image,nil)
            guard CGImageDestinationFinalize(destination),output.length<=NoteCoverImage.maximumBytes else{continue}
            let candidate=NoteCoverImage(data:output as Data,width:image.width,height:image.height)
            if candidate.isValid{return candidate}
        }
        throw EditorMediaError.invalidCover
    }
}

private enum EditorFilePurpose:Equatable {case file,image,cover,originalCover}
private struct EditorFileRequest: Identifiable {
    let id=UUID()
    let purpose:EditorFilePurpose
    var imageOnly:Bool{purpose != .file}
    let checkpointID:UUID
}
private struct EditorFilePicker: UIViewControllerRepresentable {
    let request: EditorFileRequest
    let done: (URL?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(done: done) }
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: request.imageOnly ? [.image] : [.data], asCopy: false)
        picker.allowsMultipleSelection = false; picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let done: (URL?) -> Void
        var finished = false
        init(done: @escaping (URL?) -> Void) { self.done = done }
        private func complete(_ url: URL?) { guard !finished else { return }; finished=true; done(url) }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { complete(urls.first) }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { complete(nil) }
    }
}

private struct EditorDocumentScanner: UIViewControllerRepresentable {
    let done: (Result<NoteAttachment?, Error>) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(done: done) }
    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }
    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}
    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let done: (Result<NoteAttachment?, Error>) -> Void
        var finished = false
        init(done: @escaping (Result<NoteAttachment?, Error>) -> Void) { self.done = done }
        private func complete(_ result: Result<NoteAttachment?, Error>) { guard !finished else{return}; finished=true;done(result) }
        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { complete(.success(nil)) }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) { complete(.failure(error)) }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            guard scan.pageCount > 0, scan.pageCount <= 24 else { complete(.failure(EditorMediaError.invalidFile)); return }
            let bounds = CGRect(x:0, y:0, width:612, height:792)
            let renderer = UIGraphicsPDFRenderer(bounds: bounds)
            let data = renderer.pdfData { context in
                for i in 0..<scan.pageCount {
                    let image = scan.imageOfPage(at: i)
                    context.beginPage()
                    let scale = min(bounds.width/image.size.width,bounds.height/image.size.height)
                    let w=image.size.width*scale,h=image.size.height*scale
                    image.draw(in:CGRect(x:(bounds.width-w)/2,y:(bounds.height-h)/2,width:w,height:h))
                }
            }
            guard !data.isEmpty, data.count <= 10*1024*1024 else { complete(.failure(EditorMediaError.invalidFile)); return }
            complete(.success(NoteAttachment(name: "Scanned document.pdf", data: data,addedAt:Date(),sourceKind:.scan)))
        }
    }
}

@MainActor
private final class ActiveEditorRecoveryPresentation:ObservableObject {
    @Published private(set) var protection:ActiveEditorProtection
    let session:ActiveEditorRecoverySession?
    private let initial:EditorDraft
    init(store:ActiveEditorRecoveryStore?,initial:EditorDraft,explicitBase:EditorDraft?,explicitBaseSHA256:String?,mediaBaseID:UUID?,mediaBaseSHA256:String?,
         claimed:ActiveEditorRecoveryObservation?){
        self.initial=initial
        let actual=store.map{ActiveEditorRecoverySession(store:$0,initial:initial,explicitBase:explicitBase,explicitBaseSHA256:explicitBaseSHA256,
                                                         mediaBaseID:mediaBaseID,mediaBaseSHA256:mediaBaseSHA256,claimed:claimed)}
        session=actual;protection=actual?.protection ?? .idle
        actual?.onProtectionChanged={[weak self] in self?.protection=$0}
    }
    var ownsCopy:Bool{session?.hasOwnedCopy==true}
    func observe(_ draft:EditorDraft){
        if let session{session.observe(draft)}
        else if !initial.sameContent(draft){protection = .unavailable(lastCopy:false)}
    }
    @discardableResult func pauseAndFlush(_ draft:EditorDraft)async->Bool{
        if let session{return await session.pauseAndFlush(draft)}
        observe(draft);return initial.sameContent(draft)
    }
    func resume(_ draft:EditorDraft){if let session{session.resume(draft)}else{observe(draft)}}
    func removeAfterSuccess()async throws{try await session?.removeAfterSuccess()}
}

@MainActor
struct EditorHost: View {
    let initial: EditorDraft
    let previousSavedDraft: EditorDraft?
    let previousSavedSHA256:String?
    private var exactSavedOwner:ActiveEditorSavedOwner?{
        guard let draft=previousSavedDraft,let sha=previousSavedSHA256 else{return nil}
        return ActiveEditorSavedOwner(draft:draft,rawSHA256:sha)
    }
    let previousMediaCheckpoint:EditorMediaCheckpoint?
    let folders: [NoteFolder]
    let tags: [NoteTag]
    let reminderService:PaperReminderService?
    let templateStore:PaperTemplateStore?
    let onReload: () async -> Void
    let onCommit: (EditorDraft) async throws -> Void
    let onSaveDraft: (EditorDraft,ActiveEditorSavedOwner?) async throws -> Void
    let onDiscardDraft: (ActiveEditorSavedOwner) async throws -> Void
    let onCheckpoint:(EditorMediaCheckpoint,ActiveEditorMediaOwner?) async throws -> ActiveEditorMediaOwner
    let onClearCheckpointAsync:(ActiveEditorMediaOwner) async throws -> Void
    let onCleanupWarning:(String)->Void
    let onDelete: (EditorDraft) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.grapseePaperEnabled) private var paper
    @State private var history: EditorHistory
    @State private var hasStagedReminder=false
    @State private var reminderStageUnavailable=false
    @StateObject private var voice = EditorVoiceRecorder()
    @StateObject private var activeRecovery:ActiveEditorRecoveryPresentation
    @State private var backgroundRecoveryTask:UIBackgroundTaskIdentifier = .invalid
    @State private var backgroundRecoveryOwner:UUID?
    @State private var finishing = false
    // A failed deliberate Save Copy restores the exact original live draft
    // and its local Undo/Redo history. The new ID was never committed.
    @State private var saveCopyFallback:EditorHistory?
    @State private var finishingLabel="Saving…"
    @State private var confirmation: Confirmation?
    @State private var errorText = ""
    @State private var fileRequest: EditorFileRequest?
    @State private var customCoverCandidate:NoteCoverImage?
    @State private var originalCoverCandidate:PaperVisual?
    @State private var pendingCoverCandidate:NoteCoverImage?
    @State private var importingCover=false
    @State private var checkpointBusy=false
    @State private var coverPreviewCheckpointID:UUID?
    @State private var activeFileID: UUID?
    @State private var filePresentationPending=false
    @State private var activeFileCheckpointID:UUID?
    @State private var activeScannerID:UUID?
    @State private var scannerResultHandled=false
    @State private var readingFile = false
    @State private var showScanner = false
    @State private var previewURL: URL?
    @State private var previewDirectory: URL?
    @State private var preparingPreviewID: UUID?
    @State private var active = true
    @State private var pendingInitialScan=false
    @State private var mediaCheckpoint:EditorMediaCheckpoint?
    @State private var mediaCheckpointSHA256:String?
    private var exactMediaOwner:ActiveEditorMediaOwner?{
        guard let checkpoint=mediaCheckpoint,let rawSHA=mediaCheckpointSHA256 else{return nil}
        return ActiveEditorMediaOwner(checkpoint:checkpoint,rawSHA256:rawSHA)
    }
    private enum Confirmation:Equatable { case discard, delete, error, mediaError, mediaPending, validation }

    init(initial: EditorDraft, previousSavedDraft: EditorDraft?,previousSavedSHA256:String?, previousMediaCheckpoint:EditorMediaCheckpoint?,previousMediaSHA256:String?,
         recoveryStore:ActiveEditorRecoveryStore?,claimedRecovery:ActiveEditorRecoveryObservation?, initialScan:Bool=false, folders: [NoteFolder], tags: [NoteTag],reminderService:PaperReminderService?=nil,templateStore:PaperTemplateStore?=nil,
         onReload: @escaping () async -> Void, onCommit: @escaping (EditorDraft)async throws->Void,
         onSaveDraft: @escaping (EditorDraft,ActiveEditorSavedOwner?)async throws->Void, onDiscardDraft: @escaping (ActiveEditorSavedOwner)async throws->Void,
         onCheckpoint:@escaping (EditorMediaCheckpoint,ActiveEditorMediaOwner?)async throws->ActiveEditorMediaOwner,
         onClearCheckpointAsync:@escaping (ActiveEditorMediaOwner)async throws->Void,onCleanupWarning:@escaping (String)->Void,
         onDelete: @escaping (EditorDraft)async throws->Void) {
        var working=initial;working.promoteLegacy()
        self.initial=working;self.previousSavedDraft=previousSavedDraft;self.previousSavedSHA256=previousSavedSHA256;self.previousMediaCheckpoint=previousMediaCheckpoint;self.folders=folders;self.tags=tags;self.reminderService=reminderService;self.templateStore=templateStore
        self.onReload=onReload;self.onCommit=onCommit;self.onSaveDraft=onSaveDraft;self.onDiscardDraft=onDiscardDraft;self.onDelete=onDelete
        self.onCheckpoint=onCheckpoint;self.onClearCheckpointAsync=onClearCheckpointAsync;self.onCleanupWarning=onCleanupWarning
        _history=State(initialValue:EditorHistory(working))
        _activeRecovery=StateObject(wrappedValue:ActiveEditorRecoveryPresentation(store:recoveryStore,initial:working,
            explicitBase:previousSavedDraft,explicitBaseSHA256:previousSavedSHA256,mediaBaseID:previousMediaCheckpoint?.id,mediaBaseSHA256:previousMediaSHA256,claimed:claimedRecovery))
        _mediaCheckpoint=State(initialValue:previousMediaCheckpoint)
        _mediaCheckpointSHA256=State(initialValue:previousMediaSHA256)
        _pendingInitialScan=State(initialValue:initialScan && working.original==nil)
    }
    private var draft: Binding<EditorDraft> {
        Binding(get: { history.current }, set: { if !finishing {history.replace($0);recordActiveRecovery()} })
    }
    private var dirty: Bool { !history.current.sameContent(initial) }
    private var mediaBusy: Bool { pendingCoverCandidate != nil || preparingPreviewID != nil || checkpointBusy || readingFile || voice.recording || voice.preparing || showScanner || activeScannerID != nil || activeFileID != nil || filePresentationPending }
    private var p: NotesEditorPalette { NotesEditorPalette(dark:scheme == .dark) }

    var body: some View {
        ReferenceNoteEditor(draft: draft, folders: folders, tags: tags,
            reminderService:reminderService,templateStore:templateStore,reminderStaged:hasStagedReminder,reminderStatusUnavailable:reminderStageUnavailable,
            activeRecoveryProtection:activeRecovery.protection,
            onReminderStageChanged:{hasStagedReminder=$0;reminderStageUnavailable=false},
            onSave: save, onSaveDraft: saveDraft, onCancel: cancel, onDelete: { confirmation = .delete },
            onAttach: { openFiles(imageOnly:false) }, onImage: { openFiles(imageOnly:true) },
            onScan: scan, onVoice: record, recording: voice.recording, mediaBusy:mediaBusy,saving:finishing,
            customCoverCandidate:customCoverCandidate,originalCoverCandidate:originalCoverCandidate,onChooseCustomCover:{keepOriginal in openFile(keepOriginal ? .originalCover:.cover)},
            onClearCustomCoverCandidate:clearCoverCandidate,
            onRemoveAttachment: { id in change { $0.attachments.removeAll { $0.id == id } } },
            onViewAttachment: preview, onUndo: { history.undo();recordActiveRecovery() }, onRedo: { history.redo();recordActiveRecovery() },
            canUndo: history.canUndo, canRedo: history.canRedo,
            onFormat: { format in change { $0.format(format) } },
            onApplyStyle: { key,value,slashRange in
                guard !finishing else{return false}
                var updated=history.current
                guard updated.applyCommand(key:key,value:value,slashRange:slashRange) else{return false}
                history.replace(updated);recordActiveRecovery();return true
            },
            onAddTask: { value in change { $0.addTask(value) } },
            onToggleTask: { id in change { $0.toggleTask(id) } },
            onEditTask: { id,value in change { $0.editTask(id,text:value) } },
            onDeleteTask: { id in change { $0.deleteTask(id) } },
            onMoveTask: { from,to in change { $0.moveTask(from,to) } })
            .disabled(finishing || checkpointBusy)
            .accessibilityHidden(confirmation != nil)
            .overlay {
                switch confirmation {
                case .discard:
                    NotesDecisionCard(title: "Discard draft?", message: "Unsaved changes and staged files will be removed. Your saved note will not be changed.",
                        confirm: "Discard changes", cancel: "Keep editing", destructive:true,
                        alternative:"Save draft", alternativeAction:saveDraft,
                        action: discard, dismiss: { confirmation=nil })
                case .delete:
                    NotesDecisionCard(title:"Move note to Bin?",message:"The saved local note and its attached copies can be restored from Recently Deleted.",
                        confirm:"Move to Bin",cancel:"Keep editing",destructive:true,
                        action: { finish("Deleting note…") { try await onDelete(history.current);await clearExplicitDraftAfterCommit() } },dismiss:{ confirmation=nil })
                case .error:
                    NotesDecisionCard(title:"Editor unavailable",message:errorText,confirm:"Reload notebook",cancel:"Keep editing",
                        alternative:history.current.isExisting && history.current.validContent ? "Save text as new note" : nil,
                        alternativeAction:saveCopy,action:reloadAfterError,dismiss:{confirmation=nil})
                case .validation:
                    NotesDecisionCard(title:"Nothing to save",message:"Add a title, text, checklist task, attachment, your own cover or a sticker before saving the note.",confirm:"OK",
                        action:{confirmation=nil},dismiss:{confirmation=nil})
                case .mediaPending:
                    NotesDecisionCard(title:"Finish media first",message:voice.recording ? "Stop recording to attach your audio, then save the note." : "Wait for the current media operation to finish, then save. Your unsaved note remains here.",confirm:"Keep editing",action:{confirmation=nil},dismiss:{confirmation=nil})
                case .mediaError:
                    NotesDecisionCard(title:"Media unavailable",message:errorText,confirm:"OK",
                        action:{confirmation=nil},dismiss:{confirmation=nil})
                case nil:
                    if finishing || checkpointBusy || readingFile || voice.preparing || preparingPreviewID != nil {
                        VStack { ProgressView(finishing ? finishingLabel : checkpointBusy ? "Protecting draft…" : preparingPreviewID != nil ? "Preparing preview…" : readingFile ? (importingCover ? "Preparing cover…" : "Importing attachment…") : "Preparing microphone…").padding(12).background(p.surface,in:Capsule()); Spacer() }
                            .padding(.top,20).allowsHitTesting(false)
                    }
                }
            }
            .sheet(item:$fileRequest,onDismiss:{
                filePresentationPending=false
                if fileRequest==nil,!readingFile,let id=activeFileCheckpointID {
                    activeFileID=nil;activeFileCheckpointID=nil
                    if pendingCoverCandidate==nil {finishMediaHandoff(expectedID:id)}
                }
                publishPendingCover()
            }) { request in
                EditorFilePicker(request:request) { selected in picked(request,selected) }
            }
            .fullScreenCover(isPresented:$showScanner,onDismiss:{
                if let id=activeScannerID {
                    activeScannerID=nil;scannerResultHandled=false;finishMediaHandoff(expectedID:id)
                }
            }) {
                let presentedID=activeScannerID
                let receive:(Result<NoteAttachment?,Error>)->Void={result in
                    guard let presentedID,activeScannerID==presentedID,!scannerResultHandled else{return}
                    scannerResultHandled=true;showScanner=false
                    switch result {
                    case .success(let attachment): if let attachment { stage(attachment) }
                    case .failure(let error): failMedia(error)
                    }
                    finishMediaHandoff(expectedID:presentedID)
                }
                if paper{PaperScanFlow(done:receive)}
                else{EditorDocumentScanner(done:receive).ignoresSafeArea()}
            }
            .quickLookPreview($previewURL)
            .onChange(of:previewURL) { url in if url == nil { clearPreview() } }
            .onChange(of:confirmation){value in if value==nil{publishPendingCover()}}
            .interactiveDismissDisabled(dirty || hasStagedReminder || reminderStageUnavailable || previousSavedDraft != nil || mediaCheckpoint != nil || finishing || mediaBusy)
            .onChange(of:scenePhase) { phase in
                if phase == .background {
                    voice.stopForInterruption()
                    protectForBackground()
                }else if phase == .active,active,!finishing,!mediaBusy{activeRecovery.resume(history.current)}
            }
            .onReceive(NotificationCenter.default.publisher(for:AVAudioSession.interruptionNotification)) { notice in
                if let type=notice.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                   type==AVAudioSession.InterruptionType.began.rawValue {voice.stopForInterruption()}
            }
            .onAppear {
                active=true
                refreshStagedReminder()
                if !finishing,!mediaBusy{activeRecovery.resume(history.current)}
                // Consume only this explicit Home Scan entry intent, once.
                // Existing/recovered note editors and later appearances do
                // not launch a camera.
                if pendingInitialScan{
                    pendingInitialScan=false
                    Task{@MainActor in
                        await Task.yield()
                        if active && !finishing{scan()}
                    }
                }
            }
            .onChange(of:history.current.id){_ in refreshStagedReminder()}
            .onDisappear {
                // A full-screen native scanner/preview is a child presentation,
                // not abandonment of the originating draft.
                if finishing || (!mediaBusy && previewURL == nil) {
                    active=false;voice.cancel();clearPreview()
                    // A true unexpected disappearance is not confirmation to
                    // delete anything. The exact last durable copy remains.
                    if !finishing{protectForBackground()}
                }
            }
    }

    private func change(_ action: (inout EditorDraft)->Void) {
        guard !finishing else { return }
        var value=history.current;action(&value);history.replace(value);recordActiveRecovery()
    }
    private func recordActiveRecovery(){activeRecovery.observe(history.current)}
    private func protectForBackground(){
        guard !finishing,backgroundRecoveryOwner==nil else{return}
        // UIKit grants a genuinely bounded background interval. Expiration
        // does not claim that the pending write reached durable storage.
        let owner=UUID();backgroundRecoveryOwner=owner
        let task=UIApplication.shared.beginBackgroundTask(withName:"Grapsee editor recovery"){
            Task{@MainActor in endBackgroundRecovery(owner)}
        }
        backgroundRecoveryTask=task
        Task{@MainActor in
            guard backgroundRecoveryOwner==owner,!finishing,scenePhase == .background || !active else{
                endBackgroundRecovery(owner);return
            }
            // Read the latest actual editor value at this accepted owner,
            // not an old pre-suspension snapshot after foreground reentry.
            _=await activeRecovery.pauseAndFlush(history.current)
            let stillOwner=backgroundRecoveryOwner==owner
            endBackgroundRecovery(owner)
            if stillOwner,scenePhase == .active,active,!finishing,!mediaBusy{activeRecovery.resume(history.current)}
        }
    }
    private func endBackgroundRecovery(_ owner:UUID){
        guard backgroundRecoveryOwner==owner else{return}
        let token=backgroundRecoveryTask
        backgroundRecoveryTask = .invalid;backgroundRecoveryOwner=nil
        if token != .invalid{UIApplication.shared.endBackgroundTask(token)}
    }
    private func fail(_ error: Error) {
        errorText=(error as? LocalizedError)?.errorDescription ?? "Your draft is still here. The requested change could not be saved."
        confirmation = .error
    }
    private func failMedia(_ error: Error) {
        errorText=(error as? LocalizedError)?.errorDescription ?? "The selected media could not be attached."
        confirmation = .mediaError
    }
    private func finish(_ label:String="Saving…",afterJournal:(()async ->Void)?=nil,_ action:@escaping ()async throws->Void) {
        guard active,!finishing else { return }
        guard !mediaBusy else { confirmation = .mediaPending; return }
        finishingLabel=label;finishing=true;confirmation=nil
        Task { @MainActor in
            _=await activeRecovery.pauseAndFlush(history.current)
            guard active,finishing else{return}
            do {
                try await action()
                await clearCheckpointAfterSuccess()
                do{try await activeRecovery.removeAfterSuccess()}
                catch{onCleanupWarning("Your requested change succeeded, but an earlier recovery copy remains. A newer copy was not deleted.")}
                await afterJournal?()
                saveCopyFallback=nil;confirmation=nil;dismiss()
            } catch {
                if let fallback=saveCopyFallback{history=fallback;saveCopyFallback=nil}
                finishing=false;activeRecovery.resume(history.current);fail(error)
            }
        }
    }
    private func save() {
        guard !finishing else{return}
        guard !mediaBusy else{confirmation = .mediaPending;return}
        guard history.current.validContent else {
            if let fallback=saveCopyFallback{history=fallback;saveCopyFallback=nil;activeRecovery.resume(history.current)}
            confirmation = .validation;return
        }
        let edited=history.current
        finish("Saving note…") {
            try await onCommit(edited)
            await clearExplicitDraftAfterCommit()
        }
    }
    private func saveDraft() {
        let edited=history.current
        finish("Saving draft…") {
            guard previousSavedDraft==nil || exactSavedOwner != nil else{throw NotesError.changedOnDisk}
            try await onSaveDraft(edited,exactSavedOwner)
        }
    }
    private func reloadAfterError(){
        guard !finishing,!mediaBusy else{return}
        finishingLabel="Loading notes…";finishing=true;confirmation=nil
        Task { @MainActor in await onReload();finishing=false }
    }
    private func saveCopy() {
        guard !finishing,!mediaBusy else{return}
        let current=history.current
        finishingLabel="Loading notes…";finishing=true;confirmation=nil
        Task { @MainActor in
            // Preserve the exact original recovery identity before an
            // explicitly requested Save Copy changes the live draft ID.
            _=await activeRecovery.pauseAndFlush(current)
            await onReload()
            guard active,finishing,history.current.id==current.id,history.current.sameContent(current) else{return}
            var copy=EditorDraft(note:nil,folderId:current.folderId,kind:current.kind)
            copy.title=current.title;copy.body=current.body;copy.artworkIndex=current.artworkIndex;copy.paperCoverIndex=current.paperCoverIndex;copy.hideCover=current.hideCover;copy.checklistDueAt=current.checklistDueAt;copy.customCover=current.customCover;copy.themeIndex=current.themeIndex;copy.paperColor=current.paperColor;copy.penColor=current.penColor
            copy.richVersion=current.richVersion;copy.richRuns=current.richRuns;copy.typingStyles=current.typingStyles;copy.legacyTextSource=current.effectiveLegacySource
            copy.tags=current.tags;copy.pinned=current.pinned;copy.favorite=current.favorite;copy.archived=current.archived;copy.attachments=current.attachments
            copy.stickers=current.stickers;copy.templatePresentation=current.templatePresentation;copy.checklistRows=current.checklistRows?.copied(owner:copy.id);copy.inlineVisuals=current.inlineVisuals;copy.coverVisual=current.coverVisual;copy.paperVisual=current.paperVisual
            saveCopyFallback=history
            history=EditorHistory(copy);finishing=false;save()
        }
    }
    private func cancel() {
        guard !finishing else { return }
        if checkpointBusy{confirmation = .mediaPending;return}
        if mediaBusy { confirmation = .discard }
        else if dirty || hasStagedReminder || reminderStageUnavailable || previousSavedDraft != nil || mediaCheckpoint != nil || activeRecovery.ownsCopy { confirmation = .discard }
        else { dismiss() }
    }
    private func discard() {
        // The confirmation overlay can outlive a transition of the underlying
        // editor. Never invalidate a media owner or clear its durable recovery
        // checkpoint while the initial write or another cleanup is in flight.
        guard active,!finishing else{return}
        guard !checkpointBusy else{confirmation = .mediaPending;return}
        voice.cancel(); preparingPreviewID=nil;activeFileID=nil;activeFileCheckpointID=nil;filePresentationPending=false
        readingFile=false;fileRequest=nil;activeScannerID=nil;scannerResultHandled=false;showScanner=false
        importingCover=false;originalCoverCandidate=nil;customCoverCandidate=nil;pendingCoverCandidate=nil;coverPreviewCheckpointID=nil
        let draftID=history.current.id
        let staged:PaperReminder?=try? reminderService?.staged(draftID:draftID)
        finish("Discarding draft…",afterJournal:{
            if let reminderService,let staged{
                do{
                    if try await reminderService.cancelDraftIfUnowned(draftID:draftID,expected:staged){hasStagedReminder=false}
                }catch{onCleanupWarning("The draft was discarded, but its staged reminder could not be cleared safely.")}
            }
        }){
            try await clearCheckpointStrictAsync()
            if previousSavedDraft != nil{
                guard let exactSavedOwner else{throw NotesError.changedOnDisk}
                try await onDiscardDraft(exactSavedOwner)
            }
        }
    }
    private func refreshStagedReminder(){
        guard let reminderService else{hasStagedReminder=false;reminderStageUnavailable=false;return}
        do{
            hasStagedReminder=try reminderService.staged(draftID:history.current.id) != nil
            reminderStageUnavailable=false
        }catch{
            // Unknown is not a real staged reminder receipt; preserve the
            // draft by requiring the existing Back/discard decision.
            hasStagedReminder=false;reminderStageUnavailable=true
        }
    }
    private func beginMediaHandoff(_ kind:EditorMediaHandoff,onReady:@escaping(UUID)->Void) {
        guard active,!mediaBusy,!finishing else{return}
        let checkpoint=EditorMediaCheckpoint(kind:kind,draft:history.current,previousSavedDraft:previousSavedDraft,previousSavedDraftSHA256:previousSavedSHA256)
        let expected=exactMediaOwner
        guard mediaCheckpoint==nil || expected != nil else{
            errorText="The previous media recovery owner could not be verified. It has been kept.";confirmation = .mediaError;return
        }
        checkpointBusy=true
        Task { @MainActor in
            _=await activeRecovery.pauseAndFlush(checkpoint.draft)
            guard active,!finishing,checkpointBusy,exactMediaOwner==expected,
                  history.current.id==checkpoint.draft.id,history.current.sameContent(checkpoint.draft) else{
                checkpointBusy=false
                if active,!finishing{activeRecovery.resume(history.current)}
                return
            }
            do {
                let owned=try await onCheckpoint(checkpoint,expected)
                guard owned.checkpoint==checkpoint else{throw NotesError.changedOnDisk}
                mediaCheckpoint=owned.checkpoint;mediaCheckpointSHA256=owned.rawSHA256
                checkpointBusy=false
                guard active,!finishing else{return}
                onReady(checkpoint.id)
            } catch {
                checkpointBusy=false;activeRecovery.resume(history.current)
                errorText="The unsaved note could not be protected for the external media picker. No picker was opened."
                confirmation = .mediaError
            }
        }
    }
    private func finishMediaHandoff(expectedID:UUID) {
        guard active,let owner=exactMediaOwner,owner.checkpoint.id==expectedID,!checkpointBusy else{return}
        checkpointBusy=true
        Task { @MainActor in
            // The latest actual result (including a newly added attachment
            // or cover) must be durably protected before removing the older
            // media handoff. Never discard an older recovery copy on failure.
            let protected=await activeRecovery.pauseAndFlush(history.current)
            guard active,checkpointBusy,exactMediaOwner==owner else{
                checkpointBusy=false;return
            }
            guard protected else{
                checkpointBusy=false;activeRecovery.resume(history.current)
                errorText="The current edit remains open. Its earlier media recovery copy was kept because the latest recovery could not be saved."
                confirmation = .mediaError;return
            }
            do {
                try await onClearCheckpointAsync(owner)
                if exactMediaOwner==owner{mediaCheckpoint=nil;mediaCheckpointSHA256=nil}
            } catch {
                errorText="The media handoff ended, but its private recovery copy could not be cleared. Your current editor remains unchanged."
                confirmation = .mediaError
            }
            checkpointBusy=false;activeRecovery.resume(history.current)
        }
    }
    private func clearCoverCandidate(){
        originalCoverCandidate=nil;customCoverCandidate=nil;pendingCoverCandidate=nil
        let previewID=coverPreviewCheckpointID
        coverPreviewCheckpointID=nil
        if let previewID{finishMediaHandoff(expectedID:previewID)}
    }
    private func clearCheckpointStrictAsync()async throws {
        // Both the deliberate draft discard and the post-Save cleanup use the
        // same serialized, exact durable checkpoint ownership boundary.
        guard !checkpointBusy else{throw NotesError.changedOnDisk}
        guard mediaCheckpoint != nil else{return}
        guard let owner=exactMediaOwner else{throw NotesError.changedOnDisk}
        checkpointBusy=true
        defer{checkpointBusy=false}
        try await onClearCheckpointAsync(owner)
        guard exactMediaOwner==owner else{throw NotesError.changedOnDisk}
        mediaCheckpoint=nil;mediaCheckpointSHA256=nil
    }
    private func clearCheckpointAfterSuccess()async {
        do {try await clearCheckpointStrictAsync()}
        catch {onCleanupWarning("Your requested change succeeded, but an interrupted-media recovery copy remains. It has not overwritten your saved content.")}
    }
    private func clearExplicitDraftAfterCommit()async {
        guard previousSavedDraft != nil else{return}
        do {
            guard let exactSavedOwner else{throw NotesError.changedOnDisk}
            try await onDiscardDraft(exactSavedOwner)
        }
        catch {onCleanupWarning("Your requested change succeeded, but a saved draft could not be cleared safely. A newer draft has not been deleted.")}
    }

    private func stage(_ attachment:NoteAttachment) {
        guard active,!finishing else{return}
        change { $0.attachments.append(attachment) }
    }
    private func openFiles(imageOnly:Bool) {openFile(imageOnly ? .image:.file)}
    private func openFile(_ purpose:EditorFilePurpose) {
        guard !mediaBusy,!finishing else{return}
        let kind:EditorMediaHandoff=(purpose == .cover || purpose == .originalCover) ? .cover:purpose == .image ? .image:.file
        beginMediaHandoff(kind){checkpointID in
            if purpose == .cover || purpose == .originalCover{originalCoverCandidate=nil;customCoverCandidate=nil;pendingCoverCandidate=nil;coverPreviewCheckpointID=nil}
            let request=EditorFileRequest(purpose:purpose,checkpointID:checkpointID)
            activeFileID=request.id;activeFileCheckpointID=checkpointID
            filePresentationPending=true;fileRequest=request
        }
    }
    private func publishPendingCover() {
        guard !filePresentationPending,!readingFile,active,!finishing,
              let candidate=pendingCoverCandidate else{return}
        // A Save tap during import may open the pending-media decision. Keep
        // the selected image staged until that decision closes; do not silently
        // throw away an otherwise successful picker result.
        guard confirmation==nil else{return}
        pendingCoverCandidate=nil
        // Keep the original draft checkpoint through the actual staged
        // preview. If iOS terminates now, recover writing and reselect image.
        coverPreviewCheckpointID=mediaCheckpoint?.id
        customCoverCandidate=candidate
    }
    private func picked(_ request:EditorFileRequest,_ url:URL?) {
        guard activeFileID==request.id,fileRequest?.id==request.id else{return}
        fileRequest=nil
        guard let url else{finishMediaHandoff(expectedID:request.checkpointID);return}
        readingFile=true;importingCover=(request.purpose == .cover || request.purpose == .originalCover)
        Task {
            do {
                if request.purpose == .originalCover{
                    let pair=try await Task.detached(priority:.userInitiated){()throws->(PaperVisual,NoteCoverImage) in
                        let file=try EditorMedia.readSelected(url,sourceKind:.image)
                        let visual=try PaperPortableMediaImport.make(data:file.data,name:file.name)
                        return(visual,try EditorMedia.coverThumbnail(visual.display))
                    }.value
                    guard activeFileID==request.id,active else{return}
                    originalCoverCandidate=pair.0;pendingCoverCandidate=pair.1
                }else if request.purpose == .cover {
                    let image=try await Task.detached(priority:.userInitiated){try EditorMedia.readCover(url)}.value
                    guard activeFileID==request.id,active else{return}
                    pendingCoverCandidate=image
                } else {
                    let attachment=try await Task.detached(priority:.userInitiated){try EditorMedia.readSelected(url,sourceKind:request.purpose == .image ? .image:.file)}.value
                    guard activeFileID==request.id,active else{return}
                    stage(attachment)
                }
            } catch {if activeFileID==request.id,active{failMedia(error)}}
            if activeFileID==request.id {
                activeFileID=nil;readingFile=false;importingCover=false
                if pendingCoverCandidate==nil {finishMediaHandoff(expectedID:request.checkpointID)}
                if !filePresentationPending {activeFileCheckpointID=nil;publishPendingCover()}
            }
        }
    }
    private func scan() {
        guard !mediaBusy,!finishing else{return}
        guard paper || VNDocumentCameraViewController.isSupported else{failMedia(EditorMediaError.cameraUnsupported);return}
        beginMediaHandoff(.scan){checkpointID in
            activeScannerID=checkpointID;scannerResultHandled=false;showScanner=true
        }
    }
    private func record() {
        guard !finishing, !readingFile,activeFileID==nil,!showScanner else{return}
        voice.toggle { result in
            guard active else{return}
            switch result {case .success(let attachment):stage(attachment);case .failure(let error):failMedia(error)}
        }
    }
    private func preview(_ attachment:NoteAttachment) {
        guard previewURL==nil,!mediaBusy,!finishing,history.current.attachments.contains(attachment) else{return}
        let token=UUID()
        preparingPreviewID=token
        Task { @MainActor in
            defer{if preparingPreviewID==token{preparingPreviewID=nil}}
            do {
                let prepared=try await Task.detached(priority:.userInitiated) { ()throws->(URL,URL) in
                    let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
                    do{
                        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:false)
                        let name=attachment.name.replacingOccurrences(of:"/",with:"_").replacingOccurrences(of:"\\",with:"_")
                        guard !name.isEmpty,name != ".",name != "..",!name.unicodeScalars.contains(where:{CharacterSet.controlCharacters.contains($0)}) else{throw EditorMediaError.invalidFile}
                        let url=dir.appendingPathComponent(name)
                        try attachment.data.write(to:url,options:[.atomic,.completeFileProtection])
                        return (dir,url)
                    }catch{try? FileManager.default.removeItem(at:dir);throw error}
                }.value
                guard preparingPreviewID==token,active,!finishing,history.current.attachments.contains(attachment) else{
                    try? FileManager.default.removeItem(at:prepared.0);return
                }
                previewDirectory=prepared.0;previewURL=prepared.1
            }catch{if preparingPreviewID==token,active{failMedia(error)}}
        }
    }
    private func clearPreview() {
        if let previewDirectory {try? FileManager.default.removeItem(at:previewDirectory)}
        previewDirectory=nil;previewURL=nil
    }
}


// Private live Paper scanner. The only camera entry is the user's Scan
// action after the existing draft media checkpoint succeeds. All detection,
// filters, OCR and PDF preparation execute on-device.
private enum PaperScanMode:String,CaseIterable,Sendable {case document="Document",receipt="Receipt",book="Book"}
private enum PaperScanFilter:String,CaseIterable,Sendable {case original="Original",colour="Colour",grey="Grey",bw="B&W"}
private struct PaperScanQuad:Equatable,Sendable{
    var points:[CGPoint]
    static var full:Self{.init(points:[CGPoint(x:0,y:1),CGPoint(x:1,y:1),CGPoint(x:1,y:0),CGPoint(x:0,y:0)])}
    static func from(_ rectangle:VNRectangleObservation)->Self{
        .init(points:[rectangle.topLeft,rectangle.topRight,rectangle.bottomRight,rectangle.bottomLeft])
    }
    var valid:Bool{
        guard points.count==4,points.allSatisfy({$0.x.isFinite && $0.y.isFinite && (0...1).contains($0.x) && (0...1).contains($0.y)}) else{return false}
        let signs=(0..<4).map{i->CGFloat in
            let a=points[i],b=points[(i+1)%4],c=points[(i+2)%4]
            return (b.x-a.x)*(c.y-b.y)-(b.y-a.y)*(c.x-b.x)
        }
        return signs.allSatisfy{$0 < -0.0005} || signs.allSatisfy{$0 > 0.0005}
    }
    func distance(_ other:Self)->CGFloat{
        guard other.points.count==points.count else{return 1}
        return zip(points,other.points).map{hypot($0.0.x-$0.1.x,$0.0.y-$0.1.y)}.max() ?? 1
    }
}
private struct PaperScanPage:Identifiable,Equatable,Sendable{
    let id=UUID()
    let source:Data
    var rotation=0
    var quad:PaperScanQuad?
    var filter:PaperScanFilter = .colour
}
private enum PaperScanImage{
    static func normalize(_ data:Data,maxSide:Int=1800)throws->Data{
        guard !data.isEmpty,data.count<=45*1024*1024,
            let source=CGImageSourceCreateWithData(data as CFData,[kCGImageSourceShouldCache:false] as CFDictionary),
            let info=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
            let width=info[kCGImagePropertyPixelWidth] as? NSNumber,let height=info[kCGImagePropertyPixelHeight] as? NSNumber,
            width.intValue>0,height.intValue>0,width.intValue<=12000,height.intValue<=12000,
            Int64(width.intValue)*Int64(height.intValue)<=60_000_000,
            let image=CGImageSourceCreateThumbnailAtIndex(source,0,[
                kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,
                kCGImageSourceThumbnailMaxPixelSize:maxSide,kCGImageSourceShouldCacheImmediately:true
            ] as CFDictionary),
            let result=UIImage(cgImage:image).jpegData(compressionQuality:0.85),!result.isEmpty,result.count<=10*1024*1024 else{throw EditorMediaError.invalidFile}
        return result
    }
    static func rectangle(_ data:Data)->PaperScanQuad?{
        guard let image=UIImage(data:data)?.cgImage else{return nil}
        let request=VNDetectRectanglesRequest();request.maximumObservations=1;request.minimumConfidence=0.65;request.minimumSize=0.15
        try? VNImageRequestHandler(cgImage:image,orientation:.up).perform([request])
        guard let observation=request.results?.first else{return nil}
        let quad=PaperScanQuad.from(observation);return quad.valid ? quad:nil
    }
    static func render(_ page:PaperScanPage,crop:Bool=true,filtered:Bool=true,maxSide:Int=1800)throws->CGImage{
        guard var image=CIImage(data:page.source) else{throw EditorMediaError.invalidFile}
        for _ in 0..<((page.rotation%4+4)%4){image=image.oriented(.right)}
        image=image.transformed(by:CGAffineTransform(translationX:-image.extent.minX,y:-image.extent.minY))
        if crop,let quad=page.quad,quad.valid{
            let extent=image.extent
            func vector(_ index:Int)->CIVector{let point=quad.points[index];return CIVector(x:point.x*extent.width,y:point.y*extent.height)}
            image=image.applyingFilter("CIPerspectiveCorrection",parameters:[
                "inputTopLeft":vector(0),"inputTopRight":vector(1),"inputBottomRight":vector(2),"inputBottomLeft":vector(3)
            ])
        }
        if filtered{
            switch page.filter{
            case .original:break
            case .colour:image=image.applyingFilter("CIColorControls",parameters:["inputSaturation":1.05,"inputContrast":1.12,"inputBrightness":0.015])
            case .grey:image=image.applyingFilter("CIColorControls",parameters:["inputSaturation":0,"inputContrast":1.2])
            case .bw:image=image.applyingFilter("CIColorControls",parameters:["inputSaturation":0,"inputContrast":2.2]).applyingFilter("CIColorPosterize",parameters:["inputLevels":2])
            }
        }
        let extent=image.extent
        guard extent.width>1,extent.height>1,extent.width.isFinite,extent.height.isFinite else{throw EditorMediaError.invalidFile}
        let scale=min(1,CGFloat(maxSide)/max(extent.width,extent.height))
        image=image.transformed(by:CGAffineTransform(translationX:-extent.minX,y:-extent.minY)).transformed(by:CGAffineTransform(scaleX:scale,y:scale))
        guard let result=CIContext(options:[.cacheIntermediates:false]).createCGImage(image,from:image.extent) else{throw EditorMediaError.invalidFile}
        return result
    }
    static func pdf(_ pages:[PaperScanPage])throws->NoteAttachment{
        guard !pages.isEmpty,pages.count<=24 else{throw EditorMediaError.invalidFile}
        let bounds=CGRect(x:0,y:0,width:612,height:792)
        for side in [1800,1200,850,600]{
            // Bound raster memory by rendering each page and immediately
            // consuming it in the PDF context rather than retaining all images.
            var failed=false
            let renderer=UIGraphicsPDFRenderer(bounds:bounds)
            let data=renderer.pdfData{context in
                for page in pages{
                    autoreleasepool{
                        guard let raster=try? render(page,maxSide:side) else{failed=true;return}
                        let image=UIImage(cgImage:raster),scale=min(bounds.width/image.size.width,bounds.height/image.size.height)
                        let w=image.size.width*scale,h=image.size.height*scale
                        context.beginPage()
                        image.draw(in:CGRect(x:(bounds.width-w)/2,y:(bounds.height-h)/2,width:w,height:h))
                    }
                }
            }
            if failed{throw EditorMediaError.invalidFile}
            if !data.isEmpty && data.count<=10*1024*1024{return NoteAttachment(name:"Scanned document.pdf",data:data,addedAt:Date(),sourceKind:.scan)}
        }
        throw EditorMediaError.invalidFile
    }
}
private struct PaperScanPhotoFile:Transferable{
    let bytes:Data
    static var transferRepresentation:some TransferRepresentation{
        FileRepresentation(importedContentType:.image){received in
            let url=received.file,values=try url.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey])
            guard values.isRegularFile==true,let size=values.fileSize,size>0,size<=45*1024*1024 else{throw EditorMediaError.invalidFile}
            return Self(bytes:try PaperScanImage.normalize(Data(contentsOf:url)))
        }
    }
}
private final class PaperScanCamera:NSObject,ObservableObject,AVCapturePhotoCaptureDelegate,AVCaptureVideoDataOutputSampleBufferDelegate,@unchecked Sendable{
    let session=AVCaptureSession()
    @Published private(set) var available=false
    @Published private(set) var status="Starting camera…"
    @Published private(set) var quad:PaperScanQuad?
    @Published private(set) var aspect:CGFloat=3.0/4.0
    @Published private(set) var captured:Data?
    @Published private(set) var taking=false
    @Published private(set) var flashAvailable=false
    private let queue=DispatchQueue(label:"grapsee.paper.scan.capture",qos:.userInitiated)
    private let photo=AVCapturePhotoOutput()
    private let video=AVCaptureVideoDataOutput()
    private var configured=false
    private var running=false
    private var device:AVCaptureDevice?
    private var auto=false
    private var flash=false
    private var mode:PaperScanMode = .document
    private var pending=false
    private var stable=0
    private var previous:PaperScanQuad?
    private var lastSample:TimeInterval=0
    private var runGeneration=UUID()
    private var pendingID:Int64?
    private var pendingGeneration:UUID?
    // UI lifecycle changes happen on the main queue; the serial session
    // queue owns configuration and each exact pending capture identity.
    private var wantsRunning=false
    private var uiGeneration=UUID()
    private var deliveryGeneration=UUID()
    func start(){
        guard !wantsRunning else{return}
        wantsRunning=true;uiGeneration=UUID()
        available=false;quad=nil;taking=false;captured=nil
        let generation=uiGeneration
        guard AVCaptureDevice.default(.builtInWideAngleCamera,for:.video,position:.back) != nil else{
            status="Camera unavailable on this device. Choose a photo to scan.";available=false;return
        }
        switch AVCaptureDevice.authorizationStatus(for:.video){
        case .authorized:resume(generation:generation)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for:.video){[weak self] granted in
                DispatchQueue.main.async{guard let self,self.wantsRunning,self.uiGeneration==generation else{return};if granted{self.resume(generation:generation)}else{self.status="Camera permission denied. Choose a photo instead."}}
            }
        default:status="Camera permission is unavailable. Choose a photo instead."
        }
    }
    private func resume(generation:UUID){
        guard wantsRunning,uiGeneration==generation else{return}
        queue.async{[weak self] in
            guard let self else{return}
            if !self.configured{
                guard let device=AVCaptureDevice.default(.builtInWideAngleCamera,for:.video,position:.back),
                      let input=try? AVCaptureDeviceInput(device:device) else{self.report("Camera unavailable.",generation:generation);return}
                self.session.beginConfiguration();self.session.sessionPreset = .photo
                guard self.session.canAddInput(input),self.session.canAddOutput(self.photo),self.session.canAddOutput(self.video) else{
                    self.session.commitConfiguration();self.report("Camera capture is unavailable.",generation:generation);return
                }
                self.session.addInput(input);self.session.addOutput(self.photo);self.session.addOutput(self.video)
                self.video.alwaysDiscardsLateVideoFrames=true
                self.video.setSampleBufferDelegate(self,queue:self.queue)
                if let connection=self.video.connection(with:.video),connection.isVideoOrientationSupported{connection.videoOrientation = .portrait}
                if let connection=self.photo.connection(with:.video),connection.isVideoOrientationSupported{connection.videoOrientation = .portrait}
                self.device=device;self.configured=true
                self.session.commitConfiguration()
            }
            guard !self.running else{return}
            self.running=true;self.runGeneration=UUID();self.deliveryGeneration=generation;self.stable=0;self.previous=nil
            self.session.startRunning()
            let active=self.session.isRunning
            let supportsFlash=self.device?.hasFlash==true
            DispatchQueue.main.async{
                guard self.wantsRunning,self.uiGeneration==generation else{return}
                self.available=active;self.flashAvailable=supportsFlash;self.status=active ? "Position the page in the frame":"Camera could not start."
            }
        }
    }
    func stop(){
        wantsRunning=false;uiGeneration=UUID()
        available=false;quad=nil;taking=false;captured=nil
        let stoppedGeneration=uiGeneration
        queue.async{[weak self] in
            guard let self else{return}
            self.running=false;self.runGeneration=UUID();self.stable=0;self.previous=nil;self.pending=false;self.pendingID=nil;self.pendingGeneration=nil
            if self.session.isRunning{self.session.stopRunning()}
            DispatchQueue.main.async{guard self.uiGeneration==stoppedGeneration else{return};self.available=false;self.quad=nil;self.taking=false}
        }
    }
    func set(mode:PaperScanMode,auto:Bool,flash:Bool){
        queue.async{[weak self] in self?.mode=mode;self?.auto=auto;self?.flash=flash;self?.stable=0}
    }
    func capture(){
        queue.async{[weak self] in self?.takePicture()}
    }
    func clearCaptured(){captured=nil}
    private func report(_ message:String,generation:UUID){DispatchQueue.main.async{guard self.wantsRunning,self.uiGeneration==generation else{return};self.status=message}}
    private func takePicture(){
        guard running,session.isRunning,!pending else{return}
        pending=true;stable=0
        let settings=AVCapturePhotoSettings()
        pendingID=settings.uniqueID;pendingGeneration=runGeneration
        if device?.hasFlash==true{settings.flashMode=flash ? .on:.off}
        let generation=deliveryGeneration
        DispatchQueue.main.async{guard self.wantsRunning,self.uiGeneration==generation else{return};self.taking=true;self.status="Capturing page…"}
        photo.capturePhoto(with:settings,delegate:self)
    }
    func photoOutput(_ output:AVCapturePhotoOutput,didFinishProcessingPhoto result:AVCapturePhoto,error:Error?){
        queue.async{[weak self] in
            guard let self else{return}
            guard self.running,self.pending,self.pendingID==result.resolvedSettings.uniqueID,self.pendingGeneration==self.runGeneration else{return}
            self.pending=false;self.pendingID=nil;self.pendingGeneration=nil
            let generation=self.deliveryGeneration
            guard error==nil,let raw=result.fileDataRepresentation(),let normalized=try? PaperScanImage.normalize(raw) else{
                DispatchQueue.main.async{guard self.wantsRunning,self.uiGeneration==generation else{return};self.taking=false;self.status="Page could not be captured. Try again."};return
            }
            self.auto=false
            DispatchQueue.main.async{guard self.wantsRunning,self.uiGeneration==generation else{return};self.taking=false;self.captured=normalized}
        }
    }
    func captureOutput(_ output:AVCaptureOutput,didOutput sampleBuffer:CMSampleBuffer,from connection:AVCaptureConnection){
        guard running,!pending,let buffer=CMSampleBufferGetImageBuffer(sampleBuffer) else{return}
        let now=ProcessInfo.processInfo.systemUptime
        guard now-lastSample>=0.24 else{return};lastSample=now
        let width=CVPixelBufferGetWidth(buffer),height=CVPixelBufferGetHeight(buffer)
        let request=VNDetectRectanglesRequest();request.maximumObservations=1;request.minimumConfidence=0.70
        request.minimumSize=0.18;request.quadratureTolerance=mode == .book ? 35:24
        // The video output is portrait-oriented, with Vision coordinates
        // normalized relative to the actual delivered raster.
        request.minimumAspectRatio=mode == .receipt ? 0.20:0.38
        try? VNImageRequestHandler(cvPixelBuffer:buffer,orientation:.up).perform([request])
        let observed=request.results?.first.map(PaperScanQuad.from)
        let detected=observed?.valid==true ? observed:nil
        if let detected{
            stable=(previous.map{detected.distance($0)<0.018} ?? false) ? stable+1:1
            previous=detected
        }else{stable=0;previous=nil}
        let instruction=detected==nil ? "Position the page in the frame":stable>=2 ? "Hold steady":"Align page"
        let generation=deliveryGeneration
        DispatchQueue.main.async{
            if self.available && self.wantsRunning && self.uiGeneration==generation{
                self.aspect=height>0 ? CGFloat(width)/CGFloat(height):3.0/4.0
                self.quad=detected;self.status=instruction
            }
        }
        if auto && stable>=5{takePicture()}
    }
}
private final class PaperCameraPreviewView:UIView{
    override class var layerClass:AnyClass{AVCaptureVideoPreviewLayer.self}
    var previewLayer:AVCaptureVideoPreviewLayer{layer as! AVCaptureVideoPreviewLayer}
}
private struct PaperCameraPreview:UIViewRepresentable{
    let session:AVCaptureSession
    func makeUIView(context:Context)->PaperCameraPreviewView{
        let view=PaperCameraPreviewView();view.previewLayer.session=session;view.previewLayer.videoGravity = .resizeAspect
        if let connection=view.previewLayer.connection,connection.isVideoOrientationSupported{connection.videoOrientation = .portrait}
        return view
    }
    func updateUIView(_ view:PaperCameraPreviewView,context:Context){
        if let connection=view.previewLayer.connection,connection.isVideoOrientationSupported{connection.videoOrientation = .portrait}
    }
}
private func paperFittedRect(_ size:CGSize,aspect:CGFloat)->CGRect{
    let width=min(size.width,size.height*max(0.05,aspect)),height=min(size.height,width/max(0.05,aspect))
    return CGRect(x:(size.width-width)/2,y:(size.height-height)/2,width:width,height:height)
}
private func paperScanPath(_ quad:PaperScanQuad,rect:CGRect)->Path{
    Path{path in
        guard quad.points.count==4 else{return}
        for (index,point) in quad.points.enumerated(){
            let mapped=CGPoint(x:rect.minX+point.x*rect.width,y:rect.minY+(1-point.y)*rect.height)
            if index==0{path.move(to:mapped)}else{path.addLine(to:mapped)}
        }
        path.closeSubpath()
    }
}
private struct PaperScanFlow:View{
    let done:(Result<NoteAttachment?,Error>)->Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var scene
    @StateObject private var camera=PaperScanCamera()
    @State private var mode:PaperScanMode = .document
    @State private var automatic=false
    @State private var flash=false
    @State private var pages:[PaperScanPage]=[]
    @State private var index=0
    @State private var reviewing=false
    @State private var retakeIndex:Int?
    @State private var photo:PhotosPickerItem?
    @State private var busy=false
    @State private var closed=false
    @State private var error:String?
    @State private var cropping=false
    @State private var cropCandidate=PaperScanQuad.full
    @State private var cropImage:UIImage?
    @State private var rendered:UIImage?
    @State private var filters:[PaperScanFilter:UIImage]=[:]
    private struct ReviewKey:Equatable,Sendable{
        let page:PaperScanPage?
        let life:UUID
        let reviewing:Bool
        let foreground:Bool
    }
    @State private var displayedReviewKey:ReviewKey?
    @State private var reviewRenderFailed=false
    @State private var reviewOperationToken:UUID?
    @State private var recognized:String?
    @State private var recognizeOpen=false
    @State private var showDiscard=false
    @State private var fixtureLoaded=false
    @State private var scanAcceptToken:UUID?
    @State private var scanLife=UUID()
    @State private var scanVisible=true
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    private var current:PaperScanPage?{pages.indices.contains(index) ? pages[index]:nil}
    private var reviewKey:ReviewKey{
        .init(page:current,life:scanLife,reviewing:reviewing && !closed && scanVisible,foreground:scene == .active)
    }
    private var reviewReady:Bool{
        let key=reviewKey
        return key.reviewing && key.foreground && key.page != nil && displayedReviewKey==key && rendered != nil && cropImage != nil
    }
    private var reviewFailure:Bool{displayedReviewKey==reviewKey && reviewRenderFailed}
    private var currentReviewImage:UIImage?{reviewReady ? (cropping ? cropImage:rendered):nil}
    private var currentReviewDescription:String{
        guard let current else{return ""}
        return "Page "+String(index+1)+" of "+String(pages.count)+", "+current.filter.rawValue+", "+String(current.rotation*90)+" degrees"
    }
    var body:some View{
        VStack(spacing:0){
            if reviewing{reviewHeader;reviewBody}
            else{captureHeader;captureBody}
            if let error{PaperCopy(value:error,size:12,color:p.destructive).padding(.horizontal,15).padding(.vertical,6)}
        }.background(p.background.ignoresSafeArea()).foregroundStyle(p.text).buttonStyle(.plain)
            .interactiveDismissDisabled(true)
            .task{await begin()}
            .onAppear{scanVisible=true}
            .onDisappear{
                scanVisible=false;scanLife=UUID();scanAcceptToken=nil;reviewOperationToken=nil
                displayedReviewKey=nil;rendered=nil;cropImage=nil;filters=[:];busy=false;camera.stop()
            }
            .onChange(of:scene){phase in
                if phase != .active{camera.stop()}
                else if !reviewing && !closed{camera.start()}
            }
            .onChange(of:mode){_ in updateCamera()}
            .onChange(of:automatic){_ in updateCamera()}
            .onChange(of:flash){_ in updateCamera()}
            .onChange(of:camera.captured){bytes in if let bytes{camera.clearCaptured();accept(bytes)}}
            .onChange(of:photo){item in
                guard let item,!busy,scanVisible else{return};photo=nil;busy=true
                let life=scanLife
                Task{@MainActor in
                    defer{if scanAcceptToken==nil{busy=false}}
                    do{guard let loaded=try await item.loadTransferable(type:PaperScanPhotoFile.self) else{throw EditorMediaError.invalidFile};guard !closed,scanVisible,scanLife==life else{return};accept(loaded.bytes)}
                    catch{
                        if !closed,scanVisible,scanLife==life{self.error="The chosen image could not be scanned."}
                    }
                }
            }
            .task(id:reviewKey){await refreshReview(reviewKey)}
            .confirmationDialog("Discard scanned pages?",isPresented:$showDiscard,titleVisibility:.visible){
                Button("Discard scan",role:.destructive){close(.success(nil))}
                Button("Keep scanning",role:.cancel){}
            }message:{Text("The original editor draft is preserved. Unsaved scan pages will be discarded.")}
            .sheet(isPresented:$recognizeOpen){
                VStack(spacing:16){
                    PaperCopy(value:"Recognized text",size:20,bold:true,color:p.text)
                    ScrollView{Text(recognized ?? "No text was recognized.").textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)}
                    Button("Copy text"){if let recognized{UIPasteboard.general.string=recognized};recognizeOpen=false}.disabled(recognized?.isEmpty != false).frame(minHeight:44)
                    Button("Close"){recognizeOpen=false}.frame(minHeight:44)
                }.padding(22).background(p.background.ignoresSafeArea())
            }
    }
    private func begin()async{
        guard !fixtureLoaded else{return};fixtureLoaded=true
        #if DEBUG
        if PaperBatchCFixture.requested && ProcessInfo.processInfo.arguments.contains("--paper-scan-review-fixture"){
            do{
                let inputs=try PaperBatchCFixture.scanPages()
                pages=try inputs.map{raw in let data=try PaperScanImage.normalize(raw);return PaperScanPage(source:data,quad:PaperScanImage.rectangle(data))}
                guard !pages.isEmpty,pages.count<=24 else{throw EditorMediaError.invalidFile}
                index=0;reviewing=true
            }catch{self.error="The separate scan review test document could not be read."}
            return
        }
        #endif
        camera.start();updateCamera()
    }
    private func close(_ result:Result<NoteAttachment?,Error>){
        guard !closed else{return}
        closed=true;scanAcceptToken=nil;reviewOperationToken=nil;displayedReviewKey=nil
        rendered=nil;cropImage=nil;filters=[:];camera.stop();done(result)
    }
    private func updateCamera(){camera.set(mode:mode,auto:automatic,flash:flash)}
    private func iconButton(_ name:String,_ label:String,_ id:String,disabled:Bool=false,action:@escaping()->Void)->some View{
        Button(action:action){
            GrapseePaperIcon(name:name,size:21,color:disabled ? p.muted:p.text).frame(width:44,height:44).contentShape(Rectangle())
        }.disabled(disabled).accessibilityLabel(label).accessibilityIdentifier(id)
    }
    private var captureHeader:some View{
        ZStack{
            PaperCopy(value:"Scan document",size:17.2,bold:true,color:p.text)
            HStack(spacing:0){
                iconButton("X","Close scanner","paper-scan-close"){if pages.isEmpty{close(.success(nil))}else{showDiscard=true}}
                Spacer()
                iconButton(flash ? "Zap":"ZapOff",flash ? "Turn flash off":"Turn flash on","paper-scan-flash",disabled:!camera.flashAvailable){flash.toggle()}
                Menu{
                    Toggle("Auto capture",isOn:$automatic)
                    Toggle("Flash",isOn:$flash).disabled(!camera.flashAvailable)
                }label:{GrapseePaperIcon(name:"Settings2",size:20,color:p.text).frame(width:44,height:44).contentShape(Rectangle())}
                    .accessibilityLabel("Scan settings").accessibilityIdentifier("paper-scan-settings")
            }.padding(.horizontal,7)
        }
    }
    private var captureBody:some View{
        VStack(spacing:12){
            GeometryReader{geo in
                ZStack(alignment:.top){
                    if camera.available{
                        PaperCameraPreview(session:camera.session).background(Color.black)
                            .accessibilityElement(children:.ignore).accessibilityLabel("Live camera image").accessibilityIdentifier("paper-scan-native-preview")
                        if let quad=camera.quad{
                            let rect=paperFittedRect(geo.size,aspect:camera.aspect)
                            paperScanPath(quad,rect:rect).fill(p.action.opacity(0.13))
                            paperScanPath(quad,rect:rect).stroke(p.action,lineWidth:2)
                        }
                    }else{
                        p.fill
                        VStack(spacing:12){
                            GrapseePaperIcon(name:"Scan",size:38,color:p.secondary)
                            PaperCopy(value:camera.status,size:15,color:p.secondary).multilineTextAlignment(.center)
                            Text("No camera image is being displayed.").font(.caption).foregroundStyle(p.secondary)
                        }.padding(22).frame(maxWidth:.infinity,maxHeight:.infinity)
                    }
                    if camera.available{
                        HStack(spacing:7){
                            GrapseePaperIcon(name:"Scan",size:15,color:.white)
                            PaperCopy(value:camera.status,size:13,bold:true,color:.white)
                        }.padding(.horizontal,14).frame(minHeight:32).background(.black.opacity(0.65),in:Capsule()).padding(.top,12)
                    }
                }.clipped()
            }.frame(maxHeight:.infinity)
            HStack(spacing:3){
                ForEach(PaperScanMode.allCases,id:\.self){value in
                    Button{mode=value}label:{
                        PaperCopy(value:value.rawValue,size:13.5,bold:mode==value,color:mode==value ? p.action:p.text)
                            .frame(maxWidth:.infinity,minHeight:44).background(mode==value ? p.selectedSegment:Color.clear,in:RoundedRectangle(cornerRadius:10)).contentShape(Rectangle())
                    }.accessibilityIdentifier("paper-scan-mode-"+value.rawValue.lowercased()).accessibilityAddTraits(mode==value ? .isSelected:[])
                }
            }.padding(3).background(p.fill,in:RoundedRectangle(cornerRadius:13)).padding(.horizontal,22)
            HStack{
                PhotosPicker(selection:$photo,matching:.images){
                    GrapseePaperIcon(name:"Images",size:25,color:p.text).frame(width:60,height:54).contentShape(Rectangle())
                }.disabled(busy || pages.count>=24 && retakeIndex==nil).accessibilityLabel("Choose document photo").accessibilityIdentifier("paper-scan-import")
                Spacer()
                Button{camera.capture()}label:{
                    ZStack{Circle().strokeBorder(p.action,lineWidth:2).frame(width:72,height:72);Circle().fill(p.primaryFill).frame(width:58,height:58)
                        if camera.taking || busy{ProgressView().tint(p.onPrimary)}
                    }.contentShape(Rectangle())
                }.disabled(!camera.available || camera.taking || busy || pages.count>=24 && retakeIndex==nil).accessibilityIdentifier("paper-scan-shutter").accessibilityLabel("Capture page")
                Spacer()
                Button{
                    if !pages.isEmpty{camera.stop();reviewing=true;retakeIndex=nil}
                }label:{
                    ZStack(alignment:.topTrailing){
                        GrapseePaperIcon(name:"FileText",size:23,color:p.action).frame(width:44,height:52).background(p.fill,in:RoundedRectangle(cornerRadius:8))
                        Text(String(pages.count)).font(.caption2.weight(.bold)).foregroundStyle(p.onPrimary).padding(4).background(p.primaryFill,in:Circle()).offset(x:4,y:-4)
                    }.frame(width:60,height:54).contentShape(Rectangle())
                }.disabled(pages.isEmpty).accessibilityLabel("Review scanned pages").accessibilityValue(String(pages.count)).accessibilityIdentifier("paper-scan-review")
            }.padding(.horizontal,25)
            Toggle("Auto capture",isOn:$automatic).font(GrapseePaperTypography.font(12,bold:true)).tint(p.primaryFill).frame(minHeight:44).padding(.horizontal,22).accessibilityIdentifier("paper-scan-auto")
        }.padding(.bottom,4)
    }
    private func accept(_ data:Data){
        guard !closed,scanVisible,!reviewing,scanAcceptToken==nil,retakeIndex != nil || pages.count<24 else{return}
        camera.stop();error=nil
        let replace=retakeIndex,token=UUID()
        scanAcceptToken=token;busy=true
        Task{@MainActor in
            defer{if scanAcceptToken==token{scanAcceptToken=nil;busy=false}}
            let quad=await Task.detached(priority:.utility){PaperScanImage.rectangle(data)}.value
            guard !closed,scanVisible,scanAcceptToken==token else{return}
            let page=PaperScanPage(source:data,quad:quad)
            if let replace,pages.indices.contains(replace){pages[replace]=page;index=replace}
            else{pages.append(page);index=pages.count-1}
            retakeIndex=nil;reviewing=true;cropping=false
        }
    }
    private var reviewHeader:some View{
        ZStack{
            PaperCopy(value:"Review scan",size:17.2,bold:true,color:p.text)
            HStack{
                iconButton("ChevronLeft","Back to camera","paper-scan-back",disabled:busy){returnToCamera(retake:nil)}
                Spacer()
                Button{
                    if cropping{applyCrop()}else{savePDF()}
                }label:{
                    PaperCopy(value:cropping ? "Apply":"Save",size:15,bold:true,color:p.action).frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                }.disabled(busy || pages.isEmpty || !reviewReady).accessibilityIdentifier(cropping ? "paper-scan-apply-crop":"paper-scan-save")
            }.padding(.horizontal,12)
        }
    }
    private var reviewBody:some View{
        VStack(spacing:10){
            GeometryReader{geo in
                let image=currentReviewImage
                let aspect=image.map{$0.size.width/max(1,$0.size.height)} ?? 0.75
                let rect=paperFittedRect(geo.size,aspect:aspect)
                ZStack{
                    p.fill
                    if let image{
                        Image(uiImage:image).resizable().scaledToFit().frame(width:rect.width,height:rect.height)
                            .accessibilityLabel(cropping ? "Actual original page":"Actual rendered page")
                            .accessibilityValue(currentReviewDescription).accessibilityIdentifier("paper-scan-actual-page")
                        if cropping{
                            paperScanPath(cropCandidate,rect:rect).stroke(p.action,lineWidth:2)
                            ForEach(0..<4){corner in
                                let point=cropCandidate.points[corner]
                                Circle().fill(p.primaryFill).overlay(Circle().strokeBorder(.white,lineWidth:1.4))
                                    .frame(width:16,height:16).frame(width:44,height:44).contentShape(Rectangle())
                                    .position(x:rect.minX+point.x*rect.width,y:rect.minY+(1-point.y)*rect.height)
                                    .gesture(DragGesture(minimumDistance:0,coordinateSpace:.named("paper-scan-crop")).onChanged{value in
                                        var changed=cropCandidate
                                        changed.points[corner]=CGPoint(x:max(0,min(1,(value.location.x-rect.minX)/rect.width)),y:max(0,min(1,1-(value.location.y-rect.minY)/rect.height)))
                                        if changed.valid{cropCandidate=changed}
                                    })
                                    .accessibilityLabel("Crop corner "+String(corner+1)).accessibilityIdentifier("paper-scan-edit-corner-"+String(corner))
                                    .accessibilityAdjustableAction{direction in
                                        var changed=cropCandidate
                                        let delta:CGFloat=direction == .increment ? 0.02:-0.02
                                        changed.points[corner].x=max(0,min(1,changed.points[corner].x+delta))
                                        if changed.valid{cropCandidate=changed}
                                    }
                                    .accessibilityAction(named:Text("Move up")){
                                        var changed=cropCandidate;changed.points[corner].y=min(1,changed.points[corner].y+0.02)
                                        if changed.valid{cropCandidate=changed}
                                    }
                                    .accessibilityAction(named:Text("Move down")){
                                        var changed=cropCandidate;changed.points[corner].y=max(0,changed.points[corner].y-0.02)
                                        if changed.valid{cropCandidate=changed}
                                    }
                            }
                        }else{
                            // The normal review shows the actual rectified
                            // output bounds. A corner opens the source crop
                            // transaction, where handles edit the real quad.
                            paperScanPath(.full,rect:rect).stroke(p.action,lineWidth:1.5).allowsHitTesting(false).accessibilityHidden(true)
                            ForEach(0..<4){corner in
                                let point=PaperScanQuad.full.points[corner]
                                Button{
                                    cropCandidate=current?.quad ?? .full;cropping=true
                                }label:{
                                    Circle().fill(p.primaryFill).overlay(Circle().strokeBorder(.white,lineWidth:1.4))
                                        .frame(width:12,height:12).frame(width:44,height:44).contentShape(Rectangle())
                                }.disabled(busy).accessibilityLabel("Edit crop corner "+String(corner+1))
                                    .accessibilityIdentifier("paper-scan-review-corner-"+String(corner))
                                    .position(x:max(22,min(geo.size.width-22,rect.minX+point.x*rect.width)),
                                              y:max(22,min(geo.size.height-22,rect.minY+(1-point.y)*rect.height)))
                            }
                        }
                    }else if reviewFailure{
                        VStack(spacing:8){
                            GrapseePaperIcon(name:"ScanLine",size:28,color:p.muted)
                            PaperCopy(value:"This page could not be processed. Retake it or choose another photo.",size:13,color:p.secondary)
                                .multilineTextAlignment(.center)
                        }.padding(20).accessibilityIdentifier("paper-scan-review-unavailable")
                    }else{
                        ProgressView("Preparing current captured page…").accessibilityIdentifier("paper-scan-review-loading")
                    }
                }.coordinateSpace(name:"paper-scan-crop").clipped()
            }.frame(maxHeight:.infinity)
            HStack(spacing:0){
                ForEach(PaperScanFilter.allCases,id:\.self){value in
                    Button{updatePage{$0.filter=value};cropping=false}label:{
                        VStack(spacing:6){
                            ZStack{
                                RoundedRectangle(cornerRadius:10).fill(current?.filter==value ? p.tint:p.fill).frame(width:58,height:55)
                                if reviewReady,let image=filters[value]{Image(uiImage:image).resizable().scaledToFit().frame(width:50,height:47)}
                            }.accessibilityHidden(true)
                            PaperCopy(value:value.rawValue,size:11.5,bold:current?.filter==value,color:current?.filter==value ? p.action:p.secondary)
                                .accessibilityHidden(true)
                        }.frame(maxWidth:.infinity,minHeight:74).contentShape(Rectangle())
                    }.disabled(busy || !reviewReady)
                        .accessibilityElement(children:.ignore)
                        .accessibilityLabel(value.rawValue).accessibilityAddTraits(.isButton)
                        .accessibilityIdentifier("paper-scan-filter-"+value.rawValue)
                        .accessibilityAddTraits(current?.filter==value ? .isSelected:[])
                }
            }.padding(.horizontal,16)
            HStack(spacing:12){
                iconButton("ChevronLeft","Previous page","paper-scan-prev",disabled:index==0 || busy){index-=1;cropping=false}
                PaperCopy(value:"\(index+1) of \(pages.count)",size:13,bold:true,color:p.text)
                iconButton("ChevronRight","Next page","paper-scan-next",disabled:index+1>=pages.count || busy){index+=1;cropping=false}
            }
            if cropping{
                Button("Cancel crop"){cropping=false}.frame(minHeight:44).accessibilityIdentifier("paper-scan-cancel-crop")
            }
            Rectangle().fill(p.divider).frame(height:0.7)
            HStack(spacing:0){
                reviewAction("ScanLine","Retake","paper-scan-retake"){returnToCamera(retake:index)}
                reviewAction("Crop","Crop","paper-scan-crop",disabled:!reviewReady){cropCandidate=current?.quad ?? .full;cropping=true}
                reviewAction("RotateCw","Rotate","paper-scan-rotate",disabled:!reviewReady){updatePage{$0.rotation=($0.rotation+1)%4;$0.quad=nil};cropping=false}
                reviewAction("TextSelect","Text","paper-scan-text",disabled:!reviewReady){recognize()}
                reviewAction("FilePlus","Add page","paper-scan-add-page",disabled:pages.count>=24){returnToCamera(retake:nil)}
            }.padding(.horizontal,6)
        }
    }
    private func reviewAction(_ icon:String,_ label:String,_ id:String,disabled:Bool=false,action:@escaping()->Void)->some View{
        Button(action:action){
            VStack(spacing:4){GrapseePaperIcon(name:icon,size:20,color:p.text);PaperCopy(value:label,size:11.2,color:p.secondary)}
                .frame(maxWidth:.infinity,minHeight:48).contentShape(Rectangle())
        }.disabled(disabled || busy).accessibilityIdentifier(id).accessibilityLabel(label)
    }
    private func updatePage(_ change:(inout PaperScanPage)->Void){
        guard pages.indices.contains(index) else{return}
        change(&pages[index])
    }
    private func applyCrop(){
        guard reviewReady,cropping else{return}
        guard cropCandidate.valid else{error="Choose valid page corners.";return}
        let value=cropCandidate
        updatePage{$0.quad=value};cropping=false
    }
    private func returnToCamera(retake:Int?){
        retakeIndex=retake;reviewing=false;cropping=false;error=nil
        camera.start();updateCamera()
    }
    private func refreshReview(_ key:ReviewKey)async{
        guard key.reviewing,key.foreground,let page=key.page,key==reviewKey else{return}
        let result=await Task.detached(priority:.userInitiated){()->(CGImage?,CGImage?,[PaperScanFilter:CGImage]) in
            var previews:[PaperScanFilter:CGImage]=[:]
            for filter in PaperScanFilter.allCases{var copy=page;copy.filter=filter;previews[filter]=try? PaperScanImage.render(copy,maxSide:200)}
            return (try? PaperScanImage.render(page),try? PaperScanImage.render(page,crop:false,filtered:false),previews)
        }.value
        // Results for a replaced page, new rotation/filter, dismissed scanner,
        // or inactive/recreated presentation cannot become the review image.
        guard !Task.isCancelled,key==reviewKey,key.reviewing,key.foreground else{return}
        let pageImage=result.0.map{UIImage(cgImage:$0)}
        let originalImage=result.1.map{UIImage(cgImage:$0)}
        rendered=pageImage;cropImage=originalImage
        filters=result.2.mapValues{UIImage(cgImage:$0)}
        reviewRenderFailed=pageImage==nil || originalImage==nil
        displayedReviewKey=key
    }
    private func recognize(){
        guard !busy,reviewReady,scanVisible,let page=current else{return}
        let token=UUID(),key=reviewKey
        reviewOperationToken=token;busy=true
        Task{@MainActor in
            defer{if reviewOperationToken==token{reviewOperationToken=nil;busy=false}}
            do{
                let text=try await Task.detached(priority:.userInitiated){()->String in
                    let raster=try PaperScanImage.render(page)
                    let request=VNRecognizeTextRequest();request.recognitionLevel = .accurate
                    try VNImageRequestHandler(cgImage:raster,orientation:.up).perform([request])
                    return (request.results ?? []).compactMap{$0.topCandidates(1).first?.string}.joined(separator:"\n")
                }.value
                guard !closed,scanVisible,reviewOperationToken==token,reviewKey==key,current==page else{return}
                recognized=text;recognizeOpen=true
            }catch{
                if !closed,scanVisible,reviewOperationToken==token,reviewKey==key{self.error="Text recognition could not be completed."}
            }
        }
    }
    private func savePDF(){
        guard !busy,reviewReady,!pages.isEmpty else{return}
        let token=UUID(),expected=pages,key=reviewKey
        reviewOperationToken=token;busy=true
        Task{@MainActor in
            defer{if reviewOperationToken==token{reviewOperationToken=nil;busy=false}}
            do{let result=try await Task.detached(priority:.userInitiated){try PaperScanImage.pdf(expected)}.value
                guard !closed,scanVisible,reviewOperationToken==token,reviewKey==key,pages==expected else{return}
                close(.success(result))
            }catch{
                if !closed,scanVisible,reviewOperationToken==token,reviewKey==key{
                    self.error="The PDF could not be prepared within the attachment limit. Your captured pages are kept here."
                }
            }
        }
    }
}

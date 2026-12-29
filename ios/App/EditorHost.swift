import SwiftUI
import Combine
import UIKit
import UniformTypeIdentifiers
import VisionKit
import AVFoundation
import QuickLook
import ImageIO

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
                self.finish(.success(NoteAttachment(name: "Voice recording.m4a", data: bytes)))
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
    static func readSelected(_ url: URL) throws -> NoteAttachment {
        let name=url.lastPathComponent
        guard !name.isEmpty,name.utf16.count<=120 else{throw EditorMediaError.invalidFile}
        return NoteAttachment(name:name,data:try readSelectedBytes(url))
    }
    // Decode the actual selected image off-main, downsample its still first
    // frame and encode a new metadata-free bounded PNG. No source URL, name,
    // EXIF or external photo access is retained in the note.
    static func readCover(_ url:URL)throws->NoteCoverImage {
        let bytes=try readSelectedBytes(url)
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

private enum EditorFilePurpose:Equatable {case file,image,cover}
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
            complete(.success(NoteAttachment(name: "Scanned document.pdf", data: data)))
        }
    }
}

@MainActor
struct EditorHost: View {
    let initial: EditorDraft
    let previousSavedDraft: EditorDraft?
    let previousMediaCheckpoint:EditorMediaCheckpoint?
    let folders: [NoteFolder]
    let tags: [NoteTag]
    let reminderService:PaperReminderService?
    let onReload: () async -> Void
    let onCommit: (EditorDraft) async throws -> Void
    let onSaveDraft: (EditorDraft,EditorDraft?) async throws -> Void
    let onDiscardDraft: (EditorDraft?) async throws -> Void
    let onCheckpoint:(EditorMediaCheckpoint,EditorMediaCheckpoint?) async throws -> Void
    let onClearCheckpointAsync:(EditorMediaCheckpoint) async throws -> Void
    let onCleanupWarning:(String)->Void
    let onDelete: (EditorDraft) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var scenePhase
    @State private var history: EditorHistory
    @State private var hasStagedReminder=false
    @State private var reminderStageUnavailable=false
    @StateObject private var voice = EditorVoiceRecorder()
    @State private var finishing = false
    @State private var finishingLabel="Saving…"
    @State private var confirmation: Confirmation?
    @State private var errorText = ""
    @State private var fileRequest: EditorFileRequest?
    @State private var customCoverCandidate:NoteCoverImage?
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
    private enum Confirmation:Equatable { case discard, delete, error, mediaError, mediaPending, validation }

    init(initial: EditorDraft, previousSavedDraft: EditorDraft?, previousMediaCheckpoint:EditorMediaCheckpoint?, initialScan:Bool=false, folders: [NoteFolder], tags: [NoteTag],reminderService:PaperReminderService?=nil,
         onReload: @escaping () async -> Void, onCommit: @escaping (EditorDraft)async throws->Void,
         onSaveDraft: @escaping (EditorDraft,EditorDraft?)async throws->Void, onDiscardDraft: @escaping (EditorDraft?)async throws->Void,
         onCheckpoint:@escaping (EditorMediaCheckpoint,EditorMediaCheckpoint?)async throws->Void,
         onClearCheckpointAsync:@escaping (EditorMediaCheckpoint)async throws->Void,onCleanupWarning:@escaping (String)->Void,
         onDelete: @escaping (EditorDraft)async throws->Void) {
        var working=initial;working.promoteLegacy()
        self.initial=working;self.previousSavedDraft=previousSavedDraft;self.previousMediaCheckpoint=previousMediaCheckpoint;self.folders=folders;self.tags=tags;self.reminderService=reminderService
        self.onReload=onReload;self.onCommit=onCommit;self.onSaveDraft=onSaveDraft;self.onDiscardDraft=onDiscardDraft;self.onDelete=onDelete
        self.onCheckpoint=onCheckpoint;self.onClearCheckpointAsync=onClearCheckpointAsync;self.onCleanupWarning=onCleanupWarning
        _history=State(initialValue:EditorHistory(working))
        _mediaCheckpoint=State(initialValue:previousMediaCheckpoint)
        _pendingInitialScan=State(initialValue:initialScan && working.original==nil)
    }
    private var draft: Binding<EditorDraft> {
        Binding(get: { history.current }, set: { if !finishing {history.replace($0)} })
    }
    private var dirty: Bool { !history.current.sameContent(initial) }
    private var mediaBusy: Bool { pendingCoverCandidate != nil || preparingPreviewID != nil || checkpointBusy || readingFile || voice.recording || voice.preparing || showScanner || activeScannerID != nil || activeFileID != nil || filePresentationPending }
    private var p: NotesEditorPalette { NotesEditorPalette(dark:scheme == .dark) }

    var body: some View {
        ReferenceNoteEditor(draft: draft, folders: folders, tags: tags,
            reminderService:reminderService,reminderStaged:hasStagedReminder,reminderStatusUnavailable:reminderStageUnavailable,
            onReminderStageChanged:{hasStagedReminder=$0;reminderStageUnavailable=false},
            onSave: save, onSaveDraft: saveDraft, onCancel: cancel, onDelete: { confirmation = .delete },
            onAttach: { openFiles(imageOnly:false) }, onImage: { openFiles(imageOnly:true) },
            onScan: scan, onVoice: record, recording: voice.recording, mediaBusy:mediaBusy,saving:finishing,
            customCoverCandidate:customCoverCandidate,onChooseCustomCover:{openFile(.cover)},
            onClearCustomCoverCandidate:clearCoverCandidate,
            onRemoveAttachment: { id in change { $0.attachments.removeAll { $0.id == id } } },
            onViewAttachment: preview, onUndo: { history.undo() }, onRedo: { history.redo() },
            canUndo: history.canUndo, canRedo: history.canRedo,
            onFormat: { format in change { $0.format(format) } },
            onApplyStyle: { key,value,slashRange in
                guard !finishing else{return false}
                var updated=history.current
                guard updated.applyCommand(key:key,value:value,slashRange:slashRange) else{return false}
                history.replace(updated);return true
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
                    NotesDecisionCard(title:"Delete this note?",message:"Only the saved local note and its app-private copies will be removed.",
                        confirm:"Delete note",cancel:"Keep editing",destructive:true,
                        action: { finish("Deleting note…") { try await onDelete(history.current);await clearExplicitDraftAfterCommit() } },dismiss:{ confirmation=nil })
                case .error:
                    NotesDecisionCard(title:"Editor unavailable",message:errorText,confirm:"Reload notebook",cancel:"Keep editing",
                        alternative:history.current.isExisting && history.current.validContent ? "Save text as new note" : nil,
                        alternativeAction:saveCopy,action:reloadAfterError,dismiss:{confirmation=nil})
                case .validation:
                    NotesDecisionCard(title:"Nothing to save",message:"Add a title, text, checklist task, attachment or your own cover before saving the note.",confirm:"OK",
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
                EditorDocumentScanner { result in
                    guard let presentedID,activeScannerID==presentedID,!scannerResultHandled else{return}
                    scannerResultHandled=true;showScanner=false
                    switch result {
                    case .success(let attachment): if let attachment { stage(attachment) }
                    case .failure(let error): failMedia(error)
                    }
                    finishMediaHandoff(expectedID:presentedID)
                }.ignoresSafeArea()
            }
            .quickLookPreview($previewURL)
            .onChange(of:previewURL) { url in if url == nil { clearPreview() } }
            .onChange(of:confirmation){value in if value==nil{publishPendingCover()}}
            .interactiveDismissDisabled(dirty || hasStagedReminder || reminderStageUnavailable || previousSavedDraft != nil || mediaCheckpoint != nil || finishing || mediaBusy)
            .onChange(of:scenePhase) { phase in
                if phase == .background {voice.stopForInterruption()}
            }
            .onReceive(NotificationCenter.default.publisher(for:AVAudioSession.interruptionNotification)) { notice in
                if let type=notice.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                   type==AVAudioSession.InterruptionType.began.rawValue {voice.stopForInterruption()}
            }
            .onAppear {
                active=true
                refreshStagedReminder()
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
                }
            }
    }

    private func change(_ action: (inout EditorDraft)->Void) {
        guard !finishing else { return }
        var value=history.current;action(&value);history.replace(value)
    }
    private func fail(_ error: Error) {
        errorText=(error as? LocalizedError)?.errorDescription ?? "Your draft is still here. The requested change could not be saved."
        confirmation = .error
    }
    private func failMedia(_ error: Error) {
        errorText=(error as? LocalizedError)?.errorDescription ?? "The selected media could not be attached."
        confirmation = .mediaError
    }
    private func finish(_ label:String="Saving…",_ action:@escaping ()async throws->Void) {
        guard !finishing else { return }
        guard !mediaBusy else { confirmation = .mediaPending; return }
        finishingLabel=label;finishing=true;confirmation=nil
        Task { @MainActor in
            do {
                try await action()
                await clearCheckpointAfterSuccess()
                confirmation=nil;dismiss()
            } catch {finishing=false;fail(error)}
        }
    }
    private func save() {
        guard !finishing else{return}
        guard !mediaBusy else{confirmation = .mediaPending;return}
        guard history.current.validContent else {confirmation = .validation;return}
        let edited=history.current
        finish("Saving note…") {
            try await onCommit(edited)
            await clearExplicitDraftAfterCommit()
        }
    }
    private func saveDraft() {
        let edited=history.current
        finish("Saving draft…") {try await onSaveDraft(edited,previousSavedDraft)}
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
            await onReload()
            var copy=EditorDraft(note:nil,folderId:current.folderId,kind:current.kind)
            copy.title=current.title;copy.body=current.body;copy.artworkIndex=current.artworkIndex;copy.paperCoverIndex=current.paperCoverIndex;copy.customCover=current.customCover;copy.themeIndex=current.themeIndex;copy.paperColor=current.paperColor;copy.penColor=current.penColor
            copy.richVersion=current.richVersion;copy.richRuns=current.richRuns;copy.typingStyles=current.typingStyles;copy.legacyTextSource=current.effectiveLegacySource
            copy.tags=current.tags;copy.pinned=current.pinned;copy.favorite=current.favorite;copy.archived=current.archived;copy.attachments=current.attachments
            history=EditorHistory(copy);finishing=false;save()
        }
    }
    private func cancel() {
        guard !finishing else { return }
        if mediaBusy { confirmation = .discard }
        else if dirty || hasStagedReminder || reminderStageUnavailable || previousSavedDraft != nil || mediaCheckpoint != nil { confirmation = .discard }
        else { dismiss() }
    }
    private func discard() {
        voice.cancel(); preparingPreviewID=nil;activeFileID=nil;activeFileCheckpointID=nil;filePresentationPending=false
        readingFile=false;fileRequest=nil;activeScannerID=nil;scannerResultHandled=false;showScanner=false
        importingCover=false;customCoverCandidate=nil;pendingCoverCandidate=nil;coverPreviewCheckpointID=nil
        finish("Discarding draft…") {
            try await clearCheckpointStrictAsync()
            if let previousSavedDraft {try await onDiscardDraft(previousSavedDraft)}
            // The actual discard above succeeded; only now discard the
            // reminder linked to this exact unpublished draft.
            if let reminderService{
                do{try reminderService.cancelDraft(draftID:history.current.id);hasStagedReminder=false}
                catch{onCleanupWarning("The draft was discarded, but its staged reminder could not be cleared.")}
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
        guard !mediaBusy,!finishing else{return}
        let checkpoint=EditorMediaCheckpoint(kind:kind,draft:history.current,previousSavedDraft:previousSavedDraft)
        let expected=mediaCheckpoint
        checkpointBusy=true
        Task { @MainActor in
            do {
                try await onCheckpoint(checkpoint,expected)
                mediaCheckpoint=checkpoint
                checkpointBusy=false
                guard active,!finishing else{return}
                onReady(checkpoint.id)
            } catch {
                checkpointBusy=false
                errorText="The unsaved note could not be protected for the external media picker. No picker was opened."
                confirmation = .mediaError
            }
        }
    }
    private func finishMediaHandoff(expectedID:UUID) {
        guard let checkpoint=mediaCheckpoint,checkpoint.id==expectedID,!checkpointBusy else{return}
        checkpointBusy=true
        Task { @MainActor in
            do {
                try await onClearCheckpointAsync(checkpoint)
                if mediaCheckpoint?.id==expectedID{mediaCheckpoint=nil}
            } catch {
                errorText="The media handoff ended, but its private recovery copy could not be cleared. Your current editor remains unchanged."
                confirmation = .mediaError
            }
            checkpointBusy=false
        }
    }
    private func clearCoverCandidate(){
        customCoverCandidate=nil;pendingCoverCandidate=nil
        let previewID=coverPreviewCheckpointID
        coverPreviewCheckpointID=nil
        if let previewID{finishMediaHandoff(expectedID:previewID)}
    }
    private func clearCheckpointStrictAsync()async throws {
        guard let checkpoint=mediaCheckpoint else{return}
        try await onClearCheckpointAsync(checkpoint)
        mediaCheckpoint=nil
    }
    private func clearCheckpointAfterSuccess()async {
        do {try await clearCheckpointStrictAsync()}
        catch {onCleanupWarning("Your requested change succeeded, but an interrupted-media recovery copy remains. It has not overwritten your saved content.")}
    }
    private func clearExplicitDraftAfterCommit()async {
        guard let previousSavedDraft else{return}
        do {try await onDiscardDraft(previousSavedDraft)}
        catch {onCleanupWarning("Your requested change succeeded, but a saved draft could not be cleared safely. A newer draft has not been deleted.")}
    }

    private func stage(_ attachment:NoteAttachment) {
        guard active,!finishing else{return}
        change { $0.attachments.append(attachment) }
    }
    private func openFiles(imageOnly:Bool) {openFile(imageOnly ? .image:.file)}
    private func openFile(_ purpose:EditorFilePurpose) {
        guard !mediaBusy,!finishing else{return}
        let kind:EditorMediaHandoff=purpose == .cover ? .cover:purpose == .image ? .image:.file
        beginMediaHandoff(kind){checkpointID in
            if purpose == .cover{customCoverCandidate=nil;pendingCoverCandidate=nil;coverPreviewCheckpointID=nil}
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
        readingFile=true;importingCover=request.purpose == .cover
        Task {
            do {
                if request.purpose == .cover {
                    let image=try await Task.detached(priority:.userInitiated){try EditorMedia.readCover(url)}.value
                    guard activeFileID==request.id,active else{return}
                    pendingCoverCandidate=image
                } else {
                    let attachment=try await Task.detached(priority:.userInitiated){try EditorMedia.readSelected(url)}.value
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
        guard VNDocumentCameraViewController.isSupported else{failMedia(EditorMediaError.cameraUnsupported);return}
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

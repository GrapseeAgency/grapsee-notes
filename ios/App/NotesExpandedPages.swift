import SwiftUI
import PhotosUI
import CoreTransferable
import UniformTypeIdentifiers
import Speech
import AVFoundation
import CoreGraphics
import ImageIO
import PDFKit
import QuickLook
import PencilKit

private struct ExpandedPressStyle:ButtonStyle{
    func makeBody(configuration:Configuration)->some View{
        configuration.label.opacity(configuration.isPressed ? 0.82:1)
            .scaleEffect(configuration.isPressed ? 0.97:1)
    }
}
import UIKit

// Keep native custom sheets on the declared iOS 16.0 deployment target.
private struct ExpandedSheetSurface: ViewModifier {
    let color: Color

    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 16.4, *) {
            content.presentationBackground(color)
        } else {
            content.background(color)
        }
    }
}

private struct ExpandedFinish: View {
    let asset: String
    let rect: CGRect
    var body: some View {
        Canvas { context, size in
            guard size.width > 0, size.height > 0 else { return }
            let art=context.resolve(Image(asset))
            let sy=size.height/rect.height
            if rect.width <= rect.height || size.width <= size.height {
                let sx=size.width/rect.width
                var layer=context
                layer.clip(to:Path(CGRect(origin:.zero,size:size)),style:FillStyle(antialiased:false))
                layer.draw(art,in:CGRect(x:-rect.minX*sx,y:-rect.minY*sy,width:824*sx,height:366*sy))
            } else {
                // Preserve the original capsule corners; only the empty
                // central material stretches to cover a wide Search/Save pill.
                let sourceEnd=min(rect.width/2,rect.height/2)
                let destinationEnd=min(size.width/2,size.height/2)
                let source:[CGFloat]=[rect.minX,rect.minX+sourceEnd,rect.maxX-sourceEnd,rect.maxX]
                let destination:[CGFloat]=[0,destinationEnd,size.width-destinationEnd,size.width]
                for i in 0..<3 {
                    let sourceWidth=source[i+1]-source[i]
                    let destinationWidth=destination[i+1]-destination[i]
                    guard sourceWidth>0,destinationWidth>0 else{continue}
                    let sx=destinationWidth/sourceWidth
                    var layer=context
                    layer.clip(to:Path(CGRect(x:destination[i],y:0,width:destinationWidth,height:size.height)),style:FillStyle(antialiased:false))
                    layer.draw(art,in:CGRect(x:destination[i]-source[i]*sx,y:-rect.minY*sy,width:824*sx,height:366*sy))
                }
            }
        }.accessibilityHidden(true).allowsHitTesting(false)
    }
}
// The artwork is purely decorative. All titles, data, forms and actions below
// are native SwiftUI and are calculated from the local notebook.
/// A real, bounded photo selected through the platform picker. Import the
/// selected still-file with the same validated private PNG path as note covers.
struct PaperFolderPickedPhoto:Transferable,Sendable {
    let cover:NoteCoverImage
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType:.image,shouldAttemptToOpenInPlace:false){ received in
            PaperFolderPickedPhoto(cover:try EditorMedia.readCover(received.file))
        }
    }
}
/// On-device search dictation is available only when Apple's recognizer
/// explicitly supports local recognition for the current language. No audio
/// is stored, exported, sent to a server, or used after leaving Search.
@MainActor private final class PaperOfflineSearchSpeech:ObservableObject{
    @Published private(set) var listening=false
    @Published private(set) var preparing=false
    @Published private(set) var feedback:String?
    private var recognizer:SFSpeechRecognizer?
    private var engine:AVAudioEngine?
    private var request:SFSpeechAudioBufferRecognitionRequest?
    private var task:SFSpeechRecognitionTask?
    private var token:UUID?
    private var installedTap=false
    private var sessionActive=false
    private var previousSession:(AVAudioSession.Category,AVAudioSession.Mode,AVAudioSession.CategoryOptions)?
    func start(onText:@escaping(String,Bool)->Void){
        guard !listening,!preparing else{return}
        // Unsupported locales/devices cannot trigger a permission prompt or
        // fall back to Apple's network recognition path.
        guard let local=SFSpeechRecognizer(locale:Locale.current),local.supportsOnDeviceRecognition,local.isAvailable else{
            feedback="Offline voice search is unavailable for this language or device. You can still type your search."
            return
        }
        let id=UUID();token=id;preparing=true;feedback=nil;recognizer=local
        Task{@MainActor in
            let authorization:SFSpeechRecognizerAuthorizationStatus
            if SFSpeechRecognizer.authorizationStatus() == .notDetermined{
                authorization=await withCheckedContinuation{c in SFSpeechRecognizer.requestAuthorization{c.resume(returning:$0)}}
            }else{authorization=SFSpeechRecognizer.authorizationStatus()}
            guard token==id else{return}
            guard authorization == .authorized else{stop();feedback="Speech recognition was not allowed. Type your search or enable it in Settings.";return}
            let session=AVAudioSession.sharedInstance()
            let microphone:Bool
            switch session.recordPermission{
            case .granted:microphone=true
            case .undetermined:microphone=await withCheckedContinuation{c in session.requestRecordPermission{c.resume(returning:$0)}}
            default:microphone=false
            }
            guard token==id else{return}
            guard microphone else{stop();feedback="Microphone access was not allowed. Typed search still works.";return}
            guard local.supportsOnDeviceRecognition,local.isAvailable else{stop();feedback="Offline voice search is not available right now.";return}
            do{
                previousSession=(session.category,session.mode,session.categoryOptions)
                try session.setCategory(.record,mode:.measurement,options:[])
                try session.setActive(true);sessionActive=true
                let audio=AVAudioEngine(),input=audio.inputNode
                let format=input.outputFormat(forBus:0)
                guard format.sampleRate>0,format.channelCount>0 else{stop();feedback="A usable microphone is not available.";return}
                let buffer=SFSpeechAudioBufferRecognitionRequest()
                buffer.requiresOnDeviceRecognition=true
                buffer.shouldReportPartialResults=true
                buffer.taskHint = .search
                request=buffer;engine=audio
                input.installTap(onBus:0,bufferSize:1024,format:format){pcm,_ in buffer.append(pcm)}
                installedTap=true
                let recognition=local.recognitionTask(with:buffer){[weak self] result,error in
                    Task{@MainActor in
                        guard let self,self.token==id else{return}
                        if let result{
                            onText(result.bestTranscription.formattedString,result.isFinal)
                            if result.isFinal{self.stop();return}
                        }
                        if error != nil{self.stop();self.feedback="Offline recognition could not finish. You can edit or type your search."}
                    }
                }
                task=recognition
                audio.prepare();try audio.start();preparing=false;listening=true
            }catch{stop();feedback="The microphone could not start. You can still type your search."}
        }
    }
    func stop(){
        token=nil
        if let engine{engine.stop();if installedTap{engine.inputNode.removeTap(onBus:0)}}
        installedTap=false;request?.endAudio();task?.cancel();request=nil;task=nil;engine=nil;recognizer=nil
        let session=AVAudioSession.sharedInstance()
        if sessionActive{try? session.setActive(false,options:.notifyOthersOnDeactivation)}
        if let previousSession{try? session.setCategory(previousSession.0,mode:previousSession.1,options:previousSession.2)}
        previousSession=nil;sessionActive=false;listening=false;preparing=false
    }
}

struct PaperFolderDraftChoice:Equatable,Sendable{
    var illustration:Int?=0
    var color:Int=0
    var icon:Int=0
    var legacyCover:Int = -1
    var custom:NoteCoverImage?
    var catalogArtworkID:String?
    var catalogArtworkSHA256:String?
    var hasCatalogueArtwork:Bool{catalogArtworkID != nil}
    mutating func clearCatalogue(){catalogArtworkID=nil;catalogArtworkSHA256=nil}
    mutating func setCatalogue(_ cover:NoteCoverImage,_ entry:PaperAssetEntry){
        custom=cover;illustration=nil;legacyCover = -1
        catalogArtworkID=entry.id;catalogArtworkSHA256=entry.sha256
    }
}

struct ExpandedNotesPage: View {
    let book: NotesBook
    let destination: ExpandedDestination
    @State private var query = ""
    @State private var paperFormReady=false
    @State private var paperTagName=""
    @State private var paperTagColor=6
    @State private var paperTagPinned=false
    @State private var paperTagSelected:Set<UUID>=[]
    @State private var paperTagOriginal:Set<UUID>=[]
    @State private var paperTagExpected:NoteTag?
    @State private var paperTagPicker=false
    @State private var paperTagPickerQuery=""
    @State private var paperCollectionName=""
    @State private var paperCollectionMatchAll=true
    @State private var paperCollectionRules:[PaperCollectionRule]=[]
    @State private var paperCollectionExpected:NoteCollection?
    @State private var paperCollectionOriginalRules:[PaperCollectionRule]=[]
    @State private var paperCollectionOriginalAll=true
    @State private var paperRulePreview=false
    @State private var paperMoveExpected:Note?
    @State private var paperMoveFolder:String?
    @State private var paperMoveQuery=""
    @State private var paperReminderOpen=false
    @State private var paperPDFPages:[String:Int]=[:]
    @State private var paperTagCandidate:Set<UUID>=[]
    @State private var paperAttachmentPreview:PaperAttachmentPreviewRequest?
    @State private var paperAttachmentParent:Note?
    @State private var paperShareTarget:Note?
    @State private var paperAttachmentFilter="All"
    @State private var paperAttachmentSort=0
    @State private var paperAttachmentSelecting=false
    @State private var paperSelectedAttachments:[String:PaperAttachmentEntry]=[:]
    @State private var paperSelectedRemoval:PaperAttachmentRemoval?
    @State private var paperConfirmAttachmentRemoval=false
    @State private var paperMultiSelect=false
    @State private var paperSelectedNotes:Set<UUID>=[]
    @State private var paperBinRemap:DeletedNote?
    @State private var paperBinFolder:String?
    @State private var paperBinTags:Set<String>=[]
    @State private var paperPurgeSelection:[DeletedNote]?
    @State private var paperPurgeConfirm=false
    @State private var paperArchiveDeleteSelection:[Note]?
    @State private var paperArchiveDeleteConfirm=false
    @State private var paperArchiveFolderFilter:PaperArchiveFolderFilter = .all
    @State private var paperSelectedRevision:UUID?
    @State private var paperCompareVersion=false
    @State private var paperRestoreVersionConfirm=false
    @State private var paperRemoveVersionConfirm=false
    @State private var paperSettingsSheet:String?
    @State private var paperProfileDraft=""
    @State private var paperStorageBytes:Int64?
    @State private var paperBackupSheet:PaperNotebookBackupSheetRequest?
    @AppStorage("grapsee.profile.name") private var paperProfileName=""
    @AppStorage("grapsee.appearance.style") private var paperAppearanceStyle="paper"
    @AppStorage("grapsee.appearance.mode") private var paperAppearanceMode="system"
    @AppStorage("grapsee.paper.textSize") private var paperTextSize="system"
    @AppStorage("grapsee.paper.defaultGrid") private var paperDefaultGrid=false
    @AppStorage("grapsee.paper.showCovers") private var paperShowCovers=true
    @AppStorage("grapsee.paper.showIllustrations") private var paperShowIllustrations=true
    @AppStorage("grapsee.paper.animateCursor") private var paperAnimateCursor=true
    @AppStorage("grapsee.paper.editorLayout") private var paperEditorLayout="automatic"
    let onBack: () -> Void
    let onNavigate: (ExpandedDestination) -> Void
    let onRoot: (String) -> Void
    let onOpen: (Note) -> Void
    var onRead:(Note)->Void={_ in}
    var onCreateChecklist:()->Void={}
    var onCreateScan:()->Void={}
    var onCreateDrawing:()->Void={}
    let onNew: (String?) -> Void
    let onNewFavoriteContext: (String) -> Void
    let onCreateFolder: (String,Int,Int,String,Int) async throws -> Void
    var paperInitialFolderParent:String?=nil
    var onCreatePaperFolder:(String,PaperFolderDraftChoice,String,String?,Bool) async throws->Void={_,_,_,_,_ in}
    let onCreateTag: (String,Int) async throws -> Void
    let onEditTag: (NoteTag,String,Int) async throws -> Void
    let onDeleteTag: (NoteTag) async throws -> Void
    let onCreateCollection: (String,[String],Bool,Bool,String) async throws -> Void
    let onEditCollection: (NoteCollection,String,[String],Bool,Bool,String) async throws -> Void
    let onSaveNoteTags: (Note,[String]) async throws -> Void
    let onDeleteCollection: (NoteCollection) async throws -> Void
    let onSavePaperTag:(NoteTag?,String,Int,Bool,Set<UUID>,Set<UUID>) async throws->Void
    let onSavePaperCollection:(NoteCollection?,String,Bool,[PaperCollectionRule]?) async throws->Void
    let onMovePaperNote:(Note,String?) async throws->Void
    let onRestoreTrash:(DeletedNote,Bool,String?,[String]?) async throws->Void
    let onRestoreTrashAll:([DeletedNote]) async throws->Void
    let onPurgeTrashAll:([DeletedNote]) async throws->Void
    let onRestoreTrashSelection:([DeletedNote]) async throws->Void
    let onPurgeTrashSelection:([DeletedNote]) async throws->Void
    let onArchiveRestore:([Note]) async throws->Void
    let onArchiveTrash:([Note]) async throws->Void
    let onRestoreVersion:(Note,NoteRevision) async throws->Void
    let onDeleteVersion:(NoteRevision) async throws->Void
    let onUsePaperTemplate:(NoteTemplate)->Bool
    let onAddPaperDerivative:(UUID,NoteAttachment,String,Data) async throws->Void
    let onRemovePaperAttachments:(NotesSnapshot,[(noteId:UUID,attachmentId:String)]) async throws->Void
    let onToggleChecklist: (Note,Int) async throws -> Void
    let onRemoveAttachment: (UUID,NoteAttachment) async throws -> Void
    let onDeleteNote: (Note) async throws -> Void
    let onMetadata: (Note,Bool?,Bool?,Bool?,[String]?) async throws -> Void
    let onRememberSearch: (String) async throws -> Void
    let onClearSearch: () async throws -> Void
    let onPickAttachment: (UUID) -> Void
    let onViewAttachment: (NoteAttachment) -> Void
    let onOpenFolder: (String) -> Void
    let onOpenFolderLibrary: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.grapseePaperEnabled) private var paper
    @Environment(\.scenePhase) private var paperScenePhase
    @Environment(\.paperReminderUI) private var paperReminderUI
    @Environment(\.dynamicTypeSize) private var dynamicType
    @Environment(\.displayScale) private var pixels
    @ScaledMetric(relativeTo:.body) private var textScale:CGFloat=1
    @State private var name = ""
    @State private var description = ""
    @State private var color = 0
    @State private var icon = 0
    @State private var cover = 0
    @State private var folderSaving=false
    @State private var folderFeedback=""
    @State private var paperFolderNameNativeFocused=false
    @State private var paperFolderFormOwner=UUID()
    @State private var paperFolderNameCommitToken:UUID?
    @State private var paperFolderSavingOwner:UUID?
    private var paperFolderNameCommitPending:Bool{paperFolderNameCommitToken != nil}
    @State private var paperFolderChoice=PaperFolderDraftChoice()
    @State private var paperFolderCandidate=PaperFolderDraftChoice()
    @State private var paperCoverBrowser=false
    @State private var paperCoverSegment=0
    @State private var paperFolderCatalogueOwner:UUID?
    @State private var paperDescriptionCandidate=""
    @State private var paperParentID:String?
    @State private var paperParentInitialized=false
    @State private var paperPinFolder=false
    @State private var paperLocationOpen=false
    @State private var paperPhotoSelection:PhotosPickerItem?
    @State private var paperPhotoLoading=false
    @State private var paperPhotoToken:UUID?
    @State private var paperPhotoError:String?
    @AppStorage("grapsee.paper.folderNotebookSetSaved") private var paperNotebookSetSaved=false
    @State private var sheetSaving=false
    @State private var pageMutationBusy=false
    @State private var mutationLabel="Updating…"
    @State private var pageActive=true
    @FocusState private var searchFocused: Bool
    @State private var paperSearchNativeFocused=false
    @FocusState private var paperOrganizerFocus:String?
    @State private var paperOrganizerNativeFocus:String?
    @State private var paperOrganizerFormOwner=UUID()
    @State private var paperOrganizerCommitToken:UUID?
    private var paperOrganizerCommitPending:Bool{paperOrganizerCommitToken != nil}
    private enum CreateField: Hashable {case name, description}
    @FocusState private var createField: CreateField?
    @State private var category = 0
    @State private var paperSearchType:PaperSearchFileType?
    @StateObject private var paperSpeech=PaperOfflineSearchSpeech()
    @State private var selectedBrowseTagID:String?
    @State private var pendingFavoriteContext: String? = nil
    @State private var order = 0
    @State private var grid = false
    @State private var paperFavoritesEditing=false
    @State private var paperPinnedNameOrder=false
    @State private var paperPinnedSortPresented=false
    @State private var paperArchiveSortOwner:UUID?
    @State private var paperArchiveSortPresented=false
    @State private var collectionFilterVisible = false
    @State private var collectionFilterText = ""
    @FocusState private var collectionFilterFocused: Bool
    @State private var sheet: String? = nil
    @State private var draftName = ""
    @State private var chosenTags: Set<String> = []
    @State private var tagNote: Note? = nil
    @State private var error = ""
    @State private var showError = false
    @State private var showHelp = false
    @State private var draftTagID: String? = nil
    @State private var draftTagExpected:NoteTag?
    @State private var draftTagColor=0
    @State private var draftCollectionID: String? = nil
    @State private var draftCollectionExpected:NoteCollection?
    @State private var matchAll = false
    @State private var requireAttachment = false
    @State private var collectionDescriptionText = ""
    @State private var pendingDeleteTag: NoteTag? = nil
    @State private var pendingDeleteCollection: NoteCollection? = nil
    @State private var pendingAttachment: NoteAttachment? = nil
    @State private var pendingAttachmentNote: UUID? = nil
    @State private var showAttachmentDelete = false
    @State private var showDeleteTag = false
    @State private var showDeleteCollection = false
    @State private var pendingDeleteNote: Note? = nil
    @State private var shouldPopAfterDelete = false
    @State private var sheetError = ""
    private let tagPalette = [0x778344,0x849ba7,0xb77e61,0xd0a863,0xa594ad,0x95aeb1,0x8d9c81,0xd1a0a1]
    private let palette = [0x7a854b,0xb8bca4,0x89a4a7,0xc9977b,0xd4aa62,0xb2a2bd,0xd1a0a1]
    private let icons = ["folder","book","leaf","laptopcomputer","square.3.layers.3d","leaf.arrow.circlepath","lightbulb","star","mountain.2","photo","graduationcap","briefcase","heart","ellipsis"]
    private var dark: Bool { scheme == .dark }
    private var ampleText:Bool {dynamicType.isAccessibilitySize}
    private var typeMultiplier:CGFloat {min(2.4,max(0.85,textScale))}
    private var prefix: String { dark ? "dark_" : "light_" }
    private var detailNote:Note? {
        guard case .detail(let id)=destination else{return nil}
        return book.notes.first(where:{$0.id==id})
    }
    private var detailHasPaper:Bool {detailNote?.themeIndex != nil || detailNote?.paperColor != nil}
    private var detailColors:NotesPersonalizationUI.Colors? {
        guard let note=detailNote else{return nil}
        return NotesPersonalizationUI.colors(note.themeIndex,dark:dark,paper:note.paperColor,pen:note.penColor)
    }
    private var ink: Color { detailColors?.ink ?? (dark ? rgb(0xffe9c7) : rgb(0x292b1c)) }
    private var documentPen:Color {detailColors?.pen ?? ink}
    private var muted: Color { detailColors?.muted ?? (dark ? rgb(0xd2c5ae) : rgb(0x565445)) }
    private var gold: Color { detailColors?.accent ?? (dark ? rgb(0xe7b962) : rgb(0xa98946)) }
    private var fill: Color { detailColors?.background ?? (dark ? rgb(0x1b242c).opacity(0.9) : rgb(0xfff8ec).opacity(0.85)) }
    private func rgb(_ v: Int) -> Color { Color(red: Double((v >> 16)&255)/255, green: Double((v >> 8)&255)/255, blue: Double(v&255)/255) }
    private var create: Bool { if case .createFolder = destination { return true }; return false }
    private var railInset:CGFloat { switch destination {case .collection,.favorites,.detail:return 46;default:return 56} }
    private var railUnits:CGFloat {switch destination {case .favorites:return 122;case .collection,.detail:return 126;case .tags:return 143;default:return 138}}
    private var morePage: Bool { if case .more=destination {return true};return false }
    private var favoritesPage: Bool { if case .favorites=destination {return true};return false }
    private var tagsPage: Bool { switch destination {case .tags,.collection,.collections: return true; default:return false} }
    private var pageIdentifier: String {
        switch destination {
        case .createFolder: return "expanded-create-folder"
        case .search: return "expanded-search"
        case .tags: return "expanded-tags"
        case .collection: return "expanded-collection"
        case .favorites: return "expanded-favorites"
        case .detail: return "expanded-detail"
        case .more: return "expanded-more"
        case .collections:return "paper-collections"
        case .attachments:return "paper-attachments"
        case .templates:return "paper-templates"
        case .archive:return "paper-archive"
        case .bin:return "paper-bin"
        case .versions:return "paper-versions"
        case .notifications:return "paper-notifications-page"
        case .settings:return "paper-settings"
        case .appearance:return "paper-appearance"
        case .reminder:return "paper-reminder-page"
        case .allNotes:return "paper-all-notes"
        case .create:return "paper-create-page"
        case .draftDesk:return "paper-draft-desk"
        case .tagForm:return "paper-tag-form"
        case .collectionForm:return "paper-collection-form"
        case .moveNote:return "paper-move-note"
        }
    }
    private var scene: String {
        switch destination {
        case .createFolder: return "expanded_create_scene"
        case .search: return "expanded_search_scene"
        case .tags: return "expanded_tags_scene"
        case .collection: return "expanded_collection_scene"
        case .favorites: return "expanded_favorites_scene"
        case .detail: return "expanded_detail_scene"
        case .more: return "expanded_favorites_scene"
        case .collections,.tagForm,.collectionForm:return "expanded_tags_scene"
        case .attachments,.templates,.archive,.bin,.versions,.notifications,.settings,.appearance,.reminder,.allNotes,.create,.draftDesk:return "expanded_favorites_scene"
        case .moveNote:return "expanded_detail_scene"
        }
    }
    var body: some View {
        Group{
            if paper && create{paperCreateFolderPage}
            else if paper && destination == .search{paperSearchPage}
            else if paper && paperOrganizingDestination{paperOrganizingPage}
            else if paperOnlyDestination{paperOrganizingPage}
            else{legacyExpandedPage}
        }
        .toolbar {
            if create {
                ToolbarItemGroup(placement:.keyboard) {
                    Spacer()
                    Button("Done"){if paper{dismissPaperFolderInput()}else{createField=nil}}.accessibilityIdentifier("create-folder-done")
                }
            }else if paper && paperOrganizingDestination{
                ToolbarItemGroup(placement:.keyboard){
                    Spacer()
                    Button("Done"){dismissPaperOrganizerInput()}.accessibilityIdentifier("paper-organizer-keyboard-done")
                }
            }
        }
        .disabled(pageMutationBusy)
        .overlay{
            if showError{
                NotesDecisionCard(title:"Unable to save",message:error,confirm:"OK",headerGlyph:"exclamationmark.circle",confirmGlyph:"checkmark",action:{showError=false},dismiss:{showError=false})
            }else if showHelp{
                NotesDecisionCard(title:"Create Folder",message:"Name your folder and choose its color, icon and artwork. A description is optional.",confirm:"OK",headerGlyph:"folder.badge.plus",action:{showHelp=false},dismiss:{showHelp=false})
            }else if showAttachmentDelete{
                NotesDecisionCard(title:"Remove attachment?",message:"The attached copy will be removed from this note. The original file is kept.",confirm:"Remove",cancel:"Cancel",destructive:true,headerGlyph:"paperclip",confirmGlyph:"trash",action:{
                    showAttachmentDelete=false
                    if let id=pendingAttachmentNote,let file=pendingAttachment{run("Removing attachment…"){try await onRemoveAttachment(id,file)}}
                    pendingAttachmentNote=nil;pendingAttachment=nil
                },dismiss:{showAttachmentDelete=false;pendingAttachmentNote=nil;pendingAttachment=nil})
            }else if showDeleteTag && sheet==nil{
                NotesDecisionCard(title:"Delete tag?",message:"This removes the tag from notes and collection rules. Your notes are preserved.",confirm:"Delete",cancel:"Cancel",destructive:true,headerGlyph:"tag",confirmGlyph:"trash",action:{
                    showDeleteTag=false
                    if let tag=pendingDeleteTag{run("Deleting tag…"){try await onDeleteTag(tag)}}
                    pendingDeleteTag=nil
                },dismiss:{showDeleteTag=false;pendingDeleteTag=nil})
            }else if showDeleteCollection && sheet==nil{
                NotesDecisionCard(title:"Delete collection?",message:"This removes the collection, not its notes.",confirm:"Delete",cancel:"Cancel",destructive:true,headerGlyph:"square.3.layers.3d",confirmGlyph:"trash",action:{
                    showDeleteCollection=false
                    if let item=pendingDeleteCollection{run("Deleting collection…",{try await onDeleteCollection(item)},onSuccess:onBack)}
                    pendingDeleteCollection=nil
                },dismiss:{showDeleteCollection=false;pendingDeleteCollection=nil})
            }else if pageMutationBusy && sheet==nil{
                VStack{
                    ProgressView(mutationLabel).padding(12).background(paper ? paperPalette.surface:fill,in:Capsule())
                        .accessibilityIdentifier("expanded-mutation-progress")
                    Spacer()
                }.padding(.top,14).allowsHitTesting(false)
            }
        }
        .sheet(isPresented: Binding(get: { sheet != nil }, set: { if !$0 { sheet = nil } }),onDismiss: {
            if let context=pendingFavoriteContext {pendingFavoriteContext=nil;onNewFavoriteContext(context)}
            if shouldPopAfterDelete {shouldPopAfterDelete=false;onBack()}
        }) {
            if sheet=="favoriteContext" { favoriteContextSheet }
            else if sheet=="deleteNote" { deleteNoteSheet }
            else { editSheet }
        }
        .onAppear{
            pageActive=true
            initializePaperForm()
            if paper && create && !paperParentInitialized{
                paperParentInitialized=true;paperParentID=paperInitialFolderParent
            }
        }
        .onDisappear{pageActive=false;paperBackupSheet=nil;paperArchiveSortOwner=nil;paperArchiveSortPresented=false;paperPhotoToken=nil;paperFolderCatalogueOwner=nil;invalidatePaperFolderForm();paperSpeech.stop();paperSearchNativeFocused=false;paperOrganizerNativeFocus=nil;paperOrganizerCommitToken=nil;paperOrganizerFormOwner=UUID()}
        .onChange(of:paperScenePhase){phase in if phase == .background{paperSpeech.stop()}}
        .onChange(of:searchFocused){focused in if focused{paperSpeech.stop()}}
        .onChange(of: destination) { _ in
            paperBackupSheet=nil
            category=0;order=0;grid=false;collectionFilterVisible=false;collectionFilterText=""
            paperFavoritesEditing=false;paperPinnedNameOrder=false;paperPinnedSortPresented=false
            paperArchiveFolderFilter = .all;paperArchiveSortOwner=nil;paperArchiveSortPresented=false
            searchFocused=false;paperSearchNativeFocused=false;collectionFilterFocused=false;createField=nil;paperOrganizerFocus=nil;paperOrganizerNativeFocus=nil;paperOrganizerCommitToken=nil;paperOrganizerFormOwner=UUID()
            invalidatePaperFolderForm()
        }
        .onChange(of:paperLocationOpen){_ in if paper && create{invalidatePaperFolderForm()}}
        .onChange(of: sheet) { _ in sheetError = "" }
        .sheet(isPresented:$paperTagPicker){paperTagPickerSheet}
        .sheet(isPresented:$paperRulePreview){paperCollectionPreviewSheet}
        .confirmationDialog("Remove selected attachment copies?",isPresented:$paperConfirmAttachmentRemoval,titleVisibility:.visible){
            Button("Remove attachments",role:.destructive){
                if let request=paperSelectedRemoval{
                    paperSelectedRemoval=nil
                    run("Removing attachment copies…",{try await onRemovePaperAttachments(request.snapshot,request.pairs)},onSuccess:{
                        paperAttachmentSelecting=false;paperSelectedAttachments=[:]
                    })
                }
            }
            Button("Cancel",role:.cancel){paperSelectedRemoval=nil}
        }message:{Text("Only the selected local copies attached to their notes are removed. Original files outside Grapsee are kept.")}
        .fullScreenCover(item:$paperAttachmentPreview,onDismiss:{
            if let note=paperAttachmentParent{paperAttachmentParent=nil;onRead(note)}
        }){request in
            PaperAttachmentDetail(initial:request.initial,pages:request.pages,folderName:{paperFolderName($0)},close:{
                if paperAttachmentPreview?.id==request.id{paperAttachmentPreview=nil}
            },openParent:{selected in
                guard paperAttachmentPreview?.id==request.id,request.contains(selected),
                      let current=book.notes.first(where:{$0.id==selected.note.id && $0.attachments.contains(selected.file)}) else{return}
                paperAttachmentParent=current;paperAttachmentPreview=nil
            },remove:{selected in
                guard paperAttachmentPreview?.id==request.id,request.contains(selected),paperAttachmentIsCurrent(selected) else{throw NotesError.changedOnDisk}
                try await onRemoveAttachment(selected.note.id,selected.file)
            },saveDerivative:{selected,name,data in
                guard paperAttachmentPreview?.id==request.id,request.contains(selected),paperAttachmentIsCurrent(selected) else{throw NotesError.changedOnDisk}
                try await onAddPaperDerivative(selected.note.id,selected.file,name,data)
            }).id(request.id)
        }
        .sheet(item:$paperBackupSheet){request in
            PaperNotebookBackupView(p:paperPalette,
                current:{paperBackupSheet?.id==request.id && destination == .settings && pageActive},
                capture:{(book.store,book.snapshotValue)},
                header:{paperHeader("Backup",back:{if paperBackupSheet?.id==request.id{paperBackupSheet=nil}})})
                .id(request.id)
        }
        .sheet(item:$paperBinRemap){entry in paperBinRemapSheet(entry)}
        .sheet(isPresented:$paperCompareVersion){paperComparisonSheet}
        .sheet(isPresented:Binding(get:{paperSettingsSheet != nil},set:{if !$0{paperSettingsSheet=nil}})){paperSettingsDetail}
        .confirmationDialog("Permanently delete selected notes?",isPresented:$paperPurgeConfirm,titleVisibility:.visible){
            Button("Permanently delete",role:.destructive){
                if let selected=paperPurgeSelection{
                    paperPurgeSelection=nil
                    run("Permanently deleting…",{
                        if selected.count==book.deletedNotes.count{try await onPurgeTrashAll(selected)}
                        else{try await onPurgeTrashSelection(selected)}
                    },onSuccess:{paperSelectedNotes=[];paperMultiSelect=false})
                }
            }
            Button("Cancel",role:.cancel){paperPurgeSelection=nil}
        }message:{Text("The selected deleted notes, their attached copies and saved versions cannot be recovered after this action.")}
        .confirmationDialog("Move archived notes to Bin?",isPresented:$paperArchiveDeleteConfirm,titleVisibility:.visible){
            Button("Move to Bin",role:.destructive){
                if let selected=paperArchiveDeleteSelection{
                    paperArchiveDeleteSelection=nil
                    run("Moving notes to Bin…",{try await onArchiveTrash(selected)},onSuccess:{paperSelectedNotes=[];paperMultiSelect=false})
                }
            }
            Button("Cancel",role:.cancel){paperArchiveDeleteSelection=nil}
        }message:{Text("You can restore the notes from Recently Deleted.")}
        .fullScreenCover(item:$paperShareTarget){note in
            PaperSharePage(note:note,folderName:paperFolderName(note.folderId),close:{paperShareTarget=nil})
        }
        .sheet(isPresented:$paperReminderOpen,onDismiss:{paperReminderUI?.panelVisibility(false)}){
            if let id=detailNote?.id{
                PaperReminderDraftSheet(service:paperReminderUI?.service,draftID:id,savedNoteID:id,onChanged:{_ in})
            }else{Text("This note is no longer available.").padding()}
        }
    }
    private var legacyExpandedPage:some View{
        GeometryReader { geo in
            let unit = min(geo.size.width, 520) / 934
            ZStack(alignment: .bottom) {
                ((detailHasPaper ? detailColors?.background:nil) ?? (dark ? rgb(0x101c29) : rgb(0xf8efe2))).ignoresSafeArea()
                if !detailHasPaper {scenery}
                VStack(spacing: 0) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 24*unit) {
                            page(unit)
                        }
                        .padding(.horizontal, 60*unit)
                        .padding(.top, 12*unit)
                        .padding(.bottom, create ? 12*unit : 176*unit)
                        .frame(maxWidth: 520)
                    }.scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively)
                    if favoritesPage {
                        HStack{
                            Spacer()
                            Button{addFavoriteNote()}label:{
                                Image(systemName:"plus").font(.system(size:25,weight:.semibold)).foregroundStyle(dark ? rgb(0xffe9c7):.white)
                                    .frame(width:max(44,118*unit),height:max(44,118*unit)).background(actionMaterial(true))
                                    .frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                            }.buttonStyle(ExpandedPressStyle()).accessibilityLabel("New note").accessibilityIdentifier("favorite-add")
                        }.padding(.trailing,65*unit).padding(.bottom,12*unit)
                    }
                    if create { saveFolder(unit).padding(.horizontal,72*unit).padding(.bottom,9*unit) } else { rail(unit).padding(.horizontal,railInset*unit).padding(.bottom,12*unit) }
                }
            }
            .foregroundStyle(ink)
        }
    }
    private var paperPalette:GrapseePaperPalette{.init(dark:dark)}
    private func paperHeader(_ title:String,back:@escaping()->Void,trailing:String?=nil,action:(()->Void)?=nil,routeID:String?=nil,trailingID:String?=nil)->some View{
        let heading=PaperCopy(value:title,size:17.2,bold:true,color:paperPalette.text).accessibilityAddTraits(.isHeader)
        return ZStack{
            if let routeID{heading.accessibilityIdentifier(routeID)}
            else{heading}
            HStack{
                Button(action:back){
                    GrapseePaperIcon(name:"ChevronLeft",size:22,color:paperPalette.text).frame(width:44,height:44).contentShape(Rectangle())
                }.accessibilityLabel("Back").accessibilityIdentifier("paper-page-back")
                Spacer()
                if let trailing,let action{
                    Button(action:action){
                        PaperCopy(value:trailing,size:15,bold:true,color:paperPalette.action).frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                    }.accessibilityIdentifier(trailingID ?? (trailing=="Apply" ? "paper-folder-cover-apply":"paper-search-done"))
                }
            }
        }.padding(.horizontal,14).frame(minHeight:44)
    }
    private func paperFolderPreview(_ choice:PaperFolderDraftChoice,width:CGFloat,height:CGFloat)->some View{
        PaperFolderArtwork(illustration:choice.illustration,color:choice.color,icon:choice.icon,legacyCover:choice.legacyCover,
                           custom:choice.custom,catalogArtwork:choice.hasCatalogueArtwork,dark:dark,forceIllustrations:true).frame(width:width,height:height)
    }
    private var paperFolderDisplayName:String{
        let trimmed=name.trimmingCharacters(in:.whitespacesAndNewlines)
        return trimmed.isEmpty ? "New folder":trimmed
    }
    private func invalidatePaperFolderForm(){
        // The old native field/callback must not acquire a newly rendered
        // form after browser/location/route transitions.
        paperFolderFormOwner=UUID();paperFolderNameCommitToken=nil;paperFolderNameNativeFocused=false
        if paperFolderSavingOwner != nil{paperFolderSavingOwner=nil;folderSaving=false}
    }
    private func dismissPaperFolderInput(){
        UIApplication.shared.sendAction(#selector(NotesWritingField.commitGrapseeWriting),to:nil,from:nil,for:nil)
        createField=nil;paperFolderNameNativeFocused=false
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),to:nil,from:nil,for:nil)
    }
    private func withCommittedPaperFolderName(owner:UUID,_ action:@escaping()->Void){
        guard paper,create,pageActive,paperFolderFormOwner==owner,!paperCoverBrowser,!paperLocationOpen,
              !folderSaving,!paperFolderNameCommitPending else{return}
        let token=UUID();paperFolderNameCommitToken=token;dismissPaperFolderInput()
        DispatchQueue.main.async{
            guard paperFolderFormOwner==owner,paperFolderNameCommitToken==token else{return}
            paperFolderNameCommitToken=nil
            guard paper,create,pageActive,!paperCoverBrowser,!paperLocationOpen,!folderSaving else{return}
            action()
        }
    }
    private var paperCreateFolderPage:some View{
        let p=paperPalette,owner=paperFolderFormOwner
        return GeometryReader{viewport in
            let compact=viewport.size.height<790 && !ampleText
            VStack(spacing:0){
                if paperCoverBrowser{
                    paperHeader("Folder covers",back:paperCloseCoverBrowser,trailing:"Apply",action:paperApplyCover,routeID:"expanded-folder-covers").disabled(paperPhotoLoading)
                    ScrollView{paperCoverBrowserContent(compact:compact).disabled(paperPhotoLoading)}.scrollDismissesKeyboard(.interactively)
                }else{
                    paperHeader("Create folder",back:{withCommittedPaperFolderName(owner:owner,onBack)},routeID:"expanded-create-folder").disabled(folderSaving || paperFolderNameCommitPending)
                    ScrollView{
                        VStack(alignment:.leading,spacing:0){
                            VStack(spacing:8){
                                paperFolderPreview(paperFolderChoice,width:compact ? 170:180,height:compact ? 140:148)
                                PaperCopy(value:paperFolderDisplayName,size:18,bold:true,color:p.text).accessibilityIdentifier("paper-folder-live-name")
                                PaperCopy(value:"0 notes",size:13,color:p.secondary)
                            }.frame(maxWidth:.infinity).padding(.top,compact ? 8:16).padding(.bottom,compact ? 16:25)
                            PaperCopy(value:"Folder name",size:15,bold:true,color:p.text).padding(.bottom,9)
                            HStack(spacing:12){
                                GrapseePaperIcon(name:"Folder",size:19,color:p.secondary)
                                // The prior native UITextField was only 20pt
                                // high inside its 44pt outer row. Use the same
                                // true native 44pt full-height input as Tags.
                                let text=Binding(get:{name},set:{value in
                                    guard pageActive,paperFolderFormOwner==owner,!paperCoverBrowser,!folderSaving else{return}
                                    name=value;folderFeedback=""
                                })
                                let focused=Binding(get:{paperFolderFormOwner==owner && paperFolderNameNativeFocused},set:{value in
                                    guard pageActive,paperFolderFormOwner==owner,!paperCoverBrowser else{return}
                                    paperFolderNameNativeFocused=value
                                })
                                NotesSingleLineField(text:text,focused:focused,placeholder:"Folder name",
                                    font:GrapseePaperTypography.uiFont(14*typeMultiplier),ink:UIColor(p.text),
                                    placeholderInk:UIColor(p.secondary),caretInk:UIColor(p.action),identifier:"create-folder-name",
                                    label:"Folder name",returnKey:.done,animatesCaret:false,
                                    acceptsInput:!folderSaving && !paperFolderNameCommitPending,
                                    onSubmit:{if paperFolderFormOwner==owner{dismissPaperFolderInput()}})
                                    .frame(minHeight:44).id(owner)
                                if !name.isEmpty{
                                    Button{withCommittedPaperFolderName(owner:owner){name="";folderFeedback=""}}label:{GrapseePaperIcon(name:"CircleX",size:18,color:p.secondary).frame(width:44,height:44).contentShape(Rectangle())}
                                        .accessibilityLabel("Clear folder name").accessibilityIdentifier("paper-folder-clear-name")
                                }
                            }.padding(.leading,12).padding(.trailing,2).frame(minHeight:44).background(p.fill,in:RoundedRectangle(cornerRadius:14))
                            HStack{
                                PaperCopy(value:"Folder cover",size:18,bold:true,color:p.text)
                                Spacer()
                                Button{withCommittedPaperFolderName(owner:owner,paperOpenCoverBrowser)}label:{
                                    HStack(spacing:7){
                                        PaperCopy(value:"View all",size:13,bold:true,color:p.action)
                                        GrapseePaperIcon(name:"ChevronRight",size:14,color:p.action)
                                    }.frame(minHeight:44).contentShape(Rectangle())
                                }.accessibilityIdentifier("paper-folder-covers-all")
                            }.padding(.top,compact ? 16:24)
                            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:6),count:ampleText ? 2:4),spacing:compact ? 5:8){
                                ForEach(0..<8){index in
                                    paperCoverChoice(index:index,selected:paperFolderChoice.custom==nil && paperFolderChoice.illustration==index,height:compact ? 60:69){
                                        withCommittedPaperFolderName(owner:owner){
                                            paperFolderChoice.illustration=index;paperFolderChoice.custom=nil;paperFolderChoice.legacyCover = -1;paperFolderChoice.clearCatalogue()
                                        }
                                    }
                                }
                            }.padding(.top,5).padding(.bottom,compact ? 10:17)
                            Rectangle().fill(p.divider).frame(height:0.7)
                            Button{withCommittedPaperFolderName(owner:owner){paperLocationOpen=true}}label:{
                                HStack(spacing:12){
                                    GrapseePaperIcon(name:"FolderTree",size:20,color:p.text)
                                    PaperCopy(value:"Location",size:15,color:p.text)
                                    Spacer()
                                    PaperCopy(value:book.folders.first{$0.id==paperParentID}?.name ?? "My folders",size:13,color:p.secondary).lineLimit(1)
                                    GrapseePaperIcon(name:"ChevronRight",size:15,color:p.muted)
                                }.frame(minHeight:compact ? 51:63).contentShape(Rectangle())
                            }.accessibilityIdentifier("paper-folder-location")
                            Rectangle().fill(p.divider).frame(height:0.7)
                            // The whole visible row changes the real draft pin value. A native
                            // Toggle alone exposes only its intrinsic 31pt switch hit frame.
                            Button{
                                withCommittedPaperFolderName(owner:owner){paperPinFolder.toggle()}
                            }label:{
                                HStack(spacing:12){
                                    GrapseePaperIcon(name:"Pin",size:20,color:p.text)
                                    PaperCopy(value:"Pin to top",size:15,color:p.text)
                                    Spacer()
                                    Toggle("Pin to top",isOn:$paperPinFolder).labelsHidden().tint(p.primaryFill)
                                        .allowsHitTesting(false).accessibilityHidden(true)
                                }.frame(minHeight:compact ? 51:63).contentShape(Rectangle())
                            }.accessibilityLabel("Pin to top").accessibilityValue(paperPinFolder ? "1":"0")
                                .accessibilityAddTraits(paperPinFolder ? .isSelected:[])
                                .accessibilityIdentifier("paper-folder-pinned")
                        }.padding(.horizontal,22).padding(.bottom,8).frame(maxWidth:520).frame(maxWidth:.infinity)
                    }.scrollDismissesKeyboard(.interactively).scrollIndicators(.hidden).disabled(folderSaving || paperFolderNameCommitPending)
                    if !folderFeedback.isEmpty{
                        Text(folderFeedback).font(.caption).foregroundStyle(p.destructive).padding(.horizontal,22)
                            .accessibilityIdentifier("folder-save-feedback")
                    }
                    Button{withCommittedPaperFolderName(owner:owner){savePaperFolder(owner:owner)}}label:{
                        HStack(spacing:10){
                            if folderSaving{ProgressView().tint(p.onPrimary)}
                            else{GrapseePaperIcon(name:"Plus",size:21,color:p.onPrimary)}
                            PaperCopy(value:folderSaving ? "Creating…":"Create folder",size:15.3,bold:true,color:p.onPrimary)
                        }.frame(maxWidth:.infinity,minHeight:49).background(p.primaryFill,in:RoundedRectangle(cornerRadius:15)).contentShape(Rectangle())
                    }.disabled(folderSaving || paperFolderNameCommitPending).padding(.horizontal,22).padding(.bottom,8).accessibilityIdentifier("save-folder")
                }
            }.frame(maxWidth:520).frame(maxWidth:.infinity)
        }.background(p.background.ignoresSafeArea()).foregroundStyle(p.text).tint(p.action).buttonStyle(.plain)
            .sheet(isPresented:$paperLocationOpen){paperFolderLocationSheet}
            .sheet(isPresented:Binding(get:{paperFolderCatalogueOwner != nil},set:{if !$0{paperFolderCatalogueOwner=nil}})){
                if let owner=paperFolderCatalogueOwner{
                    PaperCatalogueCoverPicker(role:"folder",close:{if paperFolderCatalogueOwner==owner{paperFolderCatalogueOwner=nil}},choose:{cover,entry in
                        guard pageActive,paperCoverBrowser,paperFolderCatalogueOwner==owner,!paperPhotoLoading else{return "The folder cover choice changed. Open it again."}
                        paperFolderCandidate.setCatalogue(cover,entry);paperFolderCatalogueOwner=nil
                        return nil
                    })
                }
            }
            .onChange(of:paperPhotoSelection){selection in
                guard let selection,paperCoverBrowser else{return}
                let token=UUID();paperPhotoToken=token;paperPhotoLoading=true;paperPhotoError=nil
                Task{@MainActor in
                    defer{if paperPhotoToken==token{paperPhotoLoading=false;paperPhotoToken=nil;paperPhotoSelection=nil}}
                    do{
                        guard let picked=try await selection.loadTransferable(type:PaperFolderPickedPhoto.self) else{throw NotesError.invalidMetadata}
                        guard paperPhotoToken==token,paperCoverBrowser else{return}
                        paperFolderCandidate.custom=picked.cover;paperFolderCandidate.illustration=nil;paperFolderCandidate.legacyCover = -1;paperFolderCandidate.clearCatalogue()
                    }catch{if paperPhotoToken==token{paperPhotoError="That image could not be imported. Your current cover has not changed."}}
                }
            }
    }
    private func paperCoverChoice(index:Int,selected:Bool,height:CGFloat,action:@escaping()->Void)->some View{
        let p=paperPalette
        return Button(action:action){
            ZStack(alignment:.bottomTrailing){
                RoundedRectangle(cornerRadius:14).fill(selected ? p.tint:Color.clear)
                    .overlay(RoundedRectangle(cornerRadius:14).strokeBorder(selected ? p.action:Color.clear,lineWidth:1.6))
                Image("paper_f"+String(index)).resizable().scaledToFit().opacity(dark ? 0.93:1)
                    .padding(7).frame(maxWidth:.infinity,maxHeight:.infinity)
                if selected{
                    Circle().fill(p.primaryFill).frame(width:21,height:21)
                        .overlay(GrapseePaperIcon(name:"Check",size:13,color:p.onPrimary))
                        .padding(2)
                }
            }.frame(height:max(44,height)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("Illustrated cover "+String(index+1))
            .accessibilityIdentifier("paper-folder-cover-"+String(index)).accessibilityAddTraits(selected ? .isSelected:[])
    }
    private func paperOpenCoverBrowser(){
        createField=nil;invalidatePaperFolderForm();paperFolderCandidate=paperFolderChoice;paperDescriptionCandidate=description
        paperCoverSegment=paperFolderChoice.hasCatalogueArtwork ? 0:(paperFolderChoice.custom != nil ? 2:paperFolderChoice.illustration==nil ? 1:0)
        paperCoverBrowser=true;paperPhotoError=nil
    }
    private func paperCloseCoverBrowser(){
        guard !paperPhotoLoading else{return}
        createField=nil;invalidatePaperFolderForm();paperCoverBrowser=false;paperFolderCatalogueOwner=nil;paperPhotoSelection=nil;paperPhotoToken=nil;paperPhotoError=nil
    }
    private func paperApplyCover(){
        guard !paperPhotoLoading else{return}
        paperFolderChoice=paperFolderCandidate;description=paperDescriptionCandidate;paperCloseCoverBrowser()
    }
    private func paperCoverBrowserContent(compact:Bool)->some View{
        let p=paperPalette
        return VStack(alignment:.leading,spacing:0){
            VStack(spacing:12){
                paperFolderPreview(paperFolderCandidate,width:compact ? 185:194,height:compact ? 150:158)
                PaperCopy(value:paperFolderDisplayName,size:18,bold:true,color:p.text)
            }.frame(maxWidth:.infinity).padding(.top,compact ? 12:20).padding(.bottom,compact ? 20:28)
            HStack(spacing:0){
                ForEach(0..<3){index in
                    Button{createField=nil;paperCoverSegment=index}label:{
                        PaperCopy(value:["Illustrated","Colours","My photos"][index],size:13,bold:paperCoverSegment==index,color:paperCoverSegment==index ? p.action:p.secondary)
                            .frame(maxWidth:.infinity,minHeight:44)
                            .background(paperCoverSegment==index ? p.selectedSegment:Color.clear,in:RoundedRectangle(cornerRadius:12))
                            .contentShape(Rectangle())
                    }.accessibilityIdentifier("paper-cover-segment-"+String(index)).accessibilityAddTraits(paperCoverSegment==index ? .isSelected:[])
                }
            }.padding(3).background(p.fill,in:RoundedRectangle(cornerRadius:14))
            if paperCoverSegment==0{
                HStack{
                    PaperCopy(value:"Notebook set",size:18,bold:true,color:p.text)
                    Spacer()
                    Button{paperNotebookSetSaved.toggle()}label:{
                        GrapseePaperIcon(name:"Bookmark",size:21,color:paperNotebookSetSaved ? p.action:p.secondary).frame(width:44,height:44).contentShape(Rectangle())
                    }.accessibilityLabel(paperNotebookSetSaved ? "Remove notebook set bookmark":"Bookmark notebook set")
                    .accessibilityAddTraits(paperNotebookSetSaved ? .isSelected:[]).accessibilityIdentifier("paper-folder-bookmark-set")
                }.padding(.top,compact ? 18:34)
                Button{createField=nil;paperFolderCatalogueOwner=UUID()}label:{
                    HStack{
                        GrapseePaperIcon(name:"Search",size:20,color:p.action)
                        VStack(alignment:.leading,spacing:3){
                            PaperCopy(value:"Find folder artwork",size:15,bold:true,color:p.action)
                            if paperFolderCandidate.hasCatalogueArtwork{PaperCopy(value:"Catalogue artwork selected",size:12,color:p.secondary)}
                        }
                        Spacer();GrapseePaperIcon(name:"ChevronRight",size:15,color:p.secondary)
                    }.frame(minHeight:48).contentShape(Rectangle())
                }.accessibilityIdentifier("paper-folder-catalogue-open").padding(.top,8)
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:10),count:ampleText ? 2:3),spacing:compact ? 9:13){
                    ForEach(0..<9){index in
                        paperCoverChoice(index:index,selected:paperFolderCandidate.custom==nil && paperFolderCandidate.illustration==index,height:compact ? 94:104){
                            paperFolderCandidate.illustration=index;paperFolderCandidate.custom=nil;paperFolderCandidate.legacyCover = -1;paperFolderCandidate.clearCatalogue()
                        }
                    }
                }.padding(.top,9)
                if paperFolderCandidate.hasCatalogueArtwork{
                    Button{
                        paperFolderCandidate.custom=nil;paperFolderCandidate.illustration=nil
                        paperFolderCandidate.legacyCover = -1;paperFolderCandidate.clearCatalogue()
                    }label:{PaperCopy(value:"Remove artwork",size:14,bold:true,color:p.destructive).frame(minWidth:44,minHeight:44).contentShape(Rectangle())}
                        .accessibilityIdentifier("paper-folder-catalogue-remove")
                }
            }else if paperCoverSegment==1{
                PaperCopy(value:"Folder colour",size:18,bold:true,color:p.text).padding(.top,18)
                LazyVGrid(columns:[GridItem(.adaptive(minimum:44,maximum:ampleText ? 96:55),spacing:6)],spacing:8){
                    ForEach(palette.indices,id:\.self){index in
                        Button{
                            paperFolderCandidate.color=index;paperFolderCandidate.illustration=nil;paperFolderCandidate.custom=nil;paperFolderCandidate.legacyCover = -1;paperFolderCandidate.clearCatalogue()
                        }label:{
                            Circle().fill(rgb(palette[index])).frame(width:30,height:30)
                                .overlay{if paperFolderCandidate.illustration==nil && paperFolderCandidate.custom==nil && paperFolderCandidate.color==index{GrapseePaperIcon(name:"Check",size:14,color:.white)}}
                                .frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                        }.accessibilityLabel("Folder color "+String(index+1)).accessibilityIdentifier("folder-color-"+String(index))
                            .accessibilityAddTraits(paperFolderCandidate.illustration==nil && paperFolderCandidate.custom==nil && paperFolderCandidate.color==index ? .isSelected:[])
                    }
                }.padding(.vertical,8)
                PaperCopy(value:"Folder icon",size:17,bold:true,color:p.text).padding(.top,8)
                LazyVGrid(columns:[GridItem(.adaptive(minimum:44,maximum:ampleText ? 96:55),spacing:6)],spacing:8){
                    ForEach(icons.indices,id:\.self){index in
                        Button{
                            paperFolderCandidate.icon=index;paperFolderCandidate.illustration=nil;paperFolderCandidate.custom=nil;paperFolderCandidate.clearCatalogue()
                        }label:{
                            Image(systemName:icons[index]).font(.system(size:20)).foregroundStyle(paperFolderCandidate.illustration==nil && paperFolderCandidate.custom==nil && paperFolderCandidate.icon==index ? p.action:p.secondary)
                                .frame(minWidth:44,minHeight:44)
                                .background(paperFolderCandidate.illustration==nil && paperFolderCandidate.custom==nil && paperFolderCandidate.icon==index ? p.tint:p.fill,in:RoundedRectangle(cornerRadius:10)).contentShape(Rectangle())
                        }.accessibilityLabel(icons[index]).accessibilityIdentifier("folder-icon-"+String(index))
                            .accessibilityAddTraits(paperFolderCandidate.illustration==nil && paperFolderCandidate.custom==nil && paperFolderCandidate.icon==index ? .isSelected:[])
                    }
                }.padding(.vertical,8)
                PaperCopy(value:"Cover artwork (legacy)",size:16,bold:true,color:p.text).padding(.top,12)
                ScrollView(.horizontal,showsIndicators:false){
                    HStack{
                        ForEach(-1..<4,id:\.self){i in
                            Button{
                                paperFolderCandidate.legacyCover=i;paperFolderCandidate.illustration=nil;paperFolderCandidate.custom=nil;paperFolderCandidate.clearCatalogue()
                            }label:{
                                Group{
                                    if i<0{GrapseePaperIcon(name:"X",size:22,color:p.secondary)}
                                    else{Image(prefix+"expand_cover_"+String(i)).resizable().scaledToFill().frame(width:65,height:65).clipped()}
                                }.frame(width:65,height:65).background(p.fill,in:RoundedRectangle(cornerRadius:9))
                                    .overlay(RoundedRectangle(cornerRadius:9).strokeBorder(paperFolderCandidate.illustration==nil && paperFolderCandidate.custom==nil && paperFolderCandidate.legacyCover==i ? p.action:Color.clear,lineWidth:1.5)).contentShape(Rectangle())
                            }.accessibilityLabel(i<0 ? "No cover":"Cover "+String(i+1)).accessibilityIdentifier("folder-cover-"+String(i))
                                .accessibilityAddTraits(paperFolderCandidate.illustration==nil && paperFolderCandidate.custom==nil && paperFolderCandidate.legacyCover==i ? .isSelected:[])
                        }
                    }
                }.padding(.vertical,8)
                HStack{
                    PaperCopy(value:"Description (optional)",size:16,bold:true,color:p.text)
                    Spacer()
                    if createField == .description{
                        Button{createField=nil}label:{
                            PaperCopy(value:"Done",size:14,bold:true,color:p.action).frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                        }.accessibilityIdentifier("create-folder-keyboard-done")
                    }
                }.padding(.top,12)
                TextEditor(text:$paperDescriptionCandidate).focused($createField,equals:.description).scrollContentBackground(.hidden).frame(minHeight:88)
                    .padding(7).background(p.fill,in:RoundedRectangle(cornerRadius:12)).accessibilityIdentifier("paper-folder-description")
            }else{
                PaperCopy(value:"My photos",size:18,bold:true,color:p.text).padding(.top,20)
                if let photo=paperFolderCandidate.custom,!paperFolderCandidate.hasCatalogueArtwork{
                    NotesCoverArtwork(custom:photo,asset:"").frame(height:150).frame(maxWidth:.infinity).clipped().clipShape(RoundedRectangle(cornerRadius:12))
                }
                PhotosPicker(selection:$paperPhotoSelection,matching:.images){
                    HStack{
                        GrapseePaperIcon(name:"ImagePlus",size:21,color:p.action)
                        PaperCopy(value:"Choose a photo",size:15,bold:true,color:p.action)
                        Spacer();GrapseePaperIcon(name:"ChevronRight",size:15,color:p.action)
                    }.padding(.horizontal,12).frame(minHeight:52).background(p.fill,in:RoundedRectangle(cornerRadius:12)).contentShape(Rectangle())
                }.disabled(paperPhotoLoading).accessibilityIdentifier("paper-folder-photo-picker").padding(.top,12)
                if paperFolderCandidate.custom != nil,!paperFolderCandidate.hasCatalogueArtwork{
                    Button{paperFolderCandidate.custom=nil;paperFolderCandidate.illustration=0;paperFolderCandidate.legacyCover = -1;paperFolderCandidate.clearCatalogue()}label:{
                        PaperCopy(value:"Remove photo",size:14,bold:true,color:p.destructive).frame(minHeight:44)
                    }.disabled(paperPhotoLoading).accessibilityIdentifier("paper-folder-photo-remove")
                }
                if paperPhotoLoading{ProgressView("Importing selected photo…")}
                if let paperPhotoError{Text(paperPhotoError).foregroundStyle(p.destructive).font(.caption)}
                PaperCopy(value:"Only the selected, private still-image copy is stored in the folder.",size:12,color:p.secondary).padding(.top,8)
            }
        }.padding(.horizontal,22).padding(.bottom,16).frame(maxWidth:520).frame(maxWidth:.infinity)
    }
    private var paperFolderLocationSheet:some View{
        let p=paperPalette
        return VStack(spacing:6){
            paperHeader("Location",back:{paperLocationOpen=false})
            ScrollView{
                VStack(spacing:8){
                    Button{paperParentID=nil;paperLocationOpen=false}label:{
                        HStack{
                            GrapseePaperIcon(name:"Folder",size:24,color:p.action)
                            PaperCopy(value:"My folders",size:15,bold:true,color:p.text)
                            Spacer();if paperParentID==nil{GrapseePaperIcon(name:"Check",size:19,color:p.action)}
                        }.padding(.horizontal,10).frame(minHeight:48).contentShape(Rectangle())
                    }.accessibilityIdentifier("paper-folder-parent-root")
                    ForEach(book.folders){folder in
                        Button{paperParentID=folder.id;paperLocationOpen=false}label:{
                            HStack(spacing:10){
                                PaperFolderArtwork(folder:folder,dark:dark).frame(width:48,height:42)
                                PaperCopy(value:folder.name,size:15,bold:true,color:p.text)
                                Spacer();if paperParentID==folder.id{GrapseePaperIcon(name:"Check",size:19,color:p.action)}
                            }.padding(.horizontal,10).frame(minHeight:48).contentShape(Rectangle())
                        }.accessibilityIdentifier("paper-folder-parent-"+folder.id)
                    }
                }.padding(.horizontal,18)
            }
        }.background(p.background.ignoresSafeArea()).buttonStyle(.plain).presentationDetents([.medium,.large])
    }
    private func savePaperFolder(owner:UUID){
        guard paper,create,pageActive,paperFolderFormOwner==owner,!folderSaving,!paperPhotoLoading,!paperCoverBrowser,!paperLocationOpen else{return}
        let clean=name.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !clean.isEmpty,clean.utf16.count<=120 else{folderFeedback="Enter a folder name of 1–120 characters.";paperFolderNameNativeFocused=true;return}
        guard !book.folders.contains(where:{$0.name.caseInsensitiveCompare(clean) == .orderedSame}) else{folderFeedback="Choose a unique folder name.";return}
        guard description.utf16.count<=160 else{folderFeedback="Use 160 characters or fewer in the description.";return}
        let selection=paperFolderChoice,desc=description,parent=paperParentID,pin=paperPinFolder
        folderSaving=true;paperFolderSavingOwner=owner;folderFeedback="";createField=nil
        Task{@MainActor in
            defer{if paperFolderSavingOwner==owner{paperFolderSavingOwner=nil;folderSaving=false}}
            do{
                try await onCreatePaperFolder(clean,selection,desc,parent,pin)
                if pageActive,paperFolderFormOwner==owner,paperFolderSavingOwner==owner{onBack()}
            }
            catch{if pageActive,paperFolderFormOwner==owner,paperFolderSavingOwner==owner{folderFeedback="The folder was not saved. Your choices are still here."}}
        }
    }

    private enum PaperSearchFileType:String,CaseIterable,Identifiable,Hashable{
        case images,checklists,scans,recordings,drawings,files
        var id:String{rawValue}
        var title:String{rawValue.capitalized}
        var icon:String{
            switch self{
            case .images:return "Image";case .checklists:return "ListChecks";case .scans:return "ScanLine"
            case .recordings:return "Mic";case .drawings:return "PenTool";case .files:return "Paperclip"
            }
        }
        // Capture provenance is explicit metadata. Imported or legacy audio
        // is a file, not evidence that this app made a recording. Existing
        // image files remain discoverable by their actual supported file type.
        static func attachmentType(_ attachment:NoteAttachment)->PaperSearchFileType{
            if isDrawingNoteAttachment(attachment){return .drawings}
            if attachment.sourceKind == .scan{return .scans}
            if attachment.sourceKind == .audio{return .recordings}
            if attachment.sourceKind == .image{return .images}
            let name=attachment.name.lowercased(),ext=(name as NSString).pathExtension
            if let type=UTType(filenameExtension:ext),type.conforms(to:.image){return .images}
            return .files
        }
        // One note can match several types, but never counts twice in one
        // result set. Use the exact same predicate in discovery and results.
        static func types(in note:Note)->Set<PaperSearchFileType>{
            var found=Set(note.attachments.map{Self.attachmentType($0)})
            if note.kind == .checklist || (note.richVersion != 1 && note.body.components(separatedBy:"\n").contains(where:{expandedTask($0) != nil})){
                found.insert(.checklists)
            }
            return found
        }
        func matches(_ note:Note)->Bool{Self.types(in:note).contains(self)}
    }
    private var paperSearchPage:some View{
        let p=paperPalette
        let q=query.trimmingCharacters(in:.whitespacesAndNewlines)
        let hasResults = !q.isEmpty || category != 0 || paperSearchType != nil
        return GeometryReader{viewport in
            let compact=viewport.size.height<790 && !ampleText
            VStack(spacing:0){
                paperHeader("Search",back:{paperSpeech.stop();paperSearchNativeFocused=false;onBack()},trailing:"Done",action:{
                    paperSpeech.stop();paperSearchNativeFocused=false
                    if !q.isEmpty{rememberThenOpen(q,onBack)}else{onBack()}
                },routeID:"expanded-search")
                ScrollView{
                    VStack(alignment:.leading,spacing:0){
                        paperSearchBox(p).padding(.top,compact ? 10:16)
                        paperSearchScopes(p).padding(.top,compact ? 9:13)
                        if let paperSearchType{
                            Button{self.paperSearchType=nil;category=0}label:{
                                HStack{
                                    GrapseePaperIcon(name:paperSearchType.icon,size:17,color:p.action)
                                    PaperCopy(value:paperSearchType.title,size:13,bold:true,color:p.action)
                                    GrapseePaperIcon(name:"X",size:14,color:p.action)
                                }.padding(.horizontal,10).frame(minHeight:44).background(p.tint,in:RoundedRectangle(cornerRadius:10)).contentShape(Rectangle())
                            }.accessibilityLabel("Clear "+paperSearchType.title+" filter").accessibilityIdentifier("paper-search-clear-type")
                        }
                        if let feedback=paperSpeech.feedback{
                            PaperCopy(value:feedback,size:12,color:p.secondary).padding(.top,5).accessibilityIdentifier("paper-search-voice-feedback")
                        }
                        if hasResults{paperSearchResults(q,p,compact:compact)}
                        else{paperSearchDiscover(p,compact:compact)}
                    }.padding(.horizontal,22).padding(.bottom,10).frame(maxWidth:560).frame(maxWidth:.infinity)
                }.scrollDismissesKeyboard(.interactively).scrollIndicators(.hidden)
                PaperNavigationRail(p:p,selected:"Notes",createPage:{paperSpeech.stop();paperSearchNativeFocused=false;onNavigate(.create)},
                    notes:{paperSpeech.stop();onRoot("Notes")},folders:{paperSpeech.stop();onRoot("Folders")},
                    tags:{paperSpeech.stop();onRoot("Tags")},more:{paperSpeech.stop();onRoot("More")},
                    newNote:{paperSpeech.stop();onNew(nil)},checklist:{paperSpeech.stop();onCreateChecklist()},scan:{paperSpeech.stop();onCreateScan()},draw:{paperSpeech.stop();onCreateDrawing()})
            }
        }.background(p.background.ignoresSafeArea()).foregroundStyle(p.text).tint(p.action).buttonStyle(.plain)
    }
    private func paperSearchBox(_ p:GrapseePaperPalette)->some View{
        HStack(spacing:12){
            GrapseePaperIcon(name:"Search",size:20,color:p.secondary)
            NotesSingleLineField(text:$query,focused:$paperSearchNativeFocused,placeholder:"Search your notes",
                font:GrapseePaperTypography.uiFont(14*typeMultiplier),ink:UIColor(p.text),
                placeholderInk:UIColor(p.secondary),caretInk:UIColor(p.action),identifier:"search-input",
                label:"Search your notes",returnKey:.search,animatesCaret:false,
                onBegin:{paperSpeech.stop()},onSubmit:{paperSpeech.stop();submitSearch()})
                .frame(minHeight:44)
            if query.isEmpty || paperSpeech.listening || paperSpeech.preparing{
                Button{
                    paperSearchNativeFocused=false
                    if paperSpeech.listening || paperSpeech.preparing{paperSpeech.stop();if !query.isEmpty{submitSearch()}}
                    else{
                        paperSpeech.start{recognized,final in
                            guard pageActive,destination == .search else{return}
                            query=recognized
                            if final{submitSearch()}
                        }
                    }
                }label:{
                    if paperSpeech.preparing{ProgressView().frame(width:44,height:44)}
                    else{GrapseePaperIcon(name:paperSpeech.listening ? "Square":"Mic",size:20,color:paperSpeech.listening ? p.action:p.secondary)
                        .frame(width:44,height:44).contentShape(Rectangle())}
                }.accessibilityLabel(paperSpeech.listening ? "Stop voice search":paperSpeech.preparing ? "Cancel voice search":"Voice search")
                    .accessibilityIdentifier("paper-search-voice")
            }else{
                Button{query="";paperSearchType=nil;paperSpeech.stop()}label:{
                    GrapseePaperIcon(name:"CircleX",size:18,color:p.secondary).frame(width:44,height:44).contentShape(Rectangle())
                }.accessibilityLabel("Clear search").accessibilityIdentifier("search-clear-query")
            }
        }.padding(.leading,12).padding(.trailing,2).frame(minHeight:44).background(p.fill,in:RoundedRectangle(cornerRadius:14))
    }
    private func paperSearchScopes(_ p:GrapseePaperPalette)->some View{
        HStack(spacing:4){
            ScrollView(.horizontal,showsIndicators:false){
                HStack(spacing:6){
                    ForEach(0..<4){index in
                        Button{category=index;paperSearchType=nil;paperSearchNativeFocused=false}label:{
                            HStack(spacing:5){
                                if index != 0{GrapseePaperIcon(name:["","FileText","Folder","Tag"][index],size:16,color:category==index ? p.action:p.secondary)}
                                PaperCopy(value:["All","Notes","Folders","Tags"][index],size:12.4,bold:true,color:category==index ? p.action:p.secondary).lineLimit(1)
                            }.padding(.horizontal,11).frame(height:31).background(category==index ? p.tint:p.fill,in:Capsule())
                                .frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                        }.accessibilityIdentifier("search-filter-"+["all","notes","folders","tags"][index])
                            .accessibilityAddTraits(category==index ? .isSelected:[])
                    }
                }
            }
            Menu{
                Button("Recently updated"){order=0}
                Button("Title A–Z"){order=1}
                Divider()
                Button("All results"){category=0;paperSearchType=nil}
                Button("Collections"){category=4;paperSearchType=nil}
                ForEach(PaperSearchFileType.allCases){kind in
                    Button(kind.title){category=1;paperSearchType=kind}
                }
            }label:{
                GrapseePaperIcon(name:"SlidersHorizontal",size:21,color:category==4 || paperSearchType != nil ? p.action:p.secondary)
                    .frame(width:44,height:44).contentShape(Rectangle())
            }.accessibilityLabel("Search options").accessibilityIdentifier("expanded-options")
                .accessibilityValue(category==4 ? "Collections":order==0 ? "Recently updated":"Title A to Z")
        }
    }
    private func paperSearchDiscover(_ p:GrapseePaperPalette,compact:Bool)->some View{
        let active=book.notes.filter{!$0.archived}
        var counts:[PaperSearchFileType:Int]=[:]
        for note in active{for kind in PaperSearchFileType.types(in:note){counts[kind,default:0]+=1}}
        return VStack(alignment:.leading,spacing:0){
            HStack{
                PaperCopy(value:"Recent searches",size:18,bold:true,color:p.text)
                Spacer()
                Button{run("Clearing search history…"){try await onClearSearch()}}label:{
                    PaperCopy(value:"Clear",size:13,bold:true,color:p.action)
                        .frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                }.disabled(book.recentSearches.isEmpty).accessibilityIdentifier("paper-search-clear-history")
            }.padding(.top,compact ? 8:14)
            if book.recentSearches.isEmpty{PaperCopy(value:"No recent searches",size:13,color:p.secondary).padding(.vertical,14)}
            ForEach(book.recentSearches,id:\.self){recent in
                Button{query=recent;submitSearch()}label:{
                    HStack(spacing:14){
                        GrapseePaperIcon(name:"History",size:20,color:p.secondary)
                        PaperCopy(value:recent,size:14,color:p.text).lineLimit(2)
                        Spacer();GrapseePaperIcon(name:"ArrowUpLeft",size:16,color:p.muted)
                    }.frame(minHeight:44).contentShape(Rectangle())
                }.accessibilityIdentifier("paper-recent-search-"+recent)
            }
            Rectangle().fill(p.divider).frame(height:0.7).padding(.top,9)
            HStack{
                PaperCopy(value:"Find by type",size:22,bold:true,color:p.text)
                    .overlay(alignment:.bottomTrailing){PaperHomeArt(name:"greeting_stroke",dark:dark).frame(width:55,height:7).offset(y:5)}
                Spacer()
                Image("paper_k1").resizable().scaledToFit().frame(width:112,height:78).accessibilityHidden(true)
            }.padding(.top,compact ? 11:18).padding(.bottom,8)
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:10),count:ampleText ? 1:2),spacing:compact ? 9:14){
                ForEach(PaperSearchFileType.allCases){kind in
                    Button{paperSearchType=kind;category=1;paperSearchNativeFocused=false}label:{
                        HStack(spacing:10){
                            GrapseePaperIcon(name:kind.icon,size:21,color:p.action)
                            PaperCopy(value:kind.title,size:14,bold:true,color:p.text).lineLimit(2)
                            Spacer(minLength:0);PaperCopy(value:String(counts[kind,default:0]),size:12.5,color:p.secondary)
                        }.padding(.horizontal,13).frame(minHeight:compact ? 52:56).background(p.fill,in:RoundedRectangle(cornerRadius:15)).contentShape(Rectangle())
                    }.accessibilityLabel(kind.title+", "+String(counts[kind,default:0]))
                        .accessibilityIdentifier("paper-search-type-"+kind.rawValue)
                }
            }
            if !book.tags.isEmpty{
                ScrollView(.horizontal,showsIndicators:false){
                    HStack(spacing:7){ForEach(book.tags){tag in paperSearchTag(tag,p)}}
                }.padding(.top,compact ? 12:20)
            }
        }.accessibilityElement(children:.contain).accessibilityIdentifier("paper-search-discovery")
    }
    private func paperSearchTag(_ tag:NoteTag,_ p:GrapseePaperPalette)->some View{
        Button{query=tag.name;paperSearchType=nil;category=0;submitSearch()}label:{
            PaperCopy(value:"#"+tag.name,size:13,bold:true,color:p.action).padding(.horizontal,12).frame(height:30)
                .background(p.tint,in:RoundedRectangle(cornerRadius:10)).frame(minHeight:44).contentShape(Rectangle())
        }.accessibilityIdentifier("paper-search-tag-"+tag.id)
    }
    private func paperSearchResults(_ q:String,_ p:GrapseePaperPalette,compact:Bool)->some View{
        let result=book.searchNotebook(q)
        let matches=result.notes.filter{paperSearchType?.matches($0) ?? true}
        let rows=order==0 ? matches:matches.sorted{a,b in
            let comp=a.displayTitle.localizedCaseInsensitiveCompare(b.displayTitle)
            return comp == .orderedSame ? a.id.uuidString<b.id.uuidString:comp == .orderedAscending
        }
        let folders=(q.isEmpty && category != 2) || paperSearchType != nil ? []:result.folders
        let tags=(q.isEmpty && category != 3) || paperSearchType != nil ? []:result.tags
        let collections=(q.isEmpty && category != 4) || paperSearchType != nil ? []:result.collections
        return VStack(alignment:.leading,spacing:5){
            if category==0 || category==1{
                HStack{
                    PaperCopy(value:"\(rows.count) "+(rows.count==1 ? "note":"notes"),size:18,bold:true,color:p.text)
                        .accessibilityIdentifier("paper-search-note-count")
                    Spacer()
                    Menu{
                        Button("Last edited"){order=0}
                        Button("Title A–Z"){order=1}
                    }label:{GrapseePaperIcon(name:"ArrowDownWideNarrow",size:21,color:p.secondary).frame(width:44,height:44).contentShape(Rectangle())}
                        .accessibilityLabel("Sort results").accessibilityIdentifier("paper-search-sort")
                }
                LazyVStack(spacing:0){
                    ForEach(rows){note in paperSearchNoteRow(note,query:q,p,compact:compact)}
                }
                if rows.isEmpty{PaperCopy(value:"No matching notes",size:13,color:p.secondary).padding(.vertical,12)}
            }
            if (category==0 || category==2) && !folders.isEmpty{
                PaperCopy(value:"\(folders.count) "+(folders.count==1 ? "folder":"folders"),size:18,bold:true,color:p.text).padding(.top,12)
                ForEach(folders){folder in
                    Button{rememberThenOpen(q){onOpenFolder(folder.id)}}label:{
                        HStack(spacing:12){
                            PaperFolderArtwork(folder:folder,dark:dark).frame(width:53,height:46)
                            PaperCopy(value:folder.name,size:15,bold:true,color:p.text)
                            Spacer();GrapseePaperIcon(name:"ChevronRight",size:15,color:p.secondary)
                        }.frame(minHeight:55).contentShape(Rectangle())
                    }.accessibilityIdentifier("search-folder-"+folder.id)
                }
            }
            if (category==0 || category==3) && !tags.isEmpty{
                PaperCopy(value:"\(tags.count) "+(tags.count==1 ? "tag":"tags"),size:18,bold:true,color:p.text).padding(.top,18)
                ScrollView(.horizontal,showsIndicators:false){
                    HStack(spacing:6){
                        ForEach(tags){tag in
                            Button{rememberThenOpen(q){onNavigate(.collection("tag:"+tag.id))}}label:{
                                PaperCopy(value:"#"+tag.name,size:13,bold:true,color:p.action).padding(.horizontal,12).frame(height:30)
                                    .background(p.tint,in:RoundedRectangle(cornerRadius:10)).frame(minHeight:44).contentShape(Rectangle())
                            }.accessibilityIdentifier("search-tag-"+tag.id)
                        }
                    }
                }
            }
            if (category==0 || category==4) && !collections.isEmpty{
                PaperCopy(value:"\(collections.count) collections",size:18,bold:true,color:p.text).padding(.top,12)
                ForEach(collections){collection in
                    Button{rememberThenOpen(q){onNavigate(collection.id=="favorites" ? .favorites:.collection(collection.id))}}label:{
                        HStack{
                            GrapseePaperIcon(name:"Layers",size:21,color:p.action)
                            PaperCopy(value:collection.name,size:15,bold:true,color:p.text)
                            Spacer();GrapseePaperIcon(name:"ChevronRight",size:15,color:p.secondary)
                        }.frame(minHeight:48).contentShape(Rectangle())
                    }.accessibilityIdentifier("search-collection-"+collection.id)
                }
            }
            if (category==2 && folders.isEmpty) || (category==3 && tags.isEmpty) || (category==4 && collections.isEmpty){
                PaperCopy(value:"No matching results",size:13,color:p.secondary).padding(.vertical,22)
            }
        }.padding(.top,compact ? 8:14).accessibilityElement(children:.contain).accessibilityIdentifier("paper-search-results")
    }
    private func paperSearchSnippet(_ note:Note,query:String,p:GrapseePaperPalette)->Text{
        let body=visibleNoteBody(note).split(whereSeparator:{ $0.isWhitespace }).joined(separator:" ")
        let source=body.isEmpty ? note.displayTitle:body
        let found=query.isEmpty ? nil:source.range(of:query,options:.caseInsensitive)
        let snippet:String
        if let found{
            let start=source.index(found.lowerBound,offsetBy:-36,limitedBy:source.startIndex) ?? source.startIndex
            let end=source.index(found.upperBound,offsetBy:60,limitedBy:source.endIndex) ?? source.endIndex
            snippet=(start==source.startIndex ? "":"…")+String(source[start..<end])+(end==source.endIndex ? "":"…")
        }else{snippet=String(source.prefix(100))}
        var styled=AttributedString(snippet)
        if !query.isEmpty,let match=snippet.range(of:query,options:.caseInsensitive),let range=Range<AttributedString.Index>(match,in:styled){
            styled[range].foregroundColor=p.text
            styled[range].backgroundColor=dark ? Color(red:0.37,green:0.26,blue:0.10):Color(red:1,green:0.89,blue:0.54)
            styled[range].font=GrapseePaperTypography.font(12.8,bold:true)
        }
        return Text(styled).font(GrapseePaperTypography.font(12.8)).foregroundColor(p.secondary)
    }
    private func paperSearchNoteRow(_ note:Note,query:String,_ p:GrapseePaperPalette,compact:Bool)->some View{
        let folderName=book.folders.first{$0.id==note.folderId}?.name
        return VStack(spacing:0){
            HStack(alignment:.top,spacing:12){
                Button{rememberThenOpen(query){onRead(note)}}label:{
                    HStack(alignment:.top,spacing:13){
                        PaperNoteArtwork(note:note,dark:dark).frame(width:57,height:57).clipShape(RoundedRectangle(cornerRadius:11))
                        VStack(alignment:.leading,spacing:4){
                            PaperCopy(value:note.displayTitle,size:15,bold:true,color:p.text).lineLimit(2)
                            paperSearchSnippet(note,query:query,p:p).lineLimit(2)
                            PaperCopy(value:(folderName.map{$0+" · "} ?? "")+paperNotebookDate(note.updatedAt),size:11.5,color:p.muted).lineLimit(2)
                        }.frame(maxWidth:.infinity,alignment:.leading)
                    }.frame(maxWidth:.infinity,minHeight:57,alignment:.leading).contentShape(Rectangle())
                }.accessibilityIdentifier("expanded-note-"+note.id.uuidString)
                Menu{
                    Button("Open note"){rememberThenOpen(query){onRead(note)}}
                    Button("Edit note"){rememberThenOpen(query){onOpen(note)}}
                    Button(note.pinned ? "Unpin":"Pin"){run{try await onMetadata(note,!note.pinned,nil,nil,nil)}}
                    Button(note.favorite ? "Remove favorite":"Favorite"){run{try await onMetadata(note,nil,!note.favorite,nil,nil)}}
                    Button("Archive"){run{try await onMetadata(note,nil,nil,true,nil)}}
                    Button("Delete",role:.destructive){pendingDeleteNote=note;shouldPopAfterDelete=false;sheet="deleteNote"}
                }label:{paperDots(p.text).frame(width:44,height:44).contentShape(Rectangle())}
                    .accessibilityLabel("Options for "+note.displayTitle)
            }.padding(.vertical,compact ? 10:14)
            Rectangle().fill(p.divider).frame(height:0.7).padding(.leading,70)
        }
    }

    // Paper organizer/reader pages. Each route owns an independent native
    // draft and its real notebook identities; no reference content is painted.
    private var paperOnlyDestination:Bool{
        switch destination{case .collections,.tagForm,.collectionForm,.moveNote,.attachments,.templates,.archive,.bin,.versions,.notifications,.settings,.appearance,.reminder,.allNotes,.create,.draftDesk:return true;default:return false}
    }
    private var paperOrganizingDestination:Bool{
        switch destination{case .tags,.collections,.tagForm,.collectionForm,.collection,.favorites,.detail,.moveNote,.attachments,.templates,.archive,.bin,.versions,.notifications,.settings,.appearance,.reminder,.allNotes,.create,.draftDesk,.more:return true;default:return false}
    }
    @ViewBuilder private var paperOrganizingPage:some View{
        switch destination{
        case .tags:paperTagLibrary
        case .collections:paperCollectionsLibrary
        case .tagForm:paperTagForm
        case .collectionForm:paperCollectionForm
        case .collection(let id):paperCollectionDetail(id)
        case .favorites:paperFavoritesPage
        case .detail(let id):paperNoteReader(id)
        case .moveNote(let id):paperMovePage(id)
        case .attachments:paperAttachmentLibrary
        case .templates:PaperTemplateShelf(store:PaperTemplateStore(url:book.store.url.deletingLastPathComponent().appendingPathComponent("paper-templates-v1.json"),builtIns:paperAdditionalTemplates+noteTemplates),close:onBack,onChoose:{template,_ in onUsePaperTemplate(template)})
        case .archive:paperArchivePage
        case .bin:paperBinPage
        case .versions(let id):paperVersionHistory(id)
        case .notifications:paperNotificationsPage
        case .settings:paperSettingsPage
        case .appearance:paperAppearancePage
        case .reminder(let id):paperReminderPage(id)
        case .allNotes:paperAllNotesPage
        case .create:paperCreatePage
        case .draftDesk:PaperDraftDeskPage(notebook:book.store,close:onBack,openNote:onRead,openFolder:onOpenFolder,openReminders:{onNavigate(.notifications)},newNote:{onNew(nil)},newCheck:onCreateChecklist,newDrawing:onCreateDrawing)
        case .more:paperMorePage
        default:EmptyView()
        }
    }
    private var paperClock:Date{
        #if DEBUG
        if PaperBatchDFixture.requested{return PaperBatchDFixture.now}
        if PaperBatchCFixture.requested{return PaperBatchCFixture.now}
        if PaperBatchBFixture.requested{return PaperBatchBFixture.now}
        if PaperBatchAFixture.requested{return PaperBatchAFixture.now}
        if PaperPhase1Fixture.requested{return PaperPhase1Fixture.now}
        #endif
        return Date()
    }
    private var paperActiveNotes:[Note]{book.notes.filter{!$0.archived}}
    private var paperTagColours:[Int]{[0xfc8a98,0xee9c60,0xedbd39,0x6bc49a,0x4caabd,0x6799e7,0x9360ed,0xce79c6]}
    private var paperColourNames:[String]{["Rose","Peach","Gold","Mint","Teal","Blue","Violet","Lilac"]}
    private func paperOrganized<T:View, H:View,F:View>(@ViewBuilder header:()->H,@ViewBuilder content:()->T,@ViewBuilder footer:()->F)->some View{
        VStack(spacing:0){
            header()
            ScrollView{
                VStack(alignment:.leading,spacing:0){content()}
                    .padding(.horizontal,22).padding(.bottom,12).frame(maxWidth:540)
                    .frame(maxWidth:.infinity,alignment:.top)
            }.scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively)
            footer()
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
            .background(paperPalette.background.ignoresSafeArea()).foregroundStyle(paperPalette.text)
            .buttonStyle(.plain).accessibilityElement(children:.contain).accessibilityIdentifier(pageIdentifier)
    }
    private func paperOrganizingRail(_ selected:String)->some View{
        PaperNavigationRail(p:paperPalette,selected:selected,createPage:{onNavigate(.create)},notes:{onRoot("notes")},folders:{onRoot("folders")},
            tags:{onRoot("tags")},more:{onRoot("more")},newNote:{onNew(nil)},
            checklist:onCreateChecklist,scan:onCreateScan,draw:onCreateDrawing)
    }
    private func paperPageButton(_ title:String,icon:String,id:String,enabled:Bool=true,action:@escaping()->Void)->some View{
        Button(action:action){
            HStack(spacing:10){
                if !icon.isEmpty{GrapseePaperIcon(name:icon,size:19,color:paperPalette.onPrimary)}
                PaperCopy(value:title,size:15,bold:true,color:paperPalette.onPrimary)
            }.padding(.horizontal,12).frame(maxWidth:.infinity,minHeight:49)
                .background(paperPalette.primaryFill.opacity(enabled ? 1:0.42),in:RoundedRectangle(cornerRadius:15))
                .contentShape(Rectangle())
        }.disabled(!enabled).accessibilityIdentifier(id)
            .padding(.horizontal,22).padding(.top,6).padding(.bottom,5)
    }
    private func paperIconButton(_ icon:String,label:String,id:String,color:Color?=nil,action:@escaping()->Void)->some View{
        Button(action:action){
            GrapseePaperIcon(name:icon,size:20,color:color ?? paperPalette.text).frame(width:44,height:44).contentShape(Rectangle())
        }.accessibilityLabel(label).accessibilityIdentifier(id)
    }
    private func paperPageHeading(_ title:String,icon:String?=nil,actionIcon:String?=nil,actionLabel:String="",id:String="",action:(()->Void)?=nil)->some View{
        HStack(spacing:8){
            if let icon{GrapseePaperIcon(name:icon,size:20,color:paperPalette.action)}
            PaperCopy(value:title,size:18,bold:true,color:paperPalette.text).accessibilityAddTraits(.isHeader)
            Spacer()
            if let actionIcon,let action{paperIconButton(actionIcon,label:actionLabel,id:id,color:paperPalette.action,action:action)}
        }.frame(minHeight:44)
    }
    private func paperOrganizingRule()->some View{Rectangle().fill(paperPalette.divider).frame(height:0.7)}
    private func paperTagCount(_ tag:NoteTag)->Int{paperActiveNotes.reduce(0){$0+($1.tags.contains(tag.id) ? 1:0)}}
    private func paperLibraryHero(_ title:String,subtitle:String,asset:String)->some View{
        HStack(alignment:.center,spacing:8){
            VStack(alignment:.leading,spacing:7){
                PaperCopy(value:subtitle,size:12.8,color:paperPalette.secondary)
                PaperCopy(value:title,size:29,bold:true,color:paperPalette.text)
            }.frame(maxWidth:.infinity,alignment:.leading)
            PaperIllustration(name:asset).frame(width:107,height:88)
        }.padding(.vertical,8)
    }
    private var paperTagLibrary:some View{
        let tags=book.tags.enumerated().sorted{a,b in
            a.element.pinned == b.element.pinned ? a.offset<b.offset:a.element.pinned
        }.map(\.element)
        return GeometryReader{viewport in
            // Preserve the real row targets in a shorter ordinary safe viewport.
            let compact=viewport.size.height<790 && !ampleText
            paperOrganized(header:{PaperBrand(title:"Grapsee Tags",p:paperPalette,dark:dark,search:{onNavigate(.search)},notifications:{onNavigate(.notifications)})},content:{
                paperLibraryHero("My tags",subtitle:"\(tags.count) tags · \(book.collections.count) collections",asset:"paper_k2")
                paperPageHeading("Tags",icon:"Tag",actionIcon:"Plus",actionLabel:"Create tag",id:"paper-tags-create",action:{onNavigate(.tagForm(nil))}).padding(.top,compact ? 14:22)
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:10),count:ampleText ? 1:2),spacing:8){
                    ForEach(tags){tag in paperTagCard(tag)}
                }
                if tags.isEmpty{PaperCopy(value:"No tags yet",size:14,color:paperPalette.secondary).padding(.vertical,12)}
                paperPageHeading("Smart collections",icon:"Layers",actionIcon:"Plus",actionLabel:"Create collection",id:"paper-collection-create",action:{onNavigate(.collectionForm(nil))}).padding(.top,compact ? 26:32)
                ForEach(book.collections){collection in paperCollectionLibraryRow(collection,previews:false)}
                if book.collections.isEmpty{PaperCopy(value:"Create a collection to group matching notes automatically.",size:13,color:paperPalette.secondary).padding(.vertical,10)}
                Button{onNavigate(.collections)}label:{
                    HStack{PaperCopy(value:"All collections",size:14,bold:true,color:paperPalette.action);Spacer();GrapseePaperIcon(name:"ChevronRight",size:18,color:paperPalette.action)}
                        .frame(minHeight:44).contentShape(Rectangle())
                }.accessibilityIdentifier("paper-collections-open")
                paperPageHeading("Library collections",icon:"BookOpen")
                ForEach(NoteCollection.builtins){collection in paperCollectionLibraryRow(collection,previews:false)}
            },footer:{paperOrganizingRail("Tags")})
        }
    }
    private func paperTagCard(_ tag:NoteTag)->some View{
        Button{onNavigate(.collection("tag:"+tag.id))}label:{
            HStack(spacing:7){
                GrapseePaperIcon(name:"Hash",size:16,color:rgb(paperTagColours[min(max(tag.color,0),7)]))
                PaperCopy(value:tag.name,size:14,bold:true,color:paperPalette.text).lineLimit(2)
                if tag.pinned{GrapseePaperIcon(name:"Pin",size:13,color:paperPalette.action)}
                Spacer(minLength:1)
                PaperCopy(value:String(paperTagCount(tag)),size:12,color:paperPalette.secondary)
            }.padding(.horizontal,11).frame(maxWidth:.infinity,minHeight:44)
                .background(paperPalette.fill,in:RoundedRectangle(cornerRadius:12)).contentShape(Rectangle())
        }.accessibilityIdentifier("paper-tag-"+tag.id).contextMenu{
            Button("Edit tag"){onNavigate(.tagForm(tag.id))}
            Button("Delete tag",role:.destructive){pendingDeleteTag=tag;showDeleteTag=true}
        }
    }
    private func paperCollectionIcon(_ collection:NoteCollection)->String{
        if collection.id=="today" || collection.id=="recent"{return "CalendarDays"}
        if collection.id=="favorites"{return "Star"}
        if collection.id=="archived"{return "Archive"}
        if (collection.paperRules ?? []).contains(where:{paperRuleIcon($0)=="ListChecks"}){return "ListChecks"}
        if collection.requireAttachment || (collection.paperRules ?? []).contains(where:{paperRuleIcon($0)=="Paperclip"}){return "Paperclip"}
        if (collection.paperRules ?? []).contains(where:{paperRuleIcon($0)=="CalendarDays"}){return "CalendarDays"}
        return "Layers"
    }
    private func paperCollectionBadge(_ icon:String,size:CGFloat)->some View{
        GrapseePaperIcon(name:icon,size:size*0.50,color:paperPalette.action)
            .frame(width:size,height:size).background(paperPalette.tint,in:RoundedRectangle(cornerRadius:size*0.30))
    }
    private func paperCollectionSummary(_ collection:NoteCollection)->String{
        let rules=collection.paperRules ?? []
        if !rules.isEmpty{
            let relevant=rules.filter{$0 != .location(.active)}
            return (relevant.isEmpty ? rules:relevant).map{paperRuleValue($0)}.joined(separator:collection.matchAll ? " · ":" or ")
        }
        if !collection.description.isEmpty{return collection.description}
        return matchingRules(collection.id,collection)
    }
    private func paperMatchingCollection(_ id:String)->[Note]{book.collectionNotes(id:id,now:paperClock)}
    private func paperCollectionLibraryRow(_ collection:NoteCollection,previews:Bool)->some View{
        let matching=paperMatchingCollection(collection.id)
        return Button{onNavigate(.collection(collection.id))}label:{
            VStack(alignment:.leading,spacing:12){
                HStack(spacing:14){
                    paperCollectionBadge(paperCollectionIcon(collection),size:43)
                    VStack(alignment:.leading,spacing:3){
                        PaperCopy(value:collection.name,size:15,bold:true,color:paperPalette.text)
                        PaperCopy(value:paperCollectionSummary(collection),size:12,color:paperPalette.secondary).lineLimit(2)
                    }.frame(maxWidth:.infinity,alignment:.leading)
                    PaperCopy(value:"\(matching.count) notes",size:12,color:paperPalette.secondary)
                    GrapseePaperIcon(name:"ChevronRight",size:16,color:paperPalette.secondary)
                }.frame(minHeight:44)
                if previews && !matching.isEmpty{
                    HStack(spacing:8){
                        ForEach(Array(matching.prefix(4))){note in paperThumbnail(note,width:56,height:46)}
                    }.padding(.leading,57)
                }
            }.frame(maxWidth:.infinity,minHeight:previews ? 114:75,alignment:.leading).contentShape(Rectangle())
        }.accessibilityIdentifier("paper-collection-"+collection.id)
    }
    private var paperCollectionsLibrary:some View{
        let collections=book.allCollections.filter{query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || paperContains($0.name+" "+paperCollectionSummary($0),query)}
        return paperOrganized(header:{
            HStack{
                paperIconButton("ChevronLeft",label:"Back",id:"paper-page-back",action:onBack)
                Spacer()
                PaperCopy(value:"Collections",size:17.2,bold:true,color:paperPalette.text).accessibilityAddTraits(.isHeader)
                Spacer()
                paperIconButton("Plus",label:"Create smart collection",id:"paper-collection-create",color:paperPalette.action){onNavigate(.collectionForm(nil))}
            }.padding(.horizontal,8)
        },content:{
            paperLibraryHero("Collections",subtitle:"\(book.allCollections.count) collections",asset:"paper_k2").padding(.top,6)
            paperOrganizerField("Search collections",glyph:"Search",value:$query,id:"paper-collections-query",clear:true).padding(.top,15)
            paperPageHeading("Smart collections",icon:"Layers").padding(.top,34)
            LazyVStack(spacing:10){ForEach(collections){paperCollectionLibraryRow($0,previews:true)}}
            if collections.isEmpty{PaperCopy(value:"No matching collections",size:15,color:paperPalette.secondary).padding(.vertical,16)}
        },footer:{paperOrganizingRail("Tags")})
    }
    private func paperContains(_ content:String,_ query:String)->Bool{
        let normalized=query.trimmingCharacters(in:.whitespacesAndNewlines).lowercased().precomposedStringWithCanonicalMapping
        return normalized.isEmpty || Data(content.lowercased().precomposedStringWithCanonicalMapping.utf8).range(of:Data(normalized.utf8)) != nil
    }
    private func dismissPaperOrganizerInput(){
        // Commit the actual native marked text before the model uses a name.
        UIApplication.shared.sendAction(#selector(NotesWritingField.commitGrapseeWriting),to:nil,from:nil,for:nil)
        paperOrganizerFocus=nil;paperOrganizerNativeFocus=nil
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),to:nil,from:nil,for:nil)
    }
    private func withCommittedPaperOrganizerInput(owner:UUID,_ action:@escaping()->Void){
        guard pageActive,paperOrganizerFormOwner==owner,!pageMutationBusy,!paperOrganizerCommitPending else{return}
        let token=UUID()
        paperOrganizerCommitToken=token;dismissPaperOrganizerInput()
        DispatchQueue.main.async{
            guard paperOrganizerFormOwner==owner,paperOrganizerCommitToken==token else{return}
            paperOrganizerCommitToken=nil
            guard pageActive,!pageMutationBusy else{return}
            action()
        }
    }
    private func paperOrganizerField(_ placeholder:String,glyph:String,value:Binding<String>,id:String,clear:Bool)->some View{
        HStack(spacing:9){
            GrapseePaperIcon(name:glyph,size:18,color:paperPalette.secondary)
            let nameField=id=="paper-tag-name" || id=="paper-collection-name"
            let provenSearchField=id=="paper-attachments-search" || id=="paper-archive-search"
            if nameField || provenSearchField{
                // A SwiftUI outer 44pt frame still exposes the intrinsic 20pt
                // native text hit. Reuse the actual full-height text control.
                let focused=Binding(get:{paperOrganizerNativeFocus==id},set:{active in
                    if active{paperOrganizerNativeFocus=id}
                    else if paperOrganizerNativeFocus==id{paperOrganizerNativeFocus=nil}
                })
                NotesSingleLineField(text:value,focused:focused,placeholder:placeholder,font:GrapseePaperTypography.uiFont(14*typeMultiplier),
                    ink:UIColor(paperPalette.text),placeholderInk:UIColor(paperPalette.secondary),caretInk:UIColor(paperPalette.action),
                    identifier:id,label:placeholder,returnKey:provenSearchField ? .search:.done,animatesCaret:false,acceptsInput:!pageMutationBusy && !paperOrganizerCommitPending,
                    onSubmit:dismissPaperOrganizerInput)
                    .frame(minHeight:44)
            }else{
                TextField(placeholder,text:value).font(GrapseePaperTypography.font(14)).foregroundStyle(paperPalette.text)
                    .focused($paperOrganizerFocus,equals:id)
                    .submitLabel(id.contains("query") || id.contains("search") ? .search:.done)
                    .onSubmit{paperOrganizerFocus=nil}
                    .frame(minHeight:44).accessibilityIdentifier(id)
            }
            if clear && !value.wrappedValue.isEmpty{
                paperIconButton("CircleX",label:"Clear "+placeholder,id:id+"-clear",color:paperPalette.secondary){value.wrappedValue=""}
            }
        }.padding(.leading,12).padding(.trailing,clear ? 0:12).background(paperPalette.fill,in:RoundedRectangle(cornerRadius:14))
    }
    private func paperThumbnail(_ note:Note,width:CGFloat,height:CGFloat)->some View{
        PaperNoteArtwork(note:note,dark:dark).frame(width:width,height:height)
            .clipped().clipShape(RoundedRectangle(cornerRadius:9))
    }
    private func initializePaperForm(){
        guard !paperFormReady else{return}
        switch destination{
        case .tagForm(let id):
            let tag=book.tags.first{$0.id==id}
            paperTagExpected=tag;paperTagName=tag?.name ?? "";paperTagColor=tag?.color ?? 6;paperTagPinned=tag?.pinned ?? false
            if let tag{paperTagOriginal=Set(book.notes.filter{$0.tags.contains(tag.id)}.map(\.id));paperTagSelected=paperTagOriginal}
        case .collectionForm(let id):
            let collection=book.collections.first{$0.id==id}
            paperCollectionExpected=collection;paperCollectionName=collection?.name ?? ""
            paperCollectionMatchAll=collection?.matchAll ?? true
            paperCollectionRules=collection.map{paperEditableRules($0)} ?? []
            paperCollectionOriginalRules=paperCollectionRules;paperCollectionOriginalAll=paperCollectionMatchAll
        case .moveNote(let id):
            paperMoveExpected=book.notes.first{$0.id==id};paperMoveFolder=paperMoveExpected?.folderId
        case .versions(let id):
            paperSelectedRevision=book.revisions.filter{$0.noteId==id}.max(by:{$0.capturedAt<$1.capturedAt})?.id
        case .allNotes,.archive,.collection:
            grid=paperDefaultGrid
        default:break
        }
        paperFormReady=true
    }
    private func paperNameKey(_ name:String)->String{name.trimmingCharacters(in:.whitespacesAndNewlines).lowercased().precomposedStringWithCanonicalMapping}
    private var paperTagForm:some View{
        let formOwner=paperOrganizerFormOwner
        let existing=paperTagExpected
        let key=paperNameKey(paperTagName)
        let duplicate=book.tags.contains{$0.id != existing?.id && paperNameKey($0.name)==key}
        let valid = !key.isEmpty && paperTagName.trimmingCharacters(in:.whitespacesAndNewlines).utf16.count<=120 && !duplicate
        return paperOrganized(header:{paperHeader(existing==nil ? "Create tag":"Edit tag",back:onBack)},content:{
            VStack(spacing:16){
                PaperIllustration(name:"paper_k2").frame(width:126,height:98)
                HStack(spacing:2){PaperCopy(value:"#"+(paperTagName.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? "tag":paperTagName),size:16,bold:true,color:paperPalette.action)}
                    .padding(.horizontal,15).frame(minHeight:37).background(paperPalette.tint,in:RoundedRectangle(cornerRadius:12))
            }.frame(maxWidth:.infinity).padding(.top,27)
            paperPageHeading("Tag name").padding(.top,34)
            paperOrganizerField("Tag name",glyph:"Hash",value:$paperTagName,id:"paper-tag-name",clear:true).padding(.top,5)
            if duplicate{
                PaperCopy(value:"A tag with that name already exists. Choose a different name.",size:12,color:paperPalette.destructive)
                    .accessibilityIdentifier("paper-tag-name-error").padding(.top,5)
            }else if paperTagName.trimmingCharacters(in:.whitespacesAndNewlines).utf16.count>120{
                PaperCopy(value:"Use a name of at most 120 characters.",size:12,color:paperPalette.destructive).accessibilityIdentifier("paper-tag-name-error")
            }
            paperPageHeading("Colour").padding(.top,29)
            if ampleText{
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(minimum:44),spacing:0),count:4),spacing:8){
                    ForEach(0..<8,id:\.self){index in paperColourChoice(index)}
                }.padding(.top,8)
            }else{
                // The ordinary reference has eight visible swatches. Extend
                // this one band within the physical safe width. If all eight
                // genuine 44-point targets cannot fit, use four columns.
                ViewThatFits(in:.horizontal){
                    HStack(spacing:1){ForEach(0..<8,id:\.self){index in paperColourChoice(index).frame(width:44)}}
                        .fixedSize(horizontal:true,vertical:false)
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible(minimum:44),spacing:0),count:4),spacing:8){
                        ForEach(0..<8,id:\.self){index in paperColourChoice(index)}
                    }
                }.padding(.horizontal,-8).padding(.top,8)
            }
            Button{dismissPaperOrganizerInput();paperTagPickerQuery="";paperTagCandidate=paperTagSelected;paperTagPicker=true}label:{
                HStack(spacing:12){
                    GrapseePaperIcon(name:"FilePlus2",size:20,color:paperPalette.text)
                    PaperCopy(value:"Add to notes",size:14.8,color:paperPalette.text)
                    Spacer()
                    PaperCopy(value:paperTagSelected.isEmpty ? "Choose notes":"\(paperTagSelected.count) selected",size:13,color:paperPalette.secondary)
                    GrapseePaperIcon(name:"ChevronRight",size:16,color:paperPalette.secondary)
                }.frame(minHeight:44).contentShape(Rectangle())
            }.accessibilityIdentifier("paper-tag-assign").padding(.top,35)
            paperOrganizingRule()
            paperAppearanceToggle("Pin tag",icon:"Pin",id:"paper-tag-pin",value:$paperTagPinned,rowSpacing:12).padding(.top,9)
        },footer:{
            paperPageButton(existing==nil ? "Create tag":"Save tag",icon:existing==nil ? "Plus":"Check",id:"paper-tag-save",enabled:valid && !paperOrganizerCommitPending){
                withCommittedPaperOrganizerInput(owner:formOwner){
                    let name=paperTagName,color=paperTagColor,pinned=paperTagPinned,selected=paperTagSelected,original=paperTagOriginal
                    let normalized=paperNameKey(name)
                    guard !normalized.isEmpty,name.trimmingCharacters(in:.whitespacesAndNewlines).utf16.count<=120,
                          !book.tags.contains(where:{$0.id != existing?.id && paperNameKey($0.name)==normalized}) else{return}
                    run("Saving tag…",{try await onSavePaperTag(existing,name,color,pinned,selected,original)},onSuccess:onBack)
                }
            }
        })
    }
    private func paperColourChoice(_ index:Int)->some View{
        Button{paperTagColor=index}label:{
            ZStack{
                Circle().fill(rgb(paperTagColours[index])).frame(width:30,height:30)
                if index==paperTagColor{
                    Circle().strokeBorder(paperPalette.action,lineWidth:1).frame(width:37,height:37)
                    GrapseePaperIcon(name:"Check",size:16.5,color:.white)
                }
            }.frame(maxWidth:.infinity,minHeight:44).contentShape(Rectangle())
        }.accessibilityLabel(paperColourNames[index]).accessibilityIdentifier("paper-tag-colour-"+String(index)).accessibilityAddTraits(index==paperTagColor ? .isSelected:[])
    }
    private var paperTagPickerSheet:some View{
        VStack(spacing:0){
            paperHeader("Choose notes",back:{paperTagPicker=false},trailing:"Done",action:{paperTagSelected=paperTagCandidate;paperTagPicker=false})
            paperOrganizerField("Find notes",glyph:"Search",value:$paperTagPickerQuery,id:"paper-tag-assign-search",clear:true).padding(.horizontal,22)
            ScrollView{
                LazyVStack(spacing:0){
                    ForEach(book.notes.filter{paperContains($0.displayTitle,paperTagPickerQuery)}){note in
                        Button{
                            if paperTagCandidate.contains(note.id){paperTagCandidate.remove(note.id)}
                            else{paperTagCandidate.insert(note.id)}
                        }label:{
                            HStack(spacing:12){
                                paperThumbnail(note,width:45,height:40)
                                PaperCopy(value:note.displayTitle,size:15,bold:true,color:paperPalette.text)
                                Spacer()
                                GrapseePaperIcon(name:paperTagCandidate.contains(note.id) ? "Check":"Circle",size:20,color:paperPalette.action)
                            }.frame(minHeight:54).contentShape(Rectangle())
                        }.accessibilityIdentifier("paper-tag-assign-"+note.id.uuidString)
                            .accessibilityAddTraits(paperTagCandidate.contains(note.id) ? .isSelected:[])
                    }
                }.padding(22)
            }
        }.background(paperPalette.background.ignoresSafeArea()).buttonStyle(.plain)
    }

    private enum PaperRuleKind:String,CaseIterable{
        case checklist="Checklist",location="Location",tag="Tag",attachment="Attachment",edited="Last edited"
    }
    private func paperRuleKind(_ rule:PaperCollectionRule)->PaperRuleKind{
        switch rule{
        case .checklist:return .checklist
        case .location:return .location
        case .tag:return .tag
        case .attachment:return .attachment
        case .editedWithinDays:return .edited
        }
    }
    private func paperRuleIcon(_ rule:PaperCollectionRule)->String{
        switch paperRuleKind(rule){case .checklist:return "ListChecks";case .location:return "Folder";case .tag:return "Tag";case .attachment:return "Paperclip";case .edited:return "CalendarDays"}
    }
    private func paperRuleValue(_ rule:PaperCollectionRule)->String{
        switch rule{
        case .checklist(let value):
            switch value{case .open:return "Has open items";case .complete:return "All items complete";case .any:return "Has checklist"}
        case .location(let whereTo):
            switch whereTo{
            case .active:return "All active notes"
            case .all:return "All notes"
            case .archived:return "Archived notes"
            case .unfiled:return "Unfiled notes"
            case .folder(let id):return book.folders.first{$0.id==id}?.name ?? "Unavailable folder"
            }
        case .tag(let id):return book.tags.first{$0.id==id}?.name ?? "Unavailable tag"
        case .attachment(let present):return present ? "Has an attachment":"No attachments"
        case .editedWithinDays(let days):return "Edited in last \(days) days"
        }
    }
    private func paperEditableRules(_ collection:NoteCollection)->[PaperCollectionRule]{
        if let rules=collection.paperRules{return rules}
        var result=collection.tagIDs.map{PaperCollectionRule.tag($0)}
        if collection.requireAttachment{result.append(.attachment(true))}
        return result
    }
    private func paperRuleDefault(_ kind:PaperRuleKind)->PaperCollectionRule?{
        switch kind{
        case .checklist:return .checklist(.open)
        case .location:return .location(.active)
        case .tag:return book.tags.first.map{.tag($0.id)}
        case .attachment:return .attachment(true)
        case .edited:return .editedWithinDays(7)
        }
    }
    private var paperCollectionRulesChanged:Bool{paperCollectionRules != paperCollectionOriginalRules || paperCollectionMatchAll != paperCollectionOriginalAll}
    private var paperCollectionMatches:[Note]{
        if let expected=paperCollectionExpected,expected.paperRules==nil && !paperCollectionRulesChanged{
            return book.collectionNotes(id:expected.id,now:paperClock)
        }
        return paperCollectionPreview(book.notes,rules:paperCollectionRules,matchAll:paperCollectionMatchAll,now:paperClock)
    }
    private var paperCollectionForm:some View{
        let formOwner=paperOrganizerFormOwner
        let existing=paperCollectionExpected
        let title=paperCollectionName.trimmingCharacters(in:.whitespacesAndNewlines)
        let duplicate=book.allCollections.contains{$0.id != existing?.id && paperNameKey($0.name)==paperNameKey(title)}
        let valid = !title.isEmpty && title.utf16.count<=120 && !duplicate
        return paperOrganized(header:{paperHeader("Smart collection",back:onBack)},content:{
            VStack(spacing:12){
                paperCollectionBadge(paperCollectionRules.first.map(paperRuleIcon) ?? "Layers",size:66)
                PaperCopy(value:title.isEmpty ? "New collection":title,size:23,bold:true,color:paperPalette.text)
            }.frame(maxWidth:.infinity).padding(.top,23)
            paperPageHeading("Collection name").padding(.top,19)
            paperOrganizerField("Collection name",glyph:"Layers",value:$paperCollectionName,id:"paper-collection-name",clear:true)
            if duplicate{
                PaperCopy(value:"A collection with that name already exists. Choose a different name.",size:12,color:paperPalette.destructive)
                    .accessibilityIdentifier("paper-collection-name-error").padding(.top,5)
            }else if title.utf16.count>120{
                PaperCopy(value:"Use a name of at most 120 characters.",size:12,color:paperPalette.destructive).accessibilityIdentifier("paper-collection-name-error")
            }
            paperPageHeading("Match notes").padding(.top,25)
            paperMatchSegment.padding(.top,3)
            if let existing,existing.paperRules==nil && existing.requireAttachment && !existing.matchAll && !existing.tagIDs.isEmpty{
                PaperCopy(value:paperCollectionRulesChanged ? "Saving these edited rules will use the selected All/Any logic. Review matching notes below.":"The existing collection requires an attachment and any selected tag. Its logic remains unchanged until you edit rules.",size:12,color:paperPalette.secondary).padding(.top,8)
            }
            LazyVStack(spacing:12){
                ForEach(paperCollectionRules.indices,id:\.self){index in paperRuleRow(index)}
            }.padding(.top,15)
            Menu{
                ForEach(PaperRuleKind.allCases,id:\.self){kind in
                    Button(kind.rawValue){
                        dismissPaperOrganizerInput();if let rule=paperRuleDefault(kind),paperCollectionRules.count<24{paperCollectionRules.append(rule)}
                    }.disabled(paperRuleDefault(kind)==nil)
                        .accessibilityIdentifier("paper-rule-add-"+kind.rawValue.lowercased())
                }
            }label:{
                HStack(spacing:10){
                    GrapseePaperIcon(name:"Plus",size:18,color:paperPalette.action)
                    PaperCopy(value:"Add rule",size:14.5,bold:true,color:paperPalette.action)
                    Spacer()
                }.frame(minHeight:44).contentShape(Rectangle())
            }.accessibilityIdentifier("paper-rule-add").padding(.top,13).disabled(paperCollectionRules.count>=24)
            if paperCollectionRules.isEmpty{
                PaperCopy(value:"Add a rule to choose matching notes.",size:13,color:paperPalette.secondary)
            }
            paperOrganizingRule().padding(.top,19)
            paperMatchPreview.padding(.top,12)
            if let existing{
                Button(role:.destructive){pendingDeleteCollection=existing;showDeleteCollection=true}label:{
                    HStack{GrapseePaperIcon(name:"Trash2",size:17,color:paperPalette.destructive);PaperCopy(value:"Delete collection",size:14,bold:true,color:paperPalette.destructive)}
                        .frame(minHeight:44).contentShape(Rectangle())
                }.accessibilityIdentifier("paper-collection-delete")
            }
        },footer:{
            paperPageButton(existing==nil ? "Create collection":"Save collection",icon:"",id:"paper-collection-save",enabled:valid && !paperOrganizerCommitPending){
                withCommittedPaperOrganizerInput(owner:formOwner){
                    let title=paperCollectionName.trimmingCharacters(in:.whitespacesAndNewlines)
                    guard !title.isEmpty,title.utf16.count<=120,
                          !book.allCollections.contains(where:{$0.id != existing?.id && paperNameKey($0.name)==paperNameKey(title)}) else{return}
                    let rules:[PaperCollectionRule]? = existing?.paperRules==nil && existing != nil && !paperCollectionRulesChanged ? nil:paperCollectionRules
                    let all=paperCollectionMatchAll
                    run("Saving collection…",{try await onSavePaperCollection(existing,title,all,rules)},onSuccess:onBack)
                }
            }
        })
    }
    private var paperMatchSegment:some View{
        HStack(spacing:3){
            ForEach([true,false],id:\.self){all in
                Button{paperCollectionMatchAll=all}label:{
                    PaperCopy(value:all ? "All rules":"Any rule",size:13.5,bold:all==paperCollectionMatchAll,color:paperPalette.text)
                        .frame(maxWidth:.infinity,minHeight:44)
                        .background(all==paperCollectionMatchAll ? paperPalette.selectedSegment:.clear,in:RoundedRectangle(cornerRadius:10))
                        .contentShape(Rectangle())
                }.accessibilityIdentifier(all ? "paper-rule-all":"paper-rule-any").accessibilityAddTraits(all==paperCollectionMatchAll ? .isSelected:[])
            }
        }.padding(3).background(paperPalette.fill,in:RoundedRectangle(cornerRadius:13))
    }
    private func paperRuleChoices(_ rule:PaperCollectionRule)->[PaperCollectionRule]{
        switch paperRuleKind(rule){
        case .checklist:return [.checklist(.open),.checklist(.complete),.checklist(.any)]
        case .location:return [.location(.active),.location(.all),.location(.archived),.location(.unfiled)]+book.folders.map{.location(.folder($0.id))}
        case .tag:return book.tags.map{.tag($0.id)}
        case .attachment:return [.attachment(true),.attachment(false)]
        case .edited:return [1,7,14,30,90].map{.editedWithinDays($0)}
        }
    }
    private func paperRuleRow(_ index:Int)->some View{
        let rule=paperCollectionRules[index]
        return HStack(spacing:8){
            GrapseePaperIcon(name:paperRuleIcon(rule),size:18,color:paperPalette.action)
            PaperCopy(value:paperRuleKind(rule).rawValue,size:13.7,bold:true,color:paperPalette.text).layoutPriority(1)
            Spacer(minLength:0)
            Menu{
                ForEach(Array(paperRuleChoices(rule).enumerated()),id:\.offset){choice in
                    Button{if paperCollectionRules.indices.contains(index),paperCollectionRules[index]==rule{paperCollectionRules[index]=choice.element}}label:{
                        Label(paperRuleValue(choice.element),systemImage:choice.element==rule ? "checkmark":"circle")
                    }.accessibilityIdentifier("paper-rule-choice-\(index)-\(choice.offset)")
                }
            }label:{
                HStack(spacing:4){
                    PaperCopy(value:paperRuleValue(rule),size:13,color:paperPalette.secondary).lineLimit(2)
                    GrapseePaperIcon(name:"ChevronDown",size:13,color:paperPalette.secondary)
                }.frame(minWidth:44,minHeight:44).contentShape(Rectangle())
            }.accessibilityIdentifier("paper-rule-"+String(index)).accessibilityLabel(paperRuleKind(rule).rawValue).accessibilityValue(paperRuleValue(rule))
            paperIconButton("CircleMinus",label:"Remove "+paperRuleKind(rule).rawValue+" rule",id:"paper-rule-remove-"+String(index),color:paperPalette.secondary){
                if paperCollectionRules.indices.contains(index),paperCollectionRules[index]==rule{paperCollectionRules.remove(at:index)}
            }
        }.padding(.leading,12).frame(minHeight:54)
            .background(paperPalette.surface,in:RoundedRectangle(cornerRadius:14))
            .overlay(RoundedRectangle(cornerRadius:14).strokeBorder(paperPalette.divider,lineWidth:0.7))
    }
    private var paperMatchPreview:some View{
        let matches=paperCollectionMatches
        return Button{dismissPaperOrganizerInput();paperRulePreview=true}label:{
            HStack(spacing:8){
                ForEach(Array(matches.prefix(2))){note in paperThumbnail(note,width:37,height:35)}
                PaperCopy(value:"\(matches.count) matching notes",size:14,bold:true,color:paperPalette.text)
                Spacer()
                GrapseePaperIcon(name:"ChevronRight",size:18,color:paperPalette.secondary)
            }.frame(minHeight:44).contentShape(Rectangle())
        }.accessibilityIdentifier("paper-rule-preview")
    }
    private var paperCollectionPreviewSheet:some View{
        VStack(spacing:0){
            paperHeader("Matching notes",back:{paperRulePreview=false},trailing:"Done",action:{paperRulePreview=false})
            ScrollView{
                LazyVStack(spacing:0){
                    ForEach(paperCollectionMatches){note in
                        HStack(spacing:12){
                            paperThumbnail(note,width:55,height:44)
                            VStack(alignment:.leading,spacing:3){
                                PaperCopy(value:note.displayTitle,size:14.8,bold:true,color:paperPalette.text)
                                PaperCopy(value:paperNotebookDate(note.updatedAt),size:12.3,color:paperPalette.secondary)
                            }
                            Spacer()
                        }.frame(minHeight:54)
                        paperOrganizingRule()
                    }
                    if paperCollectionMatches.isEmpty{PaperCopy(value:"No matching notes",size:15,color:paperPalette.secondary).padding(22)}
                }.padding(.horizontal,22)
            }
        }.background(paperPalette.background.ignoresSafeArea())
    }
    private func paperOrdered(_ notes:[Note],archiveDates:Bool=false)->[Note]{
        if archiveDates && order != 1{
            return notes.sorted{a,b in
                switch (a.archivedAt,b.archivedAt){
                case (.some(let left),.some(let right)):
                    if left != right{return order==2 ? left<right:left>right}
                case (.some,_):return true
                case (_,.some):return false
                case (nil,nil):break
                }
                // Older notebooks need not contain archive dates. Keep unknown
                // dates last in either direction; never infer them from editing.
                return a.id.uuidString<b.id.uuidString
            }
        }
        switch order{
        case 1:return notes.sorted{a,b in
            let result=a.displayTitle.localizedCaseInsensitiveCompare(b.displayTitle)
            return result == .orderedSame ? a.id.uuidString<b.id.uuidString:result == .orderedAscending
        }
        case 2:return notes.sorted{$0.updatedAt==$1.updatedAt ? $0.id.uuidString<$1.id.uuidString:$0.updatedAt<$1.updatedAt}
        default:return notes.sorted{$0.updatedAt==$1.updatedAt ? $0.id.uuidString<$1.id.uuidString:$0.updatedAt>$1.updatedAt}
        }
    }
    private func paperSortBar(archiveDates:Bool=false)->some View{
        let dateLabel=archiveDates ? "Date archived":"Last edited"
        let selectedLabel=order==1 ? "Title A–Z":order==2 ? "Oldest first":dateLabel
        let renderedOwner=paperArchiveSortOwner
        return HStack(spacing:0){
            if archiveDates{
                Button{
                    guard pageActive,destination == .archive,paperArchiveSortOwner==nil else{return}
                    paperArchiveSortOwner=UUID();paperArchiveSortPresented=true
                }label:{paperOrganizeSortLabel(selectedLabel)}
                    .accessibilityIdentifier("paper-organize-sort").accessibilityValue(selectedLabel)
                    .popover(isPresented:Binding(get:{paperArchiveSortPresented && renderedOwner != nil && paperArchiveSortOwner==renderedOwner},set:{shown in
                        if !shown,let renderedOwner,paperArchiveSortOwner==renderedOwner{paperArchiveSortPresented=false;paperArchiveSortOwner=nil}
                    }),attachmentAnchor:.rect(.bounds),arrowEdge:.top){
                        if let owner=renderedOwner,paperArchiveSortOwner==owner{
                            if #available(iOS 16.4,*){paperArchiveSortChoices(owner:owner).presentationCompactAdaptation(.popover)}
                            else{paperArchiveSortChoices(owner:owner).presentationDetents([.medium])}
                        }
                    }
            }else{
                Menu{
                    Button(dateLabel){order=0}.accessibilityIdentifier("paper-organize-sort-edited")
                    Button("Title A–Z"){order=1}.accessibilityIdentifier("paper-organize-sort-title")
                    Button("Oldest first"){order=2}.accessibilityIdentifier("paper-organize-sort-oldest")
                }label:{paperOrganizeSortLabel(selectedLabel)}
                    .accessibilityIdentifier("paper-organize-sort").accessibilityValue(selectedLabel)
            }
            Spacer()
            paperIconButton("LayoutGrid",label:"Grid view",id:"paper-organize-grid",color:grid ? paperPalette.action:paperPalette.secondary){grid=true}
                .accessibilityAddTraits(grid ? .isSelected:[])
            paperIconButton("List",label:"List view",id:"paper-organize-list",color:grid ? paperPalette.secondary:paperPalette.action){grid=false}
                .accessibilityAddTraits(!grid ? .isSelected:[])
        }
    }
    private func paperOrganizeSortLabel(_ selectedLabel:String)->some View{
        HStack(spacing:5){
            GrapseePaperIcon(name:"ArrowDownWideNarrow",size:18,color:paperPalette.text)
            PaperCopy(value:selectedLabel,size:13,bold:true,color:paperPalette.text)
            GrapseePaperIcon(name:"ChevronDown",size:13,color:paperPalette.secondary)
        }.frame(minHeight:44).contentShape(Rectangle())
    }
    private func paperArchiveSortChoices(owner:UUID)->some View{
        VStack(spacing:0){
            paperArchiveSortChoice("Date archived",id:"paper-archive-sort-date",value:0,owner:owner)
            paperOrganizingRule()
            paperArchiveSortChoice("Title A–Z",id:"paper-organize-sort-title",value:1,owner:owner)
            paperOrganizingRule()
            paperArchiveSortChoice("Oldest first",id:"paper-organize-sort-oldest",value:2,owner:owner)
        }.padding(.horizontal,14).padding(.vertical,5).frame(minWidth:220)
            .foregroundStyle(paperPalette.text).background(paperPalette.surface).buttonStyle(.plain)
    }
    private func paperArchiveSortChoice(_ title:String,id:String,value:Int,owner:UUID)->some View{
        Button{
            guard pageActive,destination == .archive,paperArchiveSortPresented,paperArchiveSortOwner==owner else{return}
            order=value;paperArchiveSortPresented=false;paperArchiveSortOwner=nil
        }label:{
            HStack{
                PaperCopy(value:title,size:15,color:paperPalette.text)
                Spacer()
                if order==value{GrapseePaperIcon(name:"Check",size:17,color:paperPalette.action).accessibilityHidden(true)}
            }.frame(maxWidth:.infinity,minHeight:44).contentShape(Rectangle())
        }.accessibilityLabel(title).accessibilityIdentifier(id).accessibilityAddTraits(order==value ? .isSelected:[])
    }
    private func paperBookCard(_ note:Note)->some View{
        Button{onRead(note)}label:{
            VStack(alignment:.leading,spacing:6){
                GeometryReader{geo in
                    PaperNoteArtwork(note:note,dark:dark).frame(width:geo.size.width,height:geo.size.height)
                        .clipShape(RoundedRectangle(cornerRadius:11))
                }.aspectRatio(160.0/177.0,contentMode:.fit)
                PaperCopy(value:note.displayTitle,size:14.4,bold:true,color:paperPalette.text).lineLimit(2)
                PaperCopy(value:paperNotebookDate(note.updatedAt),size:11.7,color:paperPalette.secondary).lineLimit(1)
            }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
        }.accessibilityIdentifier("expanded-note-"+note.id.uuidString)
            .contextMenu{
                Button("Edit note"){onOpen(note)}
                Button(note.pinned ? "Unpin":"Pin"){run{try await onMetadata(note,!note.pinned,nil,nil,nil)}}
                Button(note.favorite ? "Remove favourite":"Favourite"){run{try await onMetadata(note,nil,!note.favorite,nil,nil)}}
            }
    }
    private func paperOrganizedNoteRow(_ note:Note,star:Bool=false,rowHeight:CGFloat=74)->some View{
        VStack(spacing:0){
            HStack(spacing:10){
                Button{onRead(note)}label:{
                    HStack(spacing:14){
                        paperThumbnail(note,width:55,height:44)
                        VStack(alignment:.leading,spacing:3){
                            PaperCopy(value:note.displayTitle,size:14.8,bold:true,color:paperPalette.text)
                            PaperCopy(value:paperNotebookDate(note.updatedAt),size:12.3,color:paperPalette.secondary)
                        }.frame(maxWidth:.infinity,alignment:.leading)
                    }.frame(maxWidth:.infinity,minHeight:44,alignment:.leading).contentShape(Rectangle())
                }.accessibilityIdentifier("expanded-note-"+note.id.uuidString)
                if star{
                    Button{run{try await onMetadata(note,nil,!note.favorite,nil,nil)}}label:{
                        GrapseePaperIcon(name:"Star",size:20,color:note.favorite ? paperPalette.amber:paperPalette.secondary,
                            fill:note.favorite ? paperPalette.amber:nil).frame(width:44,height:44).contentShape(Rectangle())
                    }.accessibilityLabel(note.favorite ? "Remove favourite":"Favourite")
                        .accessibilityIdentifier("paper-note-star-"+note.id.uuidString)
                        .accessibilityAddTraits(note.favorite ? .isSelected:[])
                }else{
                    Menu{
                        Button("Edit note"){onOpen(note)}
                        Button(note.pinned ? "Unpin":"Pin"){run{try await onMetadata(note,!note.pinned,nil,nil,nil)}}
                        Button(note.favorite ? "Remove favourite":"Favourite"){run{try await onMetadata(note,nil,!note.favorite,nil,nil)}}
                        Button("Move"){onNavigate(.moveNote(note.id))}
                        Button(note.archived ? "Restore note":"Archive"){run{try await onMetadata(note,nil,nil,!note.archived,nil)}}
                    }label:{paperDots(paperPalette.text).frame(width:44,height:44).contentShape(Rectangle())}
                        .accessibilityLabel("Options for "+note.displayTitle)
                }
            }.frame(minHeight:rowHeight)
            paperOrganizingRule().padding(.leading,69)
        }
    }
    private func paperTaskLines(_ note:Note)->[(line:Int,text:String,checked:Bool)]{
        guard note.kind == .checklist || note.richVersion != 1 else{return []}
        return note.body.components(separatedBy:"\n").enumerated().compactMap{index,line in
            guard let task=expandedTask(line) else{return nil}
            return (index,task.text,task.checked)
        }
    }
    private func paperCollectionTaskRow(_ note:Note,compact:Bool)->some View{
        let tasks=paperTaskLines(note)
        let done=tasks.filter(\.checked).count
        let first=tasks.first{!$0.checked}
        return VStack(alignment:.leading,spacing:4){
            HStack(alignment:.top,spacing:14){
                Button{onRead(note)}label:{
                    paperThumbnail(note,width:53,height:50)
                }.accessibilityLabel("Open "+note.displayTitle).accessibilityIdentifier("paper-collection-art-"+note.id.uuidString)
                VStack(alignment:.leading,spacing:compact ? 2:3){
                    Button{onRead(note)}label:{
                        PaperCopy(value:note.displayTitle,size:15,bold:true,color:paperPalette.text)
                            .frame(maxWidth:.infinity,minHeight:44,alignment:.leading).contentShape(Rectangle())
                    }.accessibilityIdentifier("expanded-note-"+note.id.uuidString)
                    if let first{
                        Button{run("Updating checklist…"){try await onToggleChecklist(note,first.line)}}label:{
                            HStack(alignment:.center,spacing:7){
                                RoundedRectangle(cornerRadius:4).strokeBorder(paperPalette.divider,lineWidth:1.2).frame(width:17,height:17)
                                PaperCopy(value:first.text,size:13.5,color:paperPalette.text)
                                Spacer(minLength:0)
                            }.frame(minHeight:44).contentShape(Rectangle())
                        }.accessibilityLabel("Complete "+first.text).accessibilityIdentifier("paper-collection-check-"+note.id.uuidString+"-"+String(first.line))
                    }
                    if !tasks.isEmpty{
                        HStack(spacing:10){
                            ProgressView(value:Double(done),total:Double(tasks.count)).tint(paperPalette.action)
                            PaperCopy(value:"\(done) of \(tasks.count)",size:11.6,color:paperPalette.secondary)
                        }.accessibilityLabel("Checklist progress").accessibilityValue("\(done) of \(tasks.count) complete")
                    }
                }
            }.padding(.vertical,compact ? 1:4)
            paperOrganizingRule().padding(.leading,67)
        }.frame(minHeight:compact ? 112:121)
    }
    private func paperCollectionDetail(_ id:String)->some View{
        GeometryReader{viewport in
            paperCollectionDetailContent(id,compact:viewport.size.height<790 && !ampleText && typeMultiplier<=1.2)
        }
    }
    private func paperCollectionDetailContent(_ id:String,compact:Bool)->some View{
        let tag=id.hasPrefix("tag:") ? book.tags.first{$0.id==String(id.dropFirst(4))}:nil
        let collection=book.allCollections.first{$0.id==id}
        let all=paperMatchingCollection(id)
        let visible=paperOrdered(all.filter{paperContains($0.displayTitle+" "+searchableNoteText($0),collectionFilterText)})
        let tasks=all.reduce(0){$0+paperTaskLines($1).filter{!$0.checked}.count}
        let tagRowHeight:CGFloat=tag != nil && compact ? 71:74
        return paperOrganized(header:{
            HStack(spacing:0){
                paperIconButton("ChevronLeft",label:"Back",id:"paper-page-back",action:onBack)
                Spacer()
                PaperCopy(value:tag != nil ? "Tag":"Smart collection",size:17.2,bold:true,color:paperPalette.text)
                Spacer()
                if let tag{paperIconButton("Pencil",label:"Edit tag",id:"paper-tag-edit"){onNavigate(.tagForm(tag.id))}}
                else{paperIconButton("Search",label:"Search collection",id:"paper-collection-filter"){collectionFilterVisible.toggle();if !collectionFilterVisible{collectionFilterText=""}}}
            }.padding(.horizontal,8)
        },content:{
            if let tag{
                HStack(alignment:.center){
                    VStack(alignment:.leading,spacing:9){
                        PaperCopy(value:"#"+tag.name,size:29,bold:true,color:paperPalette.text)
                        PaperCopy(value:"\(all.count) notes",size:13,color:paperPalette.secondary)
                    }.frame(maxWidth:.infinity,alignment:.leading)
                    PaperIllustration(name:"paper_k2").frame(width:100,height:84)
                }.padding(.top,21).padding(.bottom,17)
                paperOrganizingRule()
            }else if let collection{
                HStack(spacing:16){
                    paperCollectionBadge(paperCollectionIcon(collection),size:52)
                    VStack(alignment:.leading,spacing:7){
                        PaperCopy(value:collection.name,size:25,bold:true,color:paperPalette.text)
                        PaperCopy(value:"\(all.count) notes"+(tasks>0 ? " · \(tasks) tasks left":""),size:13,color:paperPalette.secondary)
                    }
                    Spacer()
                }.padding(.vertical,compact ? 21:25)
                HStack(spacing:8){
                    GrapseePaperIcon(name:"ListFilter",size:18,color:paperPalette.secondary)
                    PaperCopy(value:paperCollectionSummary(collection),size:13.5,color:paperPalette.secondary).lineLimit(2)
                    Spacer(minLength:2)
                    if book.collections.contains(where:{$0.id==id}){
                        Button{onNavigate(.collectionForm(id))}label:{
                            PaperCopy(value:"Edit rules",size:13,bold:true,color:paperPalette.action).frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                        }.accessibilityIdentifier("paper-collection-edit")
                    }
                }
                paperOrganizingRule().padding(.top,compact ? 8:10).padding(.bottom,compact ? 9:15)
            }
            paperSortBar()
            if collectionFilterVisible{
                paperOrganizerField("Find in collection",glyph:"Search",value:$collectionFilterText,id:"paper-collection-query",clear:true)
            }
            if grid{
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:22),count:ampleText ? 1:2),spacing:24){
                    ForEach(visible){paperBookCard($0)}
                }.padding(.top,10)
            }else{
                LazyVStack(spacing:0){
                    ForEach(visible){note in
                        if tag==nil && !paperTaskLines(note).isEmpty{paperCollectionTaskRow(note,compact:compact)}
                        else{paperOrganizedNoteRow(note,rowHeight:tagRowHeight)}
                    }
                }
            }
            if visible.isEmpty{PaperCopy(value:"No matching notes",size:15,color:paperPalette.secondary).padding(.vertical,22)}
        },footer:{paperOrganizingRail("Tags")})
    }
    private var paperPinnedHeading:some View{
        HStack(spacing:8){
            GrapseePaperIcon(name:"Pin",size:20,color:paperPalette.action)
            PaperCopy(value:"Pinned",size:18,bold:true,color:paperPalette.text).accessibilityAddTraits(.isHeader)
            Spacer()
            Button{paperPinnedSortPresented=true}label:{
                GrapseePaperIcon(name:"ArrowDownWideNarrow",size:19,color:paperPalette.secondary)
                    .frame(width:44,height:44).contentShape(Rectangle())
            }.accessibilityIdentifier("paper-pinned-sort").accessibilityLabel("Sort pinned notes")
                .accessibilityValue(paperPinnedNameOrder ? "Name":"Last edited").padding(.trailing,-12)
                .popover(isPresented:$paperPinnedSortPresented,attachmentAnchor:.rect(.bounds),arrowEdge:.top){
                    if #available(iOS 16.4, *){
                        paperPinnedSortChoices.presentationCompactAdaptation(.popover)
                    }else{
                        paperPinnedSortChoices.presentationDetents([.medium])
                    }
                }
        }.frame(minHeight:44)
    }
    private var paperPinnedSortChoices:some View{
        VStack(spacing:0){
            paperPinnedSortChoice("Last edited",id:"paper-pinned-sort-edited",nameOrder:false)
            paperOrganizingRule()
            paperPinnedSortChoice("Name",id:"paper-pinned-sort-name",nameOrder:true)
        }.padding(.horizontal,14).padding(.vertical,5).frame(minWidth:180)
            .foregroundStyle(paperPalette.text).background(paperPalette.surface)
            .buttonStyle(.plain)
    }
    private func paperPinnedSortChoice(_ title:String,id:String,nameOrder:Bool)->some View{
        Button{
            paperPinnedNameOrder=nameOrder;paperPinnedSortPresented=false
        }label:{
            HStack{
                PaperCopy(value:title,size:15,color:paperPalette.text)
                Spacer()
                if paperPinnedNameOrder==nameOrder{
                    GrapseePaperIcon(name:"Check",size:17,color:paperPalette.action).accessibilityHidden(true)
                }
            }.frame(maxWidth:.infinity,minHeight:44).contentShape(Rectangle())
        }.accessibilityLabel(title).accessibilityIdentifier(id)
            .accessibilityAddTraits(paperPinnedNameOrder==nameOrder ? .isSelected:[])
    }
    @ViewBuilder private func paperPinnedOptions(_ note:Note)->some View{
        Button("Edit note"){onOpen(note)}
        Button(note.pinned ? "Unpin":"Pin"){run("Updating note…"){try await onMetadata(note,!note.pinned,nil,nil,nil)}}
        Button(note.favorite ? "Remove favourite":"Favourite"){run("Updating note…"){try await onMetadata(note,nil,!note.favorite,nil,nil)}}
        Button("Archive"){run("Updating note…"){try await onMetadata(note,nil,nil,true,nil)}}
        Button("Move to Bin",role:.destructive){pendingDeleteNote=note;shouldPopAfterDelete=false;sheet="deleteNote"}
    }
    private func paperPinnedBookCard(_ note:Note)->some View{
        let ribbon=note.pinned && note.hideCover != true && paperShowCovers
        let artworkIdentity=note.paperCoverIndex ?? note.resolvedArtworkIndex
        return VStack(alignment:.leading,spacing:4){
            Button{onRead(note)}label:{
                GeometryReader{geo in
                    PaperNoteArtwork(note:note,dark:dark).frame(width:geo.size.width,height:geo.size.height)
                        .clipShape(RoundedRectangle(cornerRadius:11))
                }.aspectRatio(160.0/177.0,contentMode:.fit)
                    .overlay(alignment:.bottomLeading){
                        if ribbon{
                            PaperRibbon().fill(artworkIdentity%2==0 ? rgb(0xbe87e3):rgb(0xf5b629))
                                .frame(width:10,height:14).offset(x:10,y:11).accessibilityHidden(true)
                        }
                    }.padding(.bottom,ribbon ? 11:0).contentShape(Rectangle())
            }.accessibilityLabel(note.displayTitle).accessibilityIdentifier("expanded-note-"+note.id.uuidString)
                .contextMenu{paperPinnedOptions(note)}
            HStack(spacing:0){
                Button{onRead(note)}label:{
                    VStack(alignment:.leading,spacing:2){
                        PaperCopy(value:note.displayTitle,size:14.4,bold:true,color:paperPalette.text)
                            .lineLimit(ampleText ? nil:2).fixedSize(horizontal:false,vertical:true)
                        PaperCopy(value:paperNotebookDate(note.updatedAt),size:11.7,color:paperPalette.secondary)
                    }.frame(maxWidth:.infinity,minHeight:44,alignment:.leading).contentShape(Rectangle())
                }.accessibilityIdentifier("paper-pinned-title-"+note.id.uuidString)
                Menu{paperPinnedOptions(note)}label:{
                    paperDots(paperPalette.text).frame(width:44,height:44).contentShape(Rectangle())
                }.accessibilityIdentifier("paper-pinned-menu-"+note.id.uuidString).accessibilityLabel("Options for "+note.displayTitle)
            // The authentic metadata lane extends only into the existing
            // 23pt inter-column gap; no narrowed real 44pt menu or overlap.
            }.padding(.trailing,ampleText ? 0:-12)
            if paperFavoritesEditing{
                Button{run("Updating note…"){try await onMetadata(note,false,nil,nil,nil)}}label:{
                    Label("Unpin",systemImage:"pin.slash").font(GrapseePaperTypography.font(13,bold:true))
                        .foregroundStyle(paperPalette.action).frame(maxWidth:.infinity,minHeight:44).contentShape(Rectangle())
                }.accessibilityIdentifier("paper-pinned-unpin-"+note.id.uuidString)
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    private var paperFavoriteAddActions:some View{
        HStack(spacing:8){
            Button{onNewFavoriteContext("pinned")}label:{
                PaperCopy(value:"New pinned note",size:13,bold:true,color:paperPalette.action)
                    .frame(maxWidth:.infinity,minHeight:44).contentShape(Rectangle())
            }.accessibilityIdentifier("paper-pinned-add")
            Button{onNewFavoriteContext("favorites")}label:{
                PaperCopy(value:"New favourite note",size:13,bold:true,color:paperPalette.action)
                    .frame(maxWidth:.infinity,minHeight:44).contentShape(Rectangle())
            }.accessibilityIdentifier("paper-favorite-add")
        }
    }
    private var paperFavoritesPage:some View{
        let live=paperOrdered(paperActiveNotes)
        let pinned=live.filter(\.pinned)
        let orderedPinned=paperPinnedNameOrder ? pinned.sorted{a,b in
            let result=a.displayTitle.localizedCaseInsensitiveCompare(b.displayTitle)
            return result == .orderedSame ? a.id.uuidString<b.id.uuidString:result == .orderedAscending
        }:pinned
        let favorites=live.filter{$0.favorite && !$0.pinned}
        return paperOrganized(header:{paperHeader("Pinned & favourites",back:onBack,trailing:paperFavoritesEditing ? "Done":"Edit",action:{paperFavoritesEditing.toggle()},trailingID:"paper-favorites-edit")},content:{
            paperPinnedHeading.padding(.top,7)
            if paperFavoritesEditing{paperFavoriteAddActions}
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:23,alignment:.topLeading),count:ampleText ? 1:2),spacing:22){
                ForEach(orderedPinned){paperPinnedBookCard($0)}
            }.padding(.horizontal,4).padding(.top,9)
            if pinned.isEmpty{PaperCopy(value:"No pinned notes",size:14,color:paperPalette.secondary).padding(.vertical,20)}
            paperPageHeading("Favourites",icon:"Star",actionIcon:grid ? "List":"LayoutGrid",actionLabel:grid ? "List view":"Grid view",id:"paper-favorites-view",action:{grid.toggle()}).padding(.top,25)
            if grid{
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:22),count:ampleText ? 1:2),spacing:20){ForEach(favorites){paperBookCard($0)}}
            }else{
                LazyVStack(spacing:0){ForEach(favorites){paperOrganizedNoteRow($0,star:true)}}
            }
            if favorites.isEmpty{PaperCopy(value:"No additional favourites",size:14,color:paperPalette.secondary).padding(.vertical,14)}
        },footer:{paperOrganizingRail("Notes")})
    }

    private func paperFullDate(_ date:Date)->String{
        let formatter=DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("d MMMM yyyy")
        let day=formatter.string(from:date)
        formatter.dateFormat="";formatter.dateStyle = .none;formatter.timeStyle = .short
        return day+"   ·   "+formatter.string(from:date)
    }
    private func paperFolderName(_ id:String?)->String{
        guard let id else{return "No folder"}
        return book.folders.first{$0.id==id}?.name ?? "Unavailable folder"
    }
    private func paperReaderHeader(_ note:Note)->some View{
        ZStack{
            PaperCopy(value:"Note",size:17.2,bold:true,color:paperPalette.text).accessibilityAddTraits(.isHeader)
            HStack(spacing:0){
                paperIconButton("ChevronLeft",label:"Back",id:"paper-page-back",action:onBack)
                Spacer()
                paperIconButton("Pin",label:note.pinned ? "Unpin note":"Pin note",id:"detail-pin",color:note.pinned ? paperPalette.action:paperPalette.text){
                    run{try await onMetadata(note,!note.pinned,nil,nil,nil)}
                }.accessibilityAddTraits(note.pinned ? .isSelected:[])
                paperIconButton("Share",label:"Share note",id:"detail-share"){paperShareTarget=note}
                Menu{
                    Button("Manage tags"){tagNote=note;chosenTags=Set(note.tags);sheet="noteTags"}
                    Button("Add attachment"){onPickAttachment(note.id)}
                    Button("Move note"){onNavigate(.moveNote(note.id))}
                    Button("Version history"){onNavigate(.versions(note.id))}
                    Button(note.archived ? "Restore":"Archive"){run{try await onMetadata(note,nil,nil,!note.archived,nil)}}
                    Button("Delete note",role:.destructive){pendingDeleteNote=note;shouldPopAfterDelete=false;sheet="deleteNote"}
                }label:{paperDots(paperPalette.text).frame(width:44,height:44).contentShape(Rectangle())}
                    .accessibilityIdentifier("detail-more").accessibilityLabel("More note actions")
            }
        }.padding(.horizontal,8)
    }
    private func paperReaderTagRow(_ note:Note)->some View{
        ScrollView(.horizontal,showsIndicators:false){
            HStack(spacing:7){
                ForEach(book.tags.filter{note.tags.contains($0.id)}){tag in
                    Button{onNavigate(.collection("tag:"+tag.id))}label:{
                        PaperCopy(value:"#"+tag.name,size:12.5,bold:true,color:paperPalette.action)
                            .padding(.horizontal,11).frame(height:28).background(paperPalette.tint,in:RoundedRectangle(cornerRadius:9))
                            .frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                    }.accessibilityIdentifier("detail-tag-"+tag.id)
                }
                paperIconButton("Plus",label:"Manage tags",id:"detail-tags",color:paperPalette.action){tagNote=note;chosenTags=Set(note.tags);sheet="noteTags"}
            }
        }
    }
    private func paperReaderToolbar(_ note:Note)->some View{
        VStack(spacing:0){
            paperOrganizingRule()
            HStack(spacing:0){
                paperReaderAction("Edit",icon:"Pencil",id:"detail-edit"){onOpen(note)}
                paperReaderAction("Remind",icon:"Bell",id:"detail-remind"){onNavigate(.reminder(note.id))}
                paperReaderAction("Move",icon:"FolderInput",id:"detail-move"){onNavigate(.moveNote(note.id))}
                paperReaderAction(note.archived ? "Restore":"Archive",icon:"Archive",id:note.archived ? "detail-restore":"detail-archive"){
                    run("Updating note…",{try await onMetadata(note,nil,nil,!note.archived,nil)},onSuccess:onBack)
                }
                paperReaderAction("Delete",icon:"Trash2",id:"detail-delete",color:paperPalette.destructive){
                    pendingDeleteNote=note;shouldPopAfterDelete=false;sheet="deleteNote"
                }
            }.padding(.vertical,4).padding(.horizontal,9)
        }.background(paperPalette.background.ignoresSafeArea(edges:.bottom))
    }
    private func paperReaderAction(_ title:String,icon:String,id:String,color:Color?=nil,action:@escaping()->Void)->some View{
        Button(action:action){
            VStack(spacing:4){
                GrapseePaperIcon(name:icon,size:20,color:color ?? paperPalette.text)
                PaperCopy(value:title,size:11.2,color:color ?? paperPalette.secondary).lineLimit(2)
            }.frame(maxWidth:.infinity,minHeight:48).contentShape(Rectangle())
        }.accessibilityLabel(title).accessibilityIdentifier(id)
    }
    @ViewBuilder private func paperNoteReader(_ id:UUID)->some View{
        if let note=book.notes.first(where:{$0.id==id}){
            GeometryReader{viewport in
                paperNoteReaderContent(note,compact:viewport.size.height<790 && !ampleText && typeMultiplier<=1.2)
            }
        }else{
            paperOrganized(header:{paperHeader("Note",back:onBack)},content:{PaperCopy(value:"This note is no longer available.",size:15,color:paperPalette.secondary).padding(.vertical,24)},footer:{EmptyView()})
        }
    }
    private func paperNoteReaderContent(_ note:Note,compact:Bool)->some View{
            paperOrganized(header:{paperReaderHeader(note)},content:{
                HStack{
                    Button{onNavigate(.moveNote(note.id))}label:{
                        HStack(spacing:5){
                            GrapseePaperIcon(name:"Folder",size:16,color:paperPalette.action)
                            PaperCopy(value:paperFolderName(note.folderId),size:13,bold:true,color:paperPalette.action)
                            GrapseePaperIcon(name:"ChevronDown",size:13,color:paperPalette.action)
                        }.frame(minHeight:44).contentShape(Rectangle())
                    }.accessibilityIdentifier("detail-folder")
                    Spacer()
                    paperIconButton("Star",label:note.favorite ? "Remove favourite":"Favourite",id:"detail-favorite",color:note.favorite ? paperPalette.amber:paperPalette.text){
                        run{try await onMetadata(note,nil,!note.favorite,nil,nil)}
                    }.accessibilityAddTraits(note.favorite ? .isSelected:[])
                }.padding(.top,4)
                if let chosen=note.coverVisual,note.hideCover != true{
                    PaperPortableVisualView(visual:chosen,banner:true).accessibilityIdentifier("detail-note-cover").padding(.horizontal,-22).padding(.bottom,9)
                }else if PaperDocumentCoverGeometry.hasExplicit(custom:note.customCover,paperIndex:note.paperCoverIndex,
                        artworkIndex:note.artworkIndex,hidden:note.hideCover==true){
                    PaperSelectedDocumentCover(custom:note.customCover,paperIndex:note.paperCoverIndex,artworkIndex:note.artworkIndex,dark:dark)
                        .accessibilityElement(children:.ignore).accessibilityLabel("Selected note cover")
                        .accessibilityIdentifier("detail-note-cover").padding(.horizontal,-22)
                        .accessibilityValue(PaperDocumentCoverGeometry.value(custom:note.customCover,paperIndex:note.paperCoverIndex,artworkIndex:note.artworkIndex))
                        .padding(.bottom,9)
                }
                Group{if let m=note.templatePresentation{PaperDocumentTitle(text:note.displayTitle,model:m,p:paperPalette,size:28)}else{PaperCopy(value:note.displayTitle,size:28,bold:true,color:paperPalette.text)}}.accessibilityAddTraits(.isHeader).accessibilityIdentifier("detail-title-resting").padding(.top,9)
                PaperCopy(value:paperFullDate(note.updatedAt),size:12.8,color:paperPalette.secondary).padding(.top,7)
                paperReaderTagRow(note).padding(.top,compact ? 7:15)
                paperOrganizingRule().padding(.top,4).padding(.bottom,compact ? 9:19)
                paperNativeDocument(note,compact:compact).padding(.bottom,compact ? 16:25)
                ForEach(note.attachments){attachment in paperReaderAttachment(note,attachment)}
                if note.attachments.isEmpty{
                    Button{onPickAttachment(note.id)}label:{
                        HStack(spacing:8){
                            GrapseePaperIcon(name:"Paperclip",size:18,color:paperPalette.action)
                            PaperCopy(value:"Add attachment",size:14,bold:true,color:paperPalette.action)
                            Spacer()
                        }.frame(minHeight:44).contentShape(Rectangle())
                    }.accessibilityIdentifier("detail-attachment-add")
                }
            },footer:{paperReaderToolbar(note)})
            .task(id:PaperPDFReadKey(noteID:note.id,files:note.attachments)){await paperReadPDFPages(note.attachments)}
    }
    private func paperNativeDocument(_ note:Note,compact:Bool)->some View{
        let bodyColor=detailHasPaper ? (detailColors?.pen ?? paperPalette.text):paperPalette.text
        return LazyVStack(alignment:.leading,spacing:compact ? 2:7){
            if let p=note.templatePresentation {
                PaperDocumentProjection(model:p,text:note.body,palette:paperPalette,onMetadata:nil,visuals:note.inlineVisuals,field:{f,r,text,style in
                    HStack(alignment:.top,spacing:5){
                        if f.kind=="task",let task=RichTextCore.parseTaskLine(text){
                            let row=(note.body as NSString).substring(to:r.location).utf8.reduce(0){$0+($1==10 ? 1:0)}
                            paperTaskToggle(note,row,label:task.text,checked:task.checked)
                        }
                        PaperDocumentReadField(f:f,range:r,text:text,style:style,runs:note.richRuns,p:paperPalette,pen:bodyColor,accent:paperDocumentAccent(p,paperPalette),showTaskGlyph:false)
                    }
                })
            }else if note.richVersion==1{
                ForEach(expandedRichLines(note)){line in paperRichDocumentLine(note,line,color:bodyColor)}
            }else{
                ForEach(Array(note.body.components(separatedBy:"\n").enumerated()),id:\.offset){item in paperLegacyDocumentLine(note,item.offset,item.element,color:bodyColor)}
            }
            ForEach(paperVisuals(at:"end",id:nil,items:note.inlineVisuals,model:note.templatePresentation),id:\.id){item in PaperPortableVisualView(visual:item.visual)}
            if !note.stickers.isEmpty{PaperNoteStickerReaderBoard(stickers:note.stickers)}
        }.frame(maxWidth:.infinity,alignment:.leading)
            .padding(detailHasPaper ? 12:0)
            .background{PaperDocumentPaperSurface(visual:note.paperVisual)}
            .background(detailHasPaper ? (detailColors?.background ?? paperPalette.background):Color.clear,in:RoundedRectangle(cornerRadius:12))
    }
    private func paperRichDocumentLine(_ note:Note,_ line:ExpandedRichLine,color:Color)->some View{
        let task=note.kind == .checklist ? expandedTask(line.text):nil
        let visible=task?.text ?? (note.kind == .checklist ? RichTextCore.checklistProseText(line.text):line.text)
        let start=line.start+(task?.prefixUTF16 ?? (note.kind == .checklist ? RichTextCore.checklistProseOffset(line.text):0))
        let range=NSRange(location:start,length:visible.utf16.count)
        let runs=NotesRichDisplay.project(line.runs,onto:range).filter{$0.key != "list" && $0.key != "quote" && $0.key != "indent"}
        let font=GrapseePaperTypography.uiFont(15.3*typeMultiplier)
        let actualColor=task?.checked==true && note.penColor==nil ? paperPalette.secondary:color
        let styled=NotesRichDisplay.attributed(visible,runs:runs,font:font,ink:UIColor(actualColor),struck:task?.checked==true)
        return Group{
            if visible.isEmpty && !line.callout{
                Color.clear.frame(height:8).accessibilityHidden(true)
            }else{
                HStack(alignment:.top,spacing:5){
                    if let task{paperTaskToggle(note,line.id,label:task.text,checked:task.checked)}
                    if line.quoted{Rectangle().fill(paperPalette.action).frame(width:3,height:24)}
                    if line.list=="bullet"{PaperCopy(value:"•",size:17,color:paperPalette.action)}
                    if line.number>0{PaperCopy(value:String(line.number)+".",size:15.3,color:paperPalette.action)}
                    if visible.isEmpty && line.callout{
                        HStack{GrapseePaperIcon(name:"Info",size:17,color:paperPalette.action);Spacer()}
                            .frame(minHeight:36).padding(5).background(paperPalette.tint,in:RoundedRectangle(cornerRadius:8))
                            .accessibilityLabel("Empty callout")
                    }else{
                        ExpandedNativeRichText(attributed:styled,identifier:"detail-rich-line-"+String(line.id),linkTint:NotesRichDisplay.linkInk(UIColor(color)))
                            .frame(maxWidth:.infinity,minHeight:task==nil ? 0:44,alignment:.leading)
                    }
                }.padding(.leading,CGFloat(line.indent)*12).padding(.vertical,line.heading ? 6:0)
            }
        }
    }
    private func paperTaskToggle(_ note:Note,_ line:Int,label:String,checked:Bool)->some View{
        Button{run("Updating checklist…"){try await onToggleChecklist(note,line)}}label:{
            ZStack{
                RoundedRectangle(cornerRadius:4).fill(checked ? paperPalette.primaryFill:Color.clear).frame(width:19,height:19)
                RoundedRectangle(cornerRadius:4).strokeBorder(checked ? paperPalette.primaryFill:paperPalette.muted,lineWidth:1.2).frame(width:19,height:19)
                if checked{GrapseePaperIcon(name:"Check",size:14,color:.white)}
            }.frame(width:44,height:44).contentShape(Rectangle())
        }.accessibilityLabel((checked ? "Mark incomplete: ":"Mark complete: ")+label)
            .accessibilityIdentifier("detail-check-"+String(line)).accessibilityAddTraits(checked ? .isSelected:[])
    }
    @ViewBuilder private func paperLegacyDocumentLine(_ note:Note,_ line:Int,_ value:String,color:Color)->some View{
        if let task=expandedTask(value){
            HStack(spacing:5){
                paperTaskToggle(note,line,label:task.text,checked:task.checked)
                Text(task.text).font(GrapseePaperTypography.font(15)).strikethrough(task.checked)
                    .foregroundStyle(task.checked && note.penColor==nil ? paperPalette.secondary:color)
                    .frame(maxWidth:.infinity,alignment:.leading)
            }
        }else if value.isEmpty{Color.clear.frame(height:8).accessibilityHidden(true)}
        else{
            let projection=RichTextCore.importLegacy(value,kind:.note)
            let base=GrapseePaperTypography.uiFont(15.3*typeMultiplier)
            let styled=NotesRichDisplay.attributed(projection.body,runs:projection.runs,font:base,ink:UIColor(color))
            ExpandedNativeRichText(attributed:styled,identifier:"detail-rich-line-"+String(line),linkTint:NotesRichDisplay.linkInk(UIColor(color)))
                .frame(maxWidth:.infinity,alignment:.leading)
        }
    }
    private func paperReadPDFPages(_ attachments:[NoteAttachment])async{
        paperPDFPages=[:]
        let candidates=attachments.filter{$0.name.lowercased().hasSuffix(".pdf")}
        let pages=await Task.detached(priority:.utility){()->[String:Int] in
            var result:[String:Int]=[:]
            for file in candidates{
                if Task.isCancelled{break}
                if let provider=CGDataProvider(data:file.data as CFData),let document=CGPDFDocument(provider),document.numberOfPages>0{
                    result[file.id]=document.numberOfPages
                }
            }
            return result
        }.value
        guard !Task.isCancelled else{return}
        paperPDFPages=pages
    }
    private func paperAttachmentMeta(_ file:NoteAttachment)->String{
        if let pages=paperPDFPages[file.id],pages>0{return "\(pages) "+(pages==1 ? "page":"pages")}
        return ByteCountFormatter.string(fromByteCount:Int64(file.byteCount),countStyle:.file)
    }
    private func paperReaderAttachment(_ note:Note,_ file:NoteAttachment)->some View{
        Button{paperOpenAttachment(note,file)}label:{
            HStack(spacing:10){
                GrapseePaperIcon(name:isDrawingNoteAttachment(file) ? "Brush":"Paperclip",size:18,color:paperPalette.action)
                PaperCopy(value:file.name,size:14,bold:true,color:paperPalette.text).lineLimit(2)
                Spacer(minLength:3)
                PaperCopy(value:paperAttachmentMeta(file),size:12,color:paperPalette.secondary)
                GrapseePaperIcon(name:"ChevronRight",size:16,color:paperPalette.secondary)
            }.frame(minHeight:49).contentShape(Rectangle())
        }.accessibilityIdentifier(isDrawingNoteAttachment(file) ? "detail-drawing-"+file.id:"detail-attachment-"+file.id)
            .contextMenu{Button("Remove attachment",role:.destructive){pendingAttachment=file;pendingAttachmentNote=note.id;showAttachmentDelete=true}}
    }
    private func paperMovePage(_ id:UUID)->some View{
        let note=book.notes.first{$0.id==id}
        let filtered=book.folders.filter{paperContains($0.name,paperMoveQuery)}
        return paperOrganized(header:{
            HStack{
                paperIconButton("ChevronLeft",label:"Back",id:"paper-page-back",action:onBack)
                Spacer()
                PaperCopy(value:"Move note",size:17.2,bold:true,color:paperPalette.text).accessibilityAddTraits(.isHeader)
                Spacer()
                paperIconButton("FolderPlus",label:"Create folder",id:"paper-move-create-folder",color:paperPalette.action){onNavigate(.createFolder)}
            }.padding(.horizontal,8)
        },content:{
            if let note{
                HStack(spacing:16){
                    paperThumbnail(note,width:50,height:49)
                    VStack(alignment:.leading,spacing:6){
                        PaperCopy(value:note.displayTitle,size:16,bold:true,color:paperPalette.text)
                        PaperCopy(value:"Currently in "+paperFolderName(note.folderId),size:13,color:paperPalette.secondary)
                    }.frame(maxWidth:.infinity,alignment:.leading)
                }.padding(.top,13)
                paperOrganizerField("Find a folder",glyph:"Search",value:$paperMoveQuery,id:"paper-move-query",clear:true).padding(.top,30)
                paperPageHeading("My folders").padding(.top,17)
                LazyVStack(spacing:0){
                    ForEach(filtered){folder in paperMoveRow(note,folder:folder)}
                    if paperContains("No folder",paperMoveQuery){paperMoveRow(note,folder:nil)}
                }
                if filtered.isEmpty && !paperContains("No folder",paperMoveQuery){PaperCopy(value:"No matching folders",size:14,color:paperPalette.secondary).padding(.vertical,16)}
            }else{
                PaperCopy(value:"This note is no longer available.",size:15,color:paperPalette.secondary).padding(.vertical,24)
            }
        },footer:{
            if let note{
                let valid=paperMoveFolder==nil || book.folders.contains{$0.id==paperMoveFolder}
                let changed=note.folderId != paperMoveFolder
                paperPageButton("Move to "+paperFolderName(paperMoveFolder),icon:"FolderInput",id:"paper-move-save",enabled:paperFormReady && valid && changed){
                    guard let expected=paperMoveExpected else{return}
                    let target=paperMoveFolder
                    run("Moving note…",{try await onMovePaperNote(expected,target)},onSuccess:onBack)
                }
            }
        })
    }
    private func paperMoveRow(_ note:Note,folder:NoteFolder?)->some View{
        let selected=folder?.id==paperMoveFolder,current=folder?.id==note.folderId
        let count=paperActiveNotes.filter{$0.folderId==folder?.id}.count
        return VStack(spacing:0){
            Button{paperMoveFolder=folder?.id}label:{
                HStack(spacing:15){
                    if let folder{PaperFolderArtwork(folder:folder,dark:dark).frame(width:53,height:46)}
                    else{GrapseePaperIcon(name:"Folder",size:27,color:paperPalette.secondary).frame(width:53,height:46)}
                    VStack(alignment:.leading,spacing:3){
                        PaperCopy(value:folder?.name ?? "No folder",size:15,bold:true,color:paperPalette.text)
                        PaperCopy(value:"\(count) notes",size:12.5,color:paperPalette.secondary)
                    }.frame(maxWidth:.infinity,alignment:.leading)
                    if current{PaperCopy(value:"Current",size:12,bold:true,color:paperPalette.secondary)}
                    if selected && !current{
                        GrapseePaperIcon(name:"Check",size:13,color:paperPalette.onPrimary)
                            .frame(width:23,height:23).background(paperPalette.primaryFill,in:Circle())
                    }
                }.frame(minHeight:73).contentShape(Rectangle())
            }.accessibilityIdentifier("paper-move-folder-"+(folder?.id ?? "unfiled"))
                .accessibilityAddTraits(selected ? .isSelected:[]).accessibilityValue(current ? "Current folder":selected ? "Selected destination":"")
            paperOrganizingRule()
        }
    }

    private func paperOpenAttachment(_ note:Note,_ file:NoteAttachment){
        if isDrawingNoteAttachment(file){onViewAttachment(file)}
        else{
            guard paperAttachmentPreview==nil,paperAttachmentParent==nil,
                  let current=book.notes.first(where:{$0.id==note.id && $0.attachments.contains(file)}) else{return}
            let chosen=PaperAttachmentEntry(note:current,file:file)
            let candidates:[PaperAttachmentEntry]
            if chosen.category=="Photos"{
                candidates=destination == .attachments ? paperLibraryAttachments.filter{$0.category=="Photos"}:current.attachments.map{PaperAttachmentEntry(note:current,file:$0)}.filter{$0.category=="Photos"}
            }else{candidates=[chosen]}
            // The sheet item owns the exact initial image and real page
            // collection in one immutable presentation. Separate @State
            // values can leave a first sheet rendering old/empty pages.
            paperAttachmentPreview=PaperAttachmentPreviewRequest(initial:chosen,candidates:candidates)
        }
    }
    private var paperLibraryAttachments:[PaperAttachmentEntry]{
        let entries=book.notes.flatMap{note in note.attachments.map{PaperAttachmentEntry(note:note,file:$0)}}
        return entries.filter{entry in
            paperContains(entry.file.name+" "+entry.note.displayTitle,query) &&
                (paperAttachmentFilter=="All" || entry.category==paperAttachmentFilter)
        }.sorted{a,b in
            switch paperAttachmentSort{
            case 1:
                let order=a.file.name.localizedCaseInsensitiveCompare(b.file.name)
                return order == .orderedSame ? a.id<b.id:order == .orderedAscending
            case 2:return a.file.byteCount==b.file.byteCount ? a.id<b.id:a.file.byteCount>b.file.byteCount
            default:
                let first=a.file.addedAt ?? a.note.updatedAt,second=b.file.addedAt ?? b.note.updatedAt
                return first==second ? a.id<b.id:first>second
            }
        }
    }
    private var paperAttachmentLibrary:some View{
        let entries=paperLibraryAttachments
        let images=entries.filter{$0.category=="Photos"}
        let files=entries.filter{$0.category != "Photos"}
        return paperOrganized(header:{
            ZStack{
                PaperCopy(value:"Attachments",size:17.2,bold:true,color:paperPalette.text)
                HStack{
                    paperIconButton("ChevronLeft",label:"Back",id:"paper-page-back",action:onBack)
                    Spacer()
                    Button{
                        paperAttachmentSelecting.toggle();paperSelectedAttachments=[:]
                    }label:{
                        PaperCopy(value:paperAttachmentSelecting ? "Done":"Select",size:15,bold:true,color:paperPalette.action).frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                    }.accessibilityIdentifier("paper-attachments-select")
                }.padding(.horizontal,12)
            }
        },content:{
            HStack(spacing:0){
                paperOrganizerField("Search attachments",glyph:"Search",value:$query,id:"paper-attachments-search",clear:true)
                Menu{
                    Button("Most recent"){paperAttachmentSort=0}
                    Button("Name A–Z"){paperAttachmentSort=1}
                    Button("Largest first"){paperAttachmentSort=2}
                }label:{GrapseePaperIcon(name:"SlidersHorizontal",size:18,color:paperPalette.secondary).frame(width:44,height:44).contentShape(Rectangle())}
                    .accessibilityIdentifier("paper-attachments-filter-options").accessibilityLabel("Sort attachments")
            }.padding(.top,9)
            ScrollView(.horizontal,showsIndicators:false){
                HStack(spacing:6){
                    ForEach(["All","Photos","Files","Scans","Audio"],id:\.self){filter in
                        Button{paperAttachmentFilter=filter}label:{
                            PaperCopy(value:filter,size:12.5,bold:true,color:filter==paperAttachmentFilter ? paperPalette.action:paperPalette.text)
                                .padding(.horizontal,12).frame(height:33).background(filter==paperAttachmentFilter ? paperPalette.tint:paperPalette.fill,in:Capsule())
                                .frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                        }.accessibilityIdentifier("paper-attachments-filter-"+filter.lowercased()).accessibilityAddTraits(filter==paperAttachmentFilter ? .isSelected:[])
                    }
                }
            }.padding(.top,8)
            if !images.isEmpty{
                HStack{
                    PaperCopy(value:"Images",size:18,bold:true,color:paperPalette.text)
                    Spacer()
                    if paperAttachmentFilter=="All"{
                        Button{paperAttachmentFilter="Photos"}label:{
                            HStack(spacing:4){PaperCopy(value:"View all",size:13,bold:true,color:paperPalette.action);GrapseePaperIcon(name:"ChevronRight",size:15,color:paperPalette.action)}
                                .frame(minHeight:44).contentShape(Rectangle())
                        }.accessibilityIdentifier("paper-attachments-photos-all")
                    }
                }.padding(.top,18)
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:9),count:ampleText ? 2:3),spacing:9){
                    ForEach(paperAttachmentFilter=="All" ? Array(images.prefix(3)):images){entry in
                        Button{paperChooseAttachment(entry)}label:{
                            ZStack(alignment:.topTrailing){
                                PaperAttachmentThumb(entry:entry).aspectRatio(111.0/117.0,contentMode:.fit).clipShape(RoundedRectangle(cornerRadius:12))
                                if paperAttachmentSelecting{paperAttachmentCheck(paperAttachmentIsSelected(entry)).padding(4)}
                            }.contentShape(Rectangle())
                        }.accessibilityLabel(entry.file.name).accessibilityIdentifier("paper-attachment-"+entry.id)
                            .accessibilityAddTraits(paperAttachmentSelecting && paperAttachmentIsSelected(entry) ? .isSelected:[])
                    }
                }
            }
            if !files.isEmpty{
                paperPageHeading("Recent files",actionIcon:"ArrowDownWideNarrow",actionLabel:"Change sort",id:"paper-attachments-sort"){paperAttachmentSort=(paperAttachmentSort+1)%3}
                    .padding(.top,images.isEmpty ? 20:24)
                LazyVStack(spacing:0){
                    ForEach(files){entry in
                        HStack(spacing:0){
                            Button{paperChooseAttachment(entry)}label:{
                                HStack(spacing:5){
                                    PaperAttachmentLibraryRow(entry:entry)
                                    if paperAttachmentSelecting{paperAttachmentCheck(paperAttachmentIsSelected(entry))}
                                }.contentShape(Rectangle())
                            }.accessibilityIdentifier("paper-attachment-"+entry.id)
                                .accessibilityAddTraits(paperAttachmentSelecting && paperAttachmentIsSelected(entry) ? .isSelected:[])
                            if !paperAttachmentSelecting{
                                Menu{
                                    Button("Open attachment"){paperOpenAttachment(entry.note,entry.file)}
                                    Button("Remove attached copy",role:.destructive){paperAskAttachmentRemoval([entry])}
                                }label:{
                                    GrapseePaperIcon(name:"Ellipsis",size:18,color:paperPalette.secondary)
                                        .frame(width:44,height:44).contentShape(Rectangle())
                                }.accessibilityLabel("Options for "+entry.file.name).accessibilityIdentifier("paper-attachment-options-"+entry.id)
                            }
                        }
                    }
                }
            }
            if entries.isEmpty{PaperCopy(value:"No matching attachments",size:15,color:paperPalette.secondary).padding(.vertical,25)}
        },footer:{
            if paperAttachmentSelecting{
                Button{
                    let selected=paperSelectedAttachments.values.sorted{$0.id<$1.id}
                    paperAskAttachmentRemoval(selected)
                }label:{
                    HStack{GrapseePaperIcon(name:"Trash2",size:19,color:paperPalette.onPrimary);PaperCopy(value:"Remove \(paperSelectedAttachments.count) attachments",size:15,bold:true,color:paperPalette.onPrimary)}
                        .frame(maxWidth:.infinity,minHeight:49).background(paperPalette.primaryFill,in:RoundedRectangle(cornerRadius:15)).contentShape(Rectangle())
                }.disabled(paperSelectedAttachments.isEmpty).padding(.horizontal,22).padding(.vertical,5).accessibilityIdentifier("paper-attachments-remove-selection")
            }
            paperOrganizingRail("More")
        })
    }
    private func paperAskAttachmentRemoval(_ entries:[PaperAttachmentEntry]){
        guard !entries.isEmpty,entries.allSatisfy({paperAttachmentIsCurrent($0)}) else{
            paperSelectedAttachments=paperSelectedAttachments.filter{paperAttachmentIsCurrent($0.value)}
            error="The selected attachment changed. Review and select the current file again.";showError=true;return
        }
        paperSelectedRemoval=PaperAttachmentRemoval(snapshot:book.snapshotValue,pairs:entries.map{(noteId:$0.note.id,attachmentId:$0.file.id)})
        paperConfirmAttachmentRemoval=true
    }
    private func paperAttachmentIsCurrent(_ entry:PaperAttachmentEntry)->Bool{
        book.notes.contains(where:{$0.id==entry.note.id && $0.attachments.contains(entry.file)})
    }
    private func paperAttachmentIsSelected(_ entry:PaperAttachmentEntry)->Bool{
        paperSelectedAttachments[entry.id]?.file==entry.file
    }
    private func paperChooseAttachment(_ entry:PaperAttachmentEntry){
        if paperAttachmentSelecting{
            if paperAttachmentIsSelected(entry){paperSelectedAttachments.removeValue(forKey:entry.id)}
            else{paperSelectedAttachments[entry.id]=entry}
        }else{paperOpenAttachment(entry.note,entry.file)}
    }
    private func paperAttachmentCheck(_ isSelected:Bool)->some View{
        ZStack{
            Circle().fill(isSelected ? paperPalette.primaryFill:paperPalette.surface).frame(width:24,height:24)
            Circle().strokeBorder(paperPalette.action,lineWidth:1.1).frame(width:24,height:24)
            if isSelected{GrapseePaperIcon(name:"Check",size:15,color:paperPalette.onPrimary)}
        }.accessibilityHidden(true)
    }

    private var paperLocalProfile:String{
        let name=paperProfileName.trimmingCharacters(in:.whitespacesAndNewlines)
        if !name.isEmpty{return name}
        #if DEBUG
        if PaperBatchDFixture.requested{return PaperBatchDFixture.displayName}
        #endif
        return "My notebook"
    }
    private func paperSettingsRow(_ title:String,glyph:String,value:String="",id:String,action:@escaping()->Void)->some View{
        VStack(spacing:0){
            Button(action:action){
                HStack(spacing:12){
                    GrapseePaperIcon(name:glyph,size:20,color:paperPalette.text)
                    PaperCopy(value:title,size:14.8,color:paperPalette.text).fixedSize(horizontal:false,vertical:true)
                    Spacer(minLength:5)
                    if !value.isEmpty{PaperCopy(value:value,size:13,color:paperPalette.secondary).lineLimit(2)}
                    GrapseePaperIcon(name:"ChevronRight",size:16,color:paperPalette.secondary)
                }.frame(minHeight:54).contentShape(Rectangle())
            }.accessibilityIdentifier(id)
            paperOrganizingRule().padding(.leading,34)
        }
    }
    private var paperMorePage:some View{
        let live=paperActiveNotes
        return paperOrganized(header:{PaperBrand(title:"Grapsee More",p:paperPalette,dark:dark,search:{onNavigate(.search)},notifications:{onNavigate(.notifications)},searchID:"more-search")},content:{
            HStack{
                VStack(alignment:.leading,spacing:15){
                    PaperCopy(value:paperLocalProfile,size:28,bold:true,color:paperPalette.text)
                    PaperCopy(value:"\(live.count) notes · \(book.folders.count) folders",size:13,color:paperPalette.secondary)
                }
                Spacer(minLength:5)
                PaperIllustration(name:"paper_k8").frame(width:109,height:95)
            }.padding(.top,12)
            paperPageHeading("Library").padding(.top,22)
            paperSettingsRow("All notes",glyph:"BookOpen",value:String(live.count),id:"paper-more-all-notes"){onNavigate(.allNotes)}
            paperSettingsRow("Pinned & favourites",glyph:"Pin",value:String(live.filter{$0.pinned || $0.favorite}.count),id:"more-favorites"){onNavigate(.favorites)}
            paperSettingsRow("Collections",glyph:"Layers",value:String(book.collections.count),id:"paper-more-collections"){onNavigate(.collections)}
            paperSettingsRow("Templates",glyph:"LayoutTemplate",id:"more-templates"){onNavigate(.templates)}
            paperSettingsRow("Attachments",glyph:"Paperclip",id:"more-attachments"){onNavigate(.attachments)}
            paperSettingsRow("Archive",glyph:"Archive",value:String(book.notes.filter(\.archived).count),id:"more-archive"){onNavigate(.archive)}
            paperSettingsRow("Recently deleted",glyph:"Trash2",value:String(book.deletedNotes.count),id:"paper-more-bin"){onNavigate(.bin)}
            paperSettingsRow("Settings",glyph:"Settings",id:"paper-more-settings"){onNavigate(.settings)}.padding(.top,23)
            paperSettingsRow("Draft widget",glyph:"BookOpen",id:"paper-more-draft-desk"){onNavigate(.draftDesk)}
        },footer:{paperOrganizingRail("More")})
    }
    private var paperAllNotesPage:some View{
        let live=paperOrdered(paperActiveNotes)
        return GeometryReader{viewport in
            // A shorter ordinary viewport needs only three points less row padding.
            // The real note and options controls retain their own 44pt minimum.
            let rowHeight:CGFloat=viewport.size.height<790 && !ampleText ? 71:74
            paperOrganized(header:{PaperBrand(title:"Grapsee Notes",p:paperPalette,dark:dark,search:{onNavigate(.search)},notifications:{onNavigate(.notifications)})},content:{
                paperLibraryHero("All notes",subtitle:"\(live.count) notes · \(book.folders.count) folders",asset:"paper_k0")
                paperOrganizingRule().padding(.top,12)
                paperSortBar().padding(.top,9)
                if grid{
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:22),count:ampleText ? 1:2),spacing:22){ForEach(live){paperBookCard($0)}}
                }else{
                    LazyVStack(spacing:0){ForEach(live){paperOrganizedNoteRow($0,rowHeight:rowHeight)}}
                }
                if live.isEmpty{PaperCopy(value:"No active notes",size:15,color:paperPalette.secondary).padding(.vertical,20)}
            },footer:{paperOrganizingRail("Notes")})
        }
    }
    private var paperCreatePage:some View{
        paperOrganized(header:{
            ZStack{
                PaperCopy(value:"Create",size:17.2,bold:true,color:paperPalette.text)
                HStack{paperIconButton("X",label:"Close Create",id:"paper-create-close",action:onBack);Spacer()}.padding(.leading,8)
            }
        },content:{
            paperLibraryHero("Start a page",subtitle:"New in Grapsee Notes",asset:"paper_k6").padding(.top,18)
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:17),count:ampleText ? 1:2),spacing:17){
                paperCreateTile("New note",description:"Write or paste text",asset:"new_note",width:73,id:"paper-create-note"){onNew(nil)}
                paperCreateTile("Checklist",description:"Keep track of tasks",asset:"checklist",width:58,id:"paper-create-checklist",action:onCreateChecklist)
                paperCreateTile("Scan",description:"Capture a document",asset:"scan",width:49,id:"paper-create-scan",action:onCreateScan)
                paperCreateTile("Draw",description:"Open a blank canvas",asset:"draw",width:74,id:"paper-create-draw",action:onCreateDrawing)
            }.padding(.horizontal,2).padding(.top,39)
            paperSettingsRow("Choose a template",glyph:"LayoutTemplate",id:"paper-create-template"){onNavigate(.templates)}.padding(.top,33)
            paperSettingsRow("Create a folder",glyph:"FolderPlus",id:"paper-create-folder"){onNavigate(.createFolder)}.padding(.top,12)
            paperSettingsRow("Create a tag",glyph:"Tags",id:"paper-create-tag"){onNavigate(.tagForm(nil))}.padding(.top,12)
        },footer:{EmptyView()})
    }
    private func paperCreateTile(_ name:String,description:String,asset:String,width:CGFloat,id:String,action:@escaping()->Void)->some View{
        Button(action:action){
            VStack(spacing:8){
                PaperHomeArt(name:asset,dark:dark).frame(width:width,height:54).padding(.bottom,5)
                PaperCopy(value:name,size:15.8,bold:true,color:paperPalette.text)
                PaperCopy(value:description,size:12,color:paperPalette.secondary).multilineTextAlignment(.center)
            }.padding(10).frame(maxWidth:.infinity,minHeight:148)
                .background(paperPalette.surface,in:RoundedRectangle(cornerRadius:16))
                .overlay(RoundedRectangle(cornerRadius:16).strokeBorder(paperPalette.divider,lineWidth:0.7))
                .contentShape(Rectangle())
        }.accessibilityIdentifier(id)
    }
    private var paperSettingsPage:some View{
        paperOrganized(header:{paperHeader("Settings",back:onBack)},content:{
            Button{paperProfileDraft=paperProfileName;paperSettingsSheet="profile"}label:{
                HStack(spacing:15){
                    PaperIllustration(name:"paper_k7").frame(width:78,height:63)
                    VStack(alignment:.leading,spacing:5){
                        PaperCopy(value:paperLocalProfile,size:19,bold:true,color:paperPalette.text)
                        PaperCopy(value:"Profile and local preferences",size:13,color:paperPalette.secondary)
                    }.frame(maxWidth:.infinity,alignment:.leading)
                    GrapseePaperIcon(name:"ChevronRight",size:17,color:paperPalette.secondary)
                }.frame(minHeight:68).contentShape(Rectangle())
            }.accessibilityIdentifier("paper-settings-profile").padding(.top,19)
            paperPageHeading("Preferences").padding(.top,35)
            paperSettingsRow("Appearance",glyph:"Palette",value:paperAppearanceMode.capitalized,id:"paper-settings-appearance"){onNavigate(.appearance)}
            paperSettingsRow("Editor",glyph:"PenLine",id:"paper-settings-editor"){paperSettingsSheet="editor"}
            paperSettingsRow("Notifications",glyph:"Bell",id:"paper-settings-notifications"){paperSettingsSheet="notifications"}
            paperSettingsRow("Language",glyph:"Languages",value:"English",id:"paper-settings-language"){paperSettingsSheet="language"}
            paperPageHeading("Your notes").padding(.top,24)
            paperSettingsRow("Privacy and security",glyph:"LockKeyhole",id:"paper-settings-privacy"){paperSettingsSheet="privacy"}
            paperSettingsRow("Sync and backup",glyph:"Cloud",id:"paper-settings-backup"){
                guard pageActive,destination == .settings,paperBackupSheet==nil,paperSettingsSheet==nil else{return}
                paperBackupSheet=PaperNotebookBackupSheetRequest()
            }
            paperSettingsRow("Storage",glyph:"HardDrive",value:paperStorageBytes.map{ByteCountFormatter.string(fromByteCount:$0,countStyle:.file)} ?? "Reading…",id:"paper-settings-storage"){paperSettingsSheet="storage"}
            paperSettingsRow("Help and feedback",glyph:"CircleHelp",id:"paper-settings-help"){paperSettingsSheet="help"}.padding(.top,23)
            PaperCopy(value:"Grapsee Notes",size:12,bold:true,color:paperPalette.secondary).frame(maxWidth:.infinity).padding(.top,15)
        },footer:{EmptyView()})
        .task{await readPaperStorage()}
    }
    private func readPaperStorage()async{
        let url=book.store.url
        let bytes=await Task.detached(priority:.utility){()->Int64? in
            let values=try? url.resourceValues(forKeys:[.fileSizeKey])
            return values?.fileSize.map{Int64($0)}
        }.value
        guard !Task.isCancelled else{return};paperStorageBytes=bytes
    }
    private var paperSettingsDetail:some View{
        VStack(alignment:.leading,spacing:16){
            paperHeader((paperSettingsSheet ?? "Settings").capitalized,back:{paperSettingsSheet=nil})
            ScrollView{
                VStack(alignment:.leading,spacing:18){
                    switch paperSettingsSheet{
                    case "profile":
                        PaperCopy(value:"Local profile",size:19,bold:true,color:paperPalette.text)
                        paperOrganizerField("Display name",glyph:"Pencil",value:$paperProfileDraft,id:"paper-profile-name",clear:true)
                        PaperCopy(value:"Your name stays on this device. No account or cloud sign-in is required.",size:14,color:paperPalette.secondary)
                        paperPageButton("Save name",icon:"Check",id:"paper-profile-save",enabled:paperProfileDraft.utf16.count<=120){
                            paperProfileName=paperProfileDraft.trimmingCharacters(in:.whitespacesAndNewlines);paperSettingsSheet=nil
                        }
                    case "editor":
                        Toggle("Animate cursor while idle",isOn:$paperAnimateCursor).tint(paperPalette.primaryFill).accessibilityIdentifier("paper-settings-cursor")
                        PaperCopy(value:"System Reduce Motion always takes priority.",size:13,color:paperPalette.secondary)
                        Picker("Checklist presentation",selection:$paperEditorLayout){
                            Text("Automatic").tag("automatic")
                            Text("Writing view").tag("writing")
                            Text("Checklist view").tag("checklist")
                        }.accessibilityIdentifier("paper-settings-editor-layout")
                    case "notifications":
                        PaperCopy(value:"Local notifications",size:19,bold:true,color:paperPalette.text)
                        PaperCopy(value:"Notifications are requested only when you explicitly save a reminder. Notes and reminder details are stored locally.",size:14,color:paperPalette.secondary)
                        paperSettingsRow("Open device notification settings",glyph:"Bell",id:"paper-settings-open-os-notifications"){
                            if let url=URL(string:UIApplication.openSettingsURLString){UIApplication.shared.open(url)}
                        }
                        Button("View reminders"){paperSettingsSheet=nil;DispatchQueue.main.async{onNavigate(.notifications)}}.frame(minHeight:44)
                    case "language":
                        PaperCopy(value:"English",size:19,bold:true,color:paperPalette.text)
                        PaperCopy(value:"The interface is currently available in English. Date and time formatting follows the device. Notes accept Unicode writing in any supported device keyboard.",size:14,color:paperPalette.secondary)
                        Button("Open device language settings"){if let url=URL(string:UIApplication.openSettingsURLString){UIApplication.shared.open(url)}}.frame(minHeight:44)
                    case "privacy":
                        PaperCopy(value:"Private by design",size:19,bold:true,color:paperPalette.text)
                        PaperCopy(value:"Your notebook, attachments, drawings and local reminders stay on this device. Camera, speech and notifications are used only for the actions you choose. Grapsee does not synchronize your notebook to a cloud account.",size:14,color:paperPalette.secondary)
                    case "storage":
                        PaperCopy(value:"Notebook storage",size:19,bold:true,color:paperPalette.text)
                        PaperCopy(value:paperStorageBytes.map{ByteCountFormatter.string(fromByteCount:$0,countStyle:.file)} ?? "Size unavailable",size:24,bold:true,color:paperPalette.action)
                        PaperCopy(value:"This is the actual saved notebook file, not an estimated total for app caches or separate sidecars.",size:13,color:paperPalette.secondary)
                        PaperCopy(value:"\(book.notes.count) notes · \(book.deletedNotes.count) in Bin · \(book.revisions.count) saved prior versions",size:14,color:paperPalette.text)
                        Button("Review Recently Deleted"){paperSettingsSheet=nil;DispatchQueue.main.async{onNavigate(.bin)}}.frame(minHeight:44)
                        PaperLegacyArtworkSettings(p:paperPalette)
                    default:
                        PaperCopy(value:"Working offline",size:19,bold:true,color:paperPalette.text)
                        PaperCopy(value:"Use the plus button to start a page. Type a slash to find formatting commands. Your notes are saved in the local notebook. If a media import or save fails, review the error before leaving the editor.",size:14,color:paperPalette.secondary)
                    }
                }.padding(.horizontal,22)
            }
        }.background(paperPalette.background.ignoresSafeArea()).buttonStyle(.plain)
    }
    private func paperAppearanceToggle(_ title:String,icon:String,id:String,value:Binding<Bool>,rowSpacing:CGFloat=8)->some View{
        // The whole visible row is the real control, not the native switch's
        // intrinsic 31pt accessibility hit frame.
        Button{value.wrappedValue.toggle()}label:{
            HStack(spacing:rowSpacing){
                GrapseePaperIcon(name:icon,size:20,color:paperPalette.text)
                PaperCopy(value:title,size:14.8,color:paperPalette.text)
                Spacer()
                Toggle(title,isOn:value).labelsHidden().tint(paperPalette.primaryFill)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }.frame(maxWidth:.infinity,minHeight:54,alignment:.leading).contentShape(Rectangle())
        }.accessibilityLabel(title).accessibilityValue(value.wrappedValue ? "1":"0")
            .accessibilityAddTraits(value.wrappedValue ? .isSelected:[])
            .accessibilityIdentifier(id)
    }
    private var paperAppearancePage:some View{
        paperOrganized(header:{paperHeader("Appearance",back:onBack)},content:{
            paperPageHeading("Theme").padding(.top,4)
            HStack(alignment:.top,spacing:18){
                paperThemeChoice(darkMode:false,value:"light",label:"Light")
                paperThemeChoice(darkMode:true,value:"dark",label:"Dark")
            }.padding(.horizontal,13).padding(.top,10)
            HStack(spacing:3){
                ForEach(["light","dark","system"],id:\.self){value in
                    Button{paperAppearanceMode=value}label:{
                        PaperCopy(value:value.capitalized,size:13.5,bold:value==paperAppearanceMode,color:paperPalette.text)
                            .frame(maxWidth:.infinity,minHeight:44).background(value==paperAppearanceMode ? paperPalette.selectedSegment:Color.clear,in:RoundedRectangle(cornerRadius:10)).contentShape(Rectangle())
                    }.accessibilityIdentifier("paper-appearance-mode-"+value).accessibilityAddTraits(value==paperAppearanceMode ? .isSelected:[])
                }
            }.padding(3).background(paperPalette.fill,in:RoundedRectangle(cornerRadius:13)).padding(.top,19)
            HStack{
                GrapseePaperIcon(name:"Type",size:20,color:paperPalette.text)
                PaperCopy(value:"Text size",size:14.8,color:paperPalette.text)
                Spacer()
                Menu{
                    ForEach(PaperTextSizePreference.allCases,id:\.self){value in
                        Button{paperTextSize=value.rawValue}label:{
                            if value==PaperTextSizePreference.resolved(paperTextSize){Label(value.label,systemImage:"checkmark")}
                            else{Text(value.label)}
                        }.accessibilityAddTraits(value==PaperTextSizePreference.resolved(paperTextSize) ? .isSelected:[])
                    }
                }label:{
                    HStack{PaperCopy(value:PaperTextSizePreference.resolved(paperTextSize).label,size:13,color:paperPalette.secondary);GrapseePaperIcon(name:"ChevronDown",size:16,color:paperPalette.secondary)}
                        .frame(minHeight:44).contentShape(Rectangle())
                }.accessibilityIdentifier("paper-appearance-text-size")
            }.frame(minHeight:54).padding(.top,24)
            paperOrganizingRule()
            HStack{
                GrapseePaperIcon(name:"LayoutGrid",size:20,color:paperPalette.text)
                PaperCopy(value:"Default view",size:14.8,color:paperPalette.text)
                Spacer()
                Menu{
                    Button("List"){paperDefaultGrid=false}
                    Button("Grid"){paperDefaultGrid=true}
                }label:{HStack{PaperCopy(value:paperDefaultGrid ? "Grid":"List",size:13,color:paperPalette.secondary);GrapseePaperIcon(name:"ChevronDown",size:16,color:paperPalette.secondary)}.frame(minHeight:44).contentShape(Rectangle())}
                    .accessibilityIdentifier("paper-appearance-default-view")
            }.frame(minHeight:54)
            paperOrganizingRule()
            paperAppearanceToggle("Show covers",icon:"BookImage",id:"paper-appearance-covers",value:$paperShowCovers)
            paperOrganizingRule()
            paperAppearanceToggle("Show illustrations",icon:"Image",id:"paper-appearance-illustrations",value:$paperShowIllustrations)
            paperOrganizingRule()
            HStack{
                PaperCopy(value:"Design system",size:14.8,color:paperPalette.text)
                Spacer()
                Menu{
                    Button("Grapsee Paper"){paperAppearanceStyle="paper"}
                    Button("Original Grapsee"){paperAppearanceStyle="legacy"}
                }label:{HStack{PaperCopy(value:paperAppearanceStyle=="paper" ? "Grapsee Paper":"Original Grapsee",size:13,color:paperPalette.action);GrapseePaperIcon(name:"ChevronDown",size:15,color:paperPalette.secondary)}.frame(minHeight:44).contentShape(Rectangle())}
                    .accessibilityIdentifier("paper-appearance-style")
            }.frame(minHeight:54)
        },footer:{EmptyView()})
    }
    private func paperThemeChoice(darkMode:Bool,value:String,label:String)->some View{
        let preview=GrapseePaperPalette(dark:darkMode)
        let pinned=paperRankedNotes(book.notes,pinned:true,limit:2)
        let recent=paperRankedNotes(book.notes,pinned:false,limit:2)
        let pinnedSummary=pinned.isEmpty ? "No pinned notes":pinned.map(\.displayTitle).joined(separator:", ")
        let recentSummary=recent.isEmpty ? "No recent notes":recent.map(\.displayTitle).joined(separator:", ")
        return Button{paperAppearanceMode=value}label:{
            VStack(spacing:10){
                PaperThemeHomeMiniature(p:preview,greeting:paperHomeDisplayGreeting(paperProfileName),date:paperHomeDisplayDate(),pinned:pinned,recent:recent)
                    .aspectRatio(136.0/302.0,contentMode:.fit).frame(maxWidth:136)
                    .overlay(RoundedRectangle(cornerRadius:13).strokeBorder(paperAppearanceMode==value ? paperPalette.action:paperPalette.divider,lineWidth:paperAppearanceMode==value ? 2:1))
                    .accessibilityHidden(true)
                PaperCopy(value:label,size:14,bold:true,color:paperPalette.text)
            }.frame(maxWidth:.infinity).contentShape(Rectangle())
        }.accessibilityLabel(label+" theme preview")
            .accessibilityValue("Pinned: "+pinnedSummary+"; Recent: "+recentSummary)
            .accessibilityIdentifier("paper-appearance-preview-"+value).accessibilityAddTraits(paperAppearanceMode==value ? .isSelected:[])
    }

    private func paperSelectionHeader(_ title:String)->some View{
        ZStack{
            PaperCopy(value:title,size:17.2,bold:true,color:paperPalette.text).accessibilityAddTraits(.isHeader)
            HStack{
                paperIconButton("ChevronLeft",label:"Back",id:"paper-page-back",action:onBack)
                Spacer()
                Button{
                    paperMultiSelect.toggle();paperSelectedNotes=[]
                }label:{
                    PaperCopy(value:paperMultiSelect ? "Done":"Select",size:15,bold:true,color:paperPalette.action)
                        .frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                }.accessibilityIdentifier("paper-select-mode")
            }.padding(.horizontal,12)
        }
    }
    private func paperSelectNote(_ id:UUID){
        if paperSelectedNotes.contains(id){paperSelectedNotes.remove(id)}
        else{paperSelectedNotes.insert(id)}
    }
    private func paperSelectionIndicator(_ selected:Bool)->some View{
        ZStack{
            RoundedRectangle(cornerRadius:5).strokeBorder(selected ? paperPalette.action:paperPalette.muted,lineWidth:1.3).frame(width:22,height:22)
            if selected{
                RoundedRectangle(cornerRadius:5).fill(paperPalette.primaryFill).frame(width:22,height:22)
                GrapseePaperIcon(name:"Check",size:15,color:paperPalette.onPrimary)
            }
        }.frame(width:44,height:44)
    }
    private func paperArchiveDate(_ note:Note)->String{
        guard let date=note.archivedAt else{return "Archive date not recorded"}
        let formatter=DateFormatter();formatter.setLocalizedDateFormatFromTemplate("d MMMM")
        return "Archived "+formatter.string(from:date)
    }
    private enum PaperArchiveFolderFilter:Equatable{case all,unfiled,folder(String)}
    private var paperArchiveFolderFilterTitle:String{
        switch paperArchiveFolderFilter{
        case .all:return "All folders"
        case .unfiled:return "Unfiled"
        case .folder(let id):return book.folders.first{$0.id==id}?.name ?? "Folder unavailable"
        }
    }
    private func paperArchiveMatchesFolder(_ note:Note)->Bool{
        switch paperArchiveFolderFilter{
        case .all:return true
        case .unfiled:return note.folderId==nil
        case .folder(let id):return book.folders.contains{$0.id==id} && note.folderId==id
        }
    }
    private func paperArchiveFilterOption(_ title:String,value:PaperArchiveFolderFilter,id:String)->some View{
        Button{
            guard value != paperArchiveFolderFilter else{return}
            dismissPaperOrganizerInput();paperArchiveFolderFilter=value
            // An explicitly changed scope must not keep hidden notes selected
            // for accidental bulk restore/trash. No note data changes here.
            if paperMultiSelect{paperSelectedNotes=[]}
        }label:{
            if value==paperArchiveFolderFilter{Label(title,systemImage:"checkmark")}
            else{Text(title)}
        }.accessibilityIdentifier(id).accessibilityAddTraits(value==paperArchiveFolderFilter ? .isSelected:[])
    }
    private var paperArchiveFolderMenu:some View{
        let folders=book.folders.sorted{a,b in
            let comparison=a.name.localizedCaseInsensitiveCompare(b.name)
            return comparison == .orderedSame ? a.id<b.id:comparison == .orderedAscending
        }
        return Menu{
            paperArchiveFilterOption("All folders",value:.all,id:"paper-archive-filter-all")
            paperArchiveFilterOption("Unfiled",value:.unfiled,id:"paper-archive-filter-unfiled")
            ForEach(folders){folder in
                paperArchiveFilterOption(folder.name,value:.folder(folder.id),id:"paper-archive-filter-folder-"+folder.id)
            }
        }label:{
            GrapseePaperIcon(name:"SlidersHorizontal",size:20,color:paperArchiveFolderFilter == .all ? paperPalette.secondary:paperPalette.action)
                .frame(width:44,height:44).contentShape(Rectangle())
        }.accessibilityIdentifier("paper-archive-filter").accessibilityLabel("Filter archive by folder")
            .accessibilityValue(paperArchiveFolderFilterTitle).accessibilityHint(paperMultiSelect ? "Changing the folder filter clears current selection.":"Choose which folder's archived notes to show.")
    }
    private var paperArchivePage:some View{
        GeometryReader{viewport in
            // Shorter ordinary safe viewports need only less row padding.
            // Actual rows and their independent menu retain full hit areas.
            paperArchivePageContent(rowHeight:viewport.size.height<790 && !ampleText ? 70:74)
        }
    }
    private func paperArchivePageContent(rowHeight:CGFloat)->some View{
        let all=book.notes.filter(\.archived)
        let matching=all.filter{paperArchiveMatchesFolder($0) && paperContains($0.displayTitle+" "+searchableNoteText($0),query)}
        let visible=paperOrdered(matching,archiveDates:true)
        let selected=all.filter{paperSelectedNotes.contains($0.id)}
        let filtered=paperArchiveFolderFilter != .all || !query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
        let count=filtered ? "\(visible.count) of \(all.count) notes":"\(all.count) notes"
        return paperOrganized(header:{paperSelectionHeader("Archive")},content:{
            paperLibraryHero("Archived notes",subtitle:count,asset:"paper_k4").padding(.top,8)
            HStack(spacing:0){
                paperOrganizerField("Search archive",glyph:"Search",value:$query,id:"paper-archive-search",clear:true)
                paperArchiveFolderMenu
            }.padding(.top,16)
            paperSortBar(archiveDates:true).padding(.top,19)
            if grid && !paperMultiSelect{
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:22),count:ampleText ? 1:2),spacing:20){
                    ForEach(visible){note in
                        Button{onRead(note)}label:{
                            VStack(alignment:.leading,spacing:5){
                                PaperNoteArtwork(note:note,dark:dark).aspectRatio(160.0/177.0,contentMode:.fit).clipShape(RoundedRectangle(cornerRadius:11))
                                PaperCopy(value:note.displayTitle,size:14.4,bold:true,color:paperPalette.text)
                                PaperCopy(value:paperArchiveDate(note),size:11.7,color:paperPalette.secondary)
                            }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                        }.accessibilityIdentifier("paper-archived-"+note.id.uuidString)
                    }
                }
            }else{
                LazyVStack(spacing:0){ForEach(visible){note in paperArchiveRow(note,rowHeight:rowHeight)}}
            }
            if visible.isEmpty{PaperCopy(value:all.isEmpty ? "No archived notes":"No matching archived notes",size:14,color:paperPalette.secondary).padding(.vertical,24)}
        },footer:{
            if paperMultiSelect{
                HStack(spacing:12){
                    Button{paperArchiveDeleteSelection=selected;paperArchiveDeleteConfirm=true}label:{
                        PaperCopy(value:"Move to Bin",size:14,bold:true,color:paperPalette.destructive).frame(maxWidth:.infinity,minHeight:44).contentShape(Rectangle())
                    }.disabled(selected.isEmpty).accessibilityIdentifier("paper-archive-trash-selected")
                    Button{
                        run("Restoring notes…",{try await onArchiveRestore(selected)},onSuccess:{paperSelectedNotes=[];paperMultiSelect=false})
                    }label:{PaperCopy(value:"Restore \(selected.count)",size:14,bold:true,color:paperPalette.onPrimary).frame(maxWidth:.infinity,minHeight:44).background(paperPalette.primaryFill,in:RoundedRectangle(cornerRadius:13))}
                        .disabled(selected.isEmpty).accessibilityIdentifier("paper-archive-restore-selected")
                }.padding(.horizontal,22).padding(.vertical,5)
            }
            paperOrganizingRail("More")
        })
    }
    private func paperArchiveRow(_ note:Note,rowHeight:CGFloat)->some View{
        VStack(spacing:0){
            HStack(spacing:10){
                Button{
                    if paperMultiSelect{paperSelectNote(note.id)}else{onRead(note)}
                }label:{
                    HStack(spacing:14){
                        paperThumbnail(note,width:55,height:44)
                        VStack(alignment:.leading,spacing:3){
                            PaperCopy(value:note.displayTitle,size:14.8,bold:true,color:paperPalette.text)
                            PaperCopy(value:paperArchiveDate(note),size:12.3,color:paperPalette.secondary)
                        }.frame(maxWidth:.infinity,alignment:.leading)
                        if paperMultiSelect{paperSelectionIndicator(paperSelectedNotes.contains(note.id))}
                    }.frame(minHeight:rowHeight).contentShape(Rectangle())
                }.accessibilityIdentifier("paper-archived-"+note.id.uuidString)
                    .accessibilityAddTraits(paperMultiSelect && paperSelectedNotes.contains(note.id) ? .isSelected:[])
                if !paperMultiSelect{
                    Menu{
                        Button("Open note"){onRead(note)}
                        Button("Restore note"){run("Restoring note…"){try await onArchiveRestore([note])}}
                        Button("Move to Bin",role:.destructive){paperArchiveDeleteSelection=[note];paperArchiveDeleteConfirm=true}
                    }label:{paperDots(paperPalette.text).frame(width:44,height:44).contentShape(Rectangle())}
                        .accessibilityIdentifier("paper-archive-options-"+note.id.uuidString)
                }
            }
            paperOrganizingRule().padding(.leading,69)
        }
    }
    private func paperTrashAssociationsValid(_ item:DeletedNote)->Bool{
        let note=item.note
        return (note.folderId==nil || book.folders.contains{$0.id==note.folderId}) &&
            Set(note.tags).isSubset(of:Set(book.tags.map(\.id)))
    }
    private func paperTrashStatus(_ item:DeletedNote)->String{
        let days=max(0,Calendar.current.dateComponents([.day],from:item.deletedAt,to:paperClock).day ?? 0)
        return days>=30 ? "Eligible for cleanup":"\(30-days) days until cleanup eligibility"
    }
    private func paperRestoreTrashItem(_ item:DeletedNote){
        if paperTrashAssociationsValid(item){run("Restoring note…"){try await onRestoreTrash(item,false,nil,nil)}}
        else{
            paperBinFolder=item.note.folderId.flatMap{id in book.folders.contains(where:{$0.id==id}) ? id:nil}
            paperBinTags=Set(item.note.tags).intersection(Set(book.tags.map(\.id)))
            paperBinRemap=item
        }
    }
    private var paperBinPage:some View{
        let items=book.deletedNotes.sorted{a,b in order==1 ? a.deletedAt<b.deletedAt:a.deletedAt>b.deletedAt}
        let selected=paperMultiSelect ? items.filter{paperSelectedNotes.contains($0.id)}:items
        let canRestore = !selected.isEmpty && selected.allSatisfy(paperTrashAssociationsValid)
        return paperOrganized(header:{paperSelectionHeader("Bin")},content:{
            VStack(spacing:14){
                PaperIllustration(name:"paper_k4").frame(width:126,height:94)
                PaperCopy(value:"Recently deleted",size:23,bold:true,color:paperPalette.text)
                PaperCopy(value:"Notes remain recoverable here. After 30 days they are marked eligible for cleanup; nothing is deleted automatically.",size:13.3,color:paperPalette.secondary).multilineTextAlignment(.center)
            }.frame(maxWidth:.infinity).padding(.top,21).padding(.bottom,23)
            paperOrganizingRule()
            paperPageHeading("\(items.count) notes",actionIcon:"ArrowDownWideNarrow",actionLabel:order==1 ? "Newest first":"Oldest first",id:"paper-bin-sort",action:{order=order==1 ? 0:1}).padding(.top,13)
            LazyVStack(spacing:0){ForEach(items){paperBinRow($0)}}
            if items.isEmpty{PaperCopy(value:"Nothing in the Bin",size:15,color:paperPalette.secondary).padding(.vertical,22)}
            if !selected.isEmpty && !canRestore{
                PaperCopy(value:"Some original folders or tags are missing. Restore those notes individually and choose their destination.",size:12,color:paperPalette.secondary).padding(.vertical,12)
            }
        },footer:{
            VStack(spacing:0){
                Button{
                    let expected=selected
                    run("Restoring notes…",{
                        if paperMultiSelect{try await onRestoreTrashSelection(expected)}
                        else{try await onRestoreTrashAll(expected)}
                    },onSuccess:{paperSelectedNotes=[];paperMultiSelect=false})
                }label:{
                    HStack(spacing:9){
                        GrapseePaperIcon(name:"RotateCcw",size:19,color:paperPalette.action)
                        PaperCopy(value:paperMultiSelect ? "Restore selected":"Restore all",size:15,bold:true,color:paperPalette.action)
                    }.frame(maxWidth:.infinity,minHeight:49).background(paperPalette.tint,in:RoundedRectangle(cornerRadius:15)).contentShape(Rectangle())
                }.disabled(!canRestore).opacity(canRestore ? 1:0.5).accessibilityIdentifier("paper-bin-restore-all")
                Button{
                    paperPurgeSelection=selected;paperPurgeConfirm=true
                }label:{
                    PaperCopy(value:paperMultiSelect ? "Delete selected permanently":"Delete all permanently",size:13.5,bold:true,color:paperPalette.destructive).frame(maxWidth:.infinity,minHeight:44).contentShape(Rectangle())
                }.disabled(selected.isEmpty).accessibilityIdentifier("paper-bin-delete-all")
            }.padding(.horizontal,22).padding(.top,6)
        })
    }
    private func paperBinRow(_ item:DeletedNote)->some View{
        VStack(spacing:0){
            HStack(spacing:11){
                Button{
                    if paperMultiSelect{paperSelectNote(item.id)}else{paperRestoreTrashItem(item)}
                }label:{
                    HStack(spacing:14){
                        paperThumbnail(item.note,width:55,height:44)
                        VStack(alignment:.leading,spacing:3){
                            PaperCopy(value:item.note.displayTitle,size:14.8,bold:true,color:paperPalette.text)
                            PaperCopy(value:paperTrashStatus(item),size:12.3,color:paperPalette.secondary)
                        }.frame(maxWidth:.infinity,alignment:.leading)
                        if paperMultiSelect{paperSelectionIndicator(paperSelectedNotes.contains(item.id))}
                    }.frame(minHeight:79).contentShape(Rectangle())
                }.accessibilityIdentifier("paper-bin-note-"+item.id.uuidString)
                    .accessibilityHint(paperMultiSelect ? "Select deleted note":"Restore deleted note")
                    .accessibilityAddTraits(paperMultiSelect && paperSelectedNotes.contains(item.id) ? .isSelected:[])
                if !paperMultiSelect{
                    paperIconButton("RotateCcw",label:"Restore "+item.note.displayTitle,id:"paper-bin-restore-"+item.id.uuidString,color:paperPalette.action){paperRestoreTrashItem(item)}
                        .contextMenu{Button("Permanently delete",role:.destructive){paperPurgeSelection=[item];paperPurgeConfirm=true}}
                }
            }
            paperOrganizingRule().padding(.leading,69)
        }
    }
    private func paperBinRemapSheet(_ item:DeletedNote)->some View{
        VStack(alignment:.leading,spacing:15){
            paperHeader("Restore note",back:{paperBinRemap=nil})
            PaperCopy(value:item.note.displayTitle,size:20,bold:true,color:paperPalette.text)
            PaperCopy(value:"The original folder or some tags no longer exist. Choose a valid folder and tags before restoring this exact note and its files.",size:14,color:paperPalette.secondary)
            ScrollView{
                VStack(alignment:.leading,spacing:12){
                    PaperCopy(value:"Folder",size:17,bold:true,color:paperPalette.text)
                    Button{
                        paperBinFolder=nil
                    }label:{
                        HStack{PaperCopy(value:"No folder",size:15,color:paperPalette.text);Spacer();if paperBinFolder==nil{GrapseePaperIcon(name:"Check",size:17,color:paperPalette.action)}}
                            .frame(minHeight:44).contentShape(Rectangle())
                    }.accessibilityIdentifier("paper-bin-remap-unfiled")
                    ForEach(book.folders){folder in
                        Button{paperBinFolder=folder.id}label:{
                            HStack{PaperCopy(value:folder.name,size:15,color:paperPalette.text);Spacer();if paperBinFolder==folder.id{GrapseePaperIcon(name:"Check",size:17,color:paperPalette.action)}}
                                .frame(minHeight:44).contentShape(Rectangle())
                        }.accessibilityIdentifier("paper-bin-remap-folder-"+folder.id)
                    }
                    PaperCopy(value:"Tags",size:17,bold:true,color:paperPalette.text).padding(.top,8)
                    ForEach(book.tags){tag in
                        Button{
                            if paperBinTags.contains(tag.id){paperBinTags.remove(tag.id)}else{paperBinTags.insert(tag.id)}
                        }label:{HStack{PaperCopy(value:tag.name,size:15,color:paperPalette.text);Spacer();paperSelectionIndicator(paperBinTags.contains(tag.id))}.frame(minHeight:44).contentShape(Rectangle())}
                            .accessibilityAddTraits(paperBinTags.contains(tag.id) ? .isSelected:[])
                    }
                }
            }
            Button{
                let target=paperBinFolder,tags=Array(paperBinTags).sorted()
                run("Restoring note…",{try await onRestoreTrash(item,true,target,tags)},onSuccess:{paperBinRemap=nil})
            }label:{
                PaperCopy(value:"Restore to selected folder and tags",size:15,bold:true,color:paperPalette.onPrimary)
                    .frame(maxWidth:.infinity,minHeight:49).background(paperPalette.primaryFill,in:RoundedRectangle(cornerRadius:15))
            }.accessibilityIdentifier("paper-bin-remap-confirm")
        }.padding(22).background(paperPalette.background.ignoresSafeArea()).buttonStyle(.plain).disabled(pageMutationBusy)
    }
    private func paperVersionHistory(_ id:UUID)->some View{
        GeometryReader{viewport in
            paperVersionHistoryContent(id,short:viewport.size.height<790 && !ampleText)
        }
    }
    private func paperVersionHistoryContent(_ id:UUID,short:Bool)->some View{
        let rowHeight:CGFloat=short ? 49:55
        let current=book.notes.first{$0.id==id}
        let versions=book.revisions.filter{$0.noteId==id}.sorted{$0.capturedAt>$1.capturedAt}
        let selected=versions.first{$0.id==paperSelectedRevision}
        return paperOrganized(header:{paperHeader("Version history",back:onBack)},content:{
            if let current{
                PaperCopy(value:current.displayTitle,size:23,bold:true,color:paperPalette.text).padding(.top,18)
                PaperCopy(value:"\(versions.count+1) saved versions including current",size:13,color:paperPalette.secondary).padding(.top,9)
                VStack(alignment:.leading,spacing:13){
                    let preview=selected?.note ?? current
                    PaperCopy(value:preview.displayTitle,size:18,bold:true,color:paperPalette.text)
                    let text=visibleNoteBody(preview)
                    PaperCopy(value:text.isEmpty ? "No written text":text,size:14,color:paperPalette.text).lineLimit(5)
                    PaperCopy(value:"\(preview.attachments.count) attachments",size:12,color:paperPalette.secondary)
                    paperOrganizingRule()
                    if selected != nil{
                        paperSettingsRow("Compare with current",glyph:"GitCompareArrows",id:"paper-version-compare"){paperCompareVersion=true}
                    }
                }.padding(16).frame(maxWidth:.infinity,minHeight:218,alignment:.leading).background(paperPalette.surface,in:RoundedRectangle(cornerRadius:16))
                    .overlay(RoundedRectangle(cornerRadius:16).strokeBorder(paperPalette.divider,lineWidth:0.7)).padding(.top,24)
                paperPageHeading("Versions").padding(.top,short ? 14:24)
                paperVersionRow(title:paperNotebookDate(current.updatedAt),detail:"Current",selected:paperSelectedRevision==nil,id:"paper-version-current",rowHeight:rowHeight){paperSelectedRevision=nil}
                ForEach(versions){revision in
                    paperVersionRow(title:paperNotebookDate(revision.capturedAt),detail:"Saved version",selected:paperSelectedRevision==revision.id,id:"paper-version-"+revision.id.uuidString,rowHeight:rowHeight){paperSelectedRevision=revision.id}
                }
                // Restore stays in the reference's fixed primary footer.
                // Keep actual selected-version deletion reachable below the
                // real timeline rather than covering its oldest rows.
                if let selected{paperVersionDeleteButton(selected)}
                if versions.isEmpty{PaperCopy(value:"Previous versions appear after real edits are saved.",size:13,color:paperPalette.secondary).padding(.vertical,10)}
            }else{PaperCopy(value:"This note no longer exists.",size:14,color:paperPalette.secondary)}
        },footer:{
            if let current,let selected{
                paperPageButton("Restore this version",icon:"RotateCcw",id:"paper-version-restore"){
                    paperRestoreVersionConfirm=true
                }
                .confirmationDialog("Restore selected version?",isPresented:$paperRestoreVersionConfirm,titleVisibility:.visible){
                        Button("Restore version"){run("Restoring version…",{try await onRestoreVersion(current,selected)},onSuccess:{paperSelectedRevision=nil})}
                        Button("Cancel",role:.cancel){}
                    }message:{Text("The current content is kept as another version. The note's current location and organization are preserved.")}
            }
        })
    }
    private func paperVersionDeleteButton(_ selected:NoteRevision)->some View{
        Button(role:.destructive){paperRemoveVersionConfirm=true}label:{
            Text("Delete this saved version")
                .font(GrapseePaperTypography.font(12,bold:true)).foregroundStyle(paperPalette.destructive)
                .frame(maxWidth:.infinity,minHeight:44).contentShape(Rectangle())
        }.accessibilityIdentifier("paper-version-delete")
            .confirmationDialog("Delete only this saved version?",isPresented:$paperRemoveVersionConfirm,titleVisibility:.visible){
                Button("Delete version",role:.destructive){run("Deleting saved version…",{try await onDeleteVersion(selected)},onSuccess:{paperSelectedRevision=nil})}
                Button("Cancel",role:.cancel){}
            }
    }
    private func paperVersionRow(title:String,detail:String,selected:Bool,id:String,rowHeight:CGFloat,action:@escaping()->Void)->some View{
        Button(action:action){
            HStack(spacing:13){
                Circle().strokeBorder(selected ? paperPalette.action:paperPalette.divider,lineWidth:1.4)
                    .background(selected ? Circle().fill(paperPalette.primaryFill):Circle().fill(paperPalette.surface)).frame(width:15,height:15).padding(.horizontal,8)
                PaperCopy(value:title,size:14,bold:selected,color:paperPalette.text)
                Spacer(minLength:3)
                if selected{GrapseePaperIcon(name:"Check",size:19,color:paperPalette.action)}
                else{PaperCopy(value:detail,size:12,color:paperPalette.secondary)}
            }.frame(minHeight:rowHeight).contentShape(Rectangle())
        }.accessibilityIdentifier(id).accessibilityAddTraits(selected ? .isSelected:[])
    }
    private var paperComparisonSheet:some View{
        VStack(spacing:0){
            paperHeader("Compare versions",back:{paperCompareVersion=false})
            ScrollView{
                if case .versions(let id)=destination,let note=book.notes.first(where:{$0.id==id}),
                   let selected=book.revisions.first(where:{$0.id==paperSelectedRevision && $0.noteId==id}){
                    VStack(alignment:.leading,spacing:15){
                        paperComparisonBlock("Saved version",note:selected.note)
                        paperOrganizingRule()
                        paperComparisonBlock("Current version",note:note)
                    }.padding(22)
                }
            }
        }.background(paperPalette.background.ignoresSafeArea())
    }
    private func paperComparisonBlock(_ title:String,note:Note)->some View{
        VStack(alignment:.leading,spacing:8){
            PaperCopy(value:title,size:18,bold:true,color:paperPalette.action)
            PaperCopy(value:note.displayTitle,size:19,bold:true,color:paperPalette.text)
            PaperCopy(value:visibleNoteBody(note),size:15,color:paperPalette.text)
            if !note.attachments.isEmpty{
                PaperCopy(value:"Attachments",size:14,bold:true,color:paperPalette.text)
                ForEach(note.attachments){file in PaperCopy(value:file.name,size:13,color:paperPalette.secondary)}
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    private var paperNotificationsPage:some View{
        VStack(spacing:0){
            if let context=paperReminderUI{
                PaperReminderCenter(context:context,close:onBack,open:context.openNote,dedicated:true,settings:{paperSettingsSheet="notifications"})
            }else{
                paperHeader("Notifications",back:onBack)
                PaperCopy(value:"Local reminders are unavailable for this notebook.",size:15,color:paperPalette.secondary).padding(22)
                Spacer()
            }
            paperOrganizingRail("Notes")
        }.background(paperPalette.background.ignoresSafeArea())
            .accessibilityElement(children:.contain).accessibilityIdentifier(pageIdentifier)
    }
    @ViewBuilder private func paperReminderPage(_ id:UUID)->some View{
        if let note=book.notes.first(where:{$0.id==id}){
            PaperSavedReminderPage(note:note,folder:paperFolderName(note.folderId),service:paperReminderUI?.service,close:onBack)
        }else{
            paperOrganized(header:{paperHeader("Reminder",back:onBack)},content:{PaperCopy(value:"This note no longer exists.",size:15,color:paperPalette.secondary)},footer:{EmptyView()})
        }
    }
    private var scenery: some View {
        Canvas { context,size in
            let art = context.resolve(Image(prefix + scene))
            guard size.width>0,size.height>0 else{return}
            let widthScale=size.width/934
            let fit=min(widthScale,size.height/1684)
            let lift=min(42*fit,max(0,size.height-1684*widthScale)*0.24)
            // Expanded scenes have cottages extending below y330 and lamps
            // starting above y1180. Preserve both with independent clear bands.
            func pixel(_ y:CGFloat)->CGFloat {(y*pixels).rounded()/pixels}
            let source:[CGFloat]=[0,500,1100,1480,1684]
            let dest:[CGFloat]=[0,pixel(500*fit),pixel(size.height-584*fit-lift),
                pixel(size.height-204*fit-lift),size.height]
            for index in 0..<4 {
                let h = dest[index+1] - dest[index]
                guard h > 0 else { continue }
                var layer = context
                layer.clip(to: Path(CGRect(x:0,y:dest[index],width:size.width,height:h)),style:FillStyle(antialiased:false))
                let sy = h / (source[index+1] - source[index])
                layer.draw(art,in:CGRect(x:0,y:dest[index]-source[index]*sy,width:size.width,height:1684*sy))
            }
        }.ignoresSafeArea().accessibilityHidden(true).allowsHitTesting(false)
    }
    @ViewBuilder private func page(_ u: CGFloat) -> some View {
        switch destination {
        case .createFolder: createFolder(u)
        case .search: searchPage(u)
        case .tags: tagsContent(u)
        case .collection(let id): collection(id,u)
        case .favorites: favorites(u)
        case .detail(let id): detail(id,u)
        case .more: moreContent(u)
        case .collections,.tagForm,.collectionForm,.moveNote,.attachments,.templates,.archive,.bin,.versions,.notifications,.settings,.appearance,.reminder,.allNotes,.create,.draftDesk: paperOrganizingPage
        }
    }
    private func text(_ value: String, _ size: CGFloat, _ u: CGFloat, serif: Bool = false, bold: Bool = false) -> Text {
        Text(value).font(serif ? .custom(bold ? "Georgia-Bold" : "Georgia", fixedSize:max(10,size*u)*typeMultiplier) : .system(size:max(10,size*u)*typeMultiplier,weight:bold ? .semibold : .regular))
    }
    private func plate(_ radius: CGFloat, _ selected: Bool = false) -> some View {
        RoundedRectangle(cornerRadius: radius).fill(selected ? (dark ? rgb(0x594626) : rgb(0x697844)) : fill)
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(gold.opacity(selected ? 1 : 0.38), lineWidth: selected ? 1.5 : 0.8))
            .shadow(color: (dark ? .black : rgb(0xb5a58c)).opacity(0.14), radius: 3, y: 2)
    }
    private func cardPlate(_ radius:CGFloat)->some View {
        RoundedRectangle(cornerRadius:radius)
            .fill(LinearGradient(colors:dark ? [rgb(0x16222c),rgb(0x0d1821)] : [rgb(0xfff8ee),rgb(0xf8ede1)],startPoint:.topLeading,endPoint:.bottomTrailing))
            .overlay(RoundedRectangle(cornerRadius:radius).stroke(dark ? rgb(0x80796a).opacity(0.58) : Color.white.opacity(0.96),lineWidth:0.9))
            .shadow(color:(dark ? .black : rgb(0xa88d6c)).opacity(0.18),radius:3,y:2)
    }
    private func symbol(_ name: String, _ u: CGFloat, _ size: CGFloat = 31) -> some View {
        Image(systemName:name).font(.system(size:max(12,size*u), weight:.regular))
    }
    private func actionMaterial(_ selected:Bool,pressed:Bool=false)->some View{
        let colors:[Color]=selected ? (dark ? [rgb(0x625037),rgb(0x392e23)] : [rgb(0x69733e),rgb(0x454d29)]) : (dark ? [fill,rgb(0x101c29)]:[fill,rgb(0xefe3d1)])
        return Capsule().fill(LinearGradient(colors:pressed ? Array(colors.reversed()):colors,startPoint:.top,endPoint:.bottom))
            .overlay(Capsule().strokeBorder(gold.opacity(0.80),lineWidth:0.8))
    }
    private func circle(_ symbolName: String, _ u: CGFloat, _ label: String, action: @escaping () -> Void) -> some View {
        // One unmistakable actual SF Symbol and an independent real
        // 44-point touch target, not a painted navigation crop.
        let face=max(30,min(46,70*u))
        return Button(action:action){
            Image(systemName:symbolName).font(.system(size:19,weight:.medium)).foregroundStyle(ink)
                .frame(width:face,height:face).background(actionMaterial(false))
                .frame(minWidth:44,minHeight:44).contentShape(Rectangle())
        }.buttonStyle(ExpandedPressStyle()).accessibilityLabel(label)
    }
    private func header(_ title: String, _ subtitle: String, _ u: CGFloat, leading: String? = nil, trailing: String? = nil, action: (() -> Void)? = nil) -> some View {
        let collectionHeader=pageIdentifier=="expanded-collection"
        let titleInset:CGFloat=create ? 85 : pageIdentifier=="expanded-search" ? 38 : pageIdentifier=="expanded-tags" ? 24 : 0
        let iconWidth:CGFloat=collectionHeader ? 56 : favoritesPage ? 48 : 39
        let iconGap:CGFloat=collectionHeader ? 38 : favoritesPage ? 11 : 10
        return VStack(alignment:.leading,spacing: 7*u) {
            HStack {
                circle("arrow.left",u,"Back",action:onBack).disabled(create && folderSaving).accessibilityIdentifier("expanded-back")
                Image(prefix + "leaf").resizable().scaledToFit().frame(width:49*u,height:63*u).accessibilityHidden(true)
                text("Grapsee Notes",30,u,serif:true).lineLimit(1).minimumScaleFactor(0.55)
                Spacer(minLength:0)
                if case .search=destination {searchOptions(u)}
                else if let trailing = trailing, let action = action { circle(trailing,u,trailing=="magnifyingglass" ? "Search" : trailing=="pencil" ? "Edit note" : trailing=="questionmark.circle" ? "Create folder help" : "Search sort",action:action).accessibilityIdentifier(trailing=="pencil" ? "detail-edit" : "expanded-options") }
                if tagsPage || favoritesPage {
                    circle("bell",u,"Notifications, unavailable"){}.disabled(true).accessibilityHint("Not available in this version").accessibilityIdentifier("expanded-notifications")
                }
            }
            HStack(spacing:iconGap*u) {
                if let leading = leading { symbol(leading,u,iconWidth).foregroundColor(gold).frame(width:iconWidth*u) }
                text(title,title.count > 22 ? 46 : (create ? 65 : pageIdentifier=="expanded-search" ? 65 : 55),u,serif:true,bold:true).lineLimit(ampleText ? nil:2).minimumScaleFactor(0.84).fixedSize(horizontal:false,vertical:true).accessibilityAddTraits(.isHeader).accessibilityIdentifier(pageIdentifier)
            }.frame(maxWidth:collectionHeader && !ampleText ? 620*u : .infinity,alignment:.leading).padding(.leading,titleInset*u)
            if !subtitle.isEmpty {text(subtitle,23,u).foregroundColor(muted).frame(maxWidth:collectionHeader && !ampleText ? 530*u : .infinity,alignment:.leading).padding(.leading,titleInset*u)}
            if create {
                HStack(spacing:0){Rectangle().fill(gold).frame(width:67*u,height:max(1,2*u));Image(systemName:"diamond.fill").font(.system(size:11*u)).foregroundColor(gold);Rectangle().fill(gold.opacity(0.65)).frame(width:67*u,height:max(1,2*u))}.padding(.leading,titleInset*u).padding(.top,4*u)
            } else {
                Capsule().fill(LinearGradient(colors:[gold,rgb(0xdba244)],startPoint:.leading,endPoint:.trailing)).frame(width:86*u,height:6*u).padding(.leading,titleInset*u).padding(.top,4*u)
            }
        }
    }
    private func section(_ label: String, _ glyph: String, _ u: CGFloat, trailing: String? = nil, action: (() -> Void)? = nil) -> some View {
        HStack(spacing:(create ? 22:12)*u) {
            symbol(glyph,u,31).foregroundColor(gold).frame(width:31*u)
            text(label,31,u,serif:true,bold:true)
            Spacer()
            if let trailing = trailing, let action = action { Button(action:action) { HStack(spacing:10*u){text(trailing,22,u).foregroundColor(muted);if trailing=="Manage"{symbol("arrow.right",u,24)}} }.buttonStyle(.plain).accessibilityIdentifier(label.hasPrefix("Smart Collections") ? "add-collection" : label.hasPrefix("Attachments") ? "detail-add-attachment" : label.hasPrefix("My Tags") ? "manage-tags" : label=="Recent Searches" ? "search-clear-history" : "section-action") }
        }.padding(.leading,create ? 20*u:0)
    }
    private func chip(_ label: String, _ glyph: String, _ u: CGFloat, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action:action) {
            HStack(spacing:7*u) { if !glyph.isEmpty { symbol(glyph,u,24) }; text(label,23,u).lineLimit(ampleText ? 2:1).minimumScaleFactor(0.75) }
                .padding(.horizontal,12*u).frame(maxWidth:.infinity).frame(minHeight:ampleText ? max(48,65*u):65*u).foregroundColor(active ? (dark ? rgb(0xffe0a1) : .white) : ink)
                .background { ExpandedFinish(asset:prefix+"folder_finishes",rect:active ? CGRect(x:200,y:142,width:216,height:76) : CGRect(x:420,y:142,width:190,height:74)) }
        }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
    }
    private func rail(_ u: CGFloat) -> some View {
        HStack(spacing:0) {
            railButton("Notes","house",u,!tagsPage && !morePage)
            railButton("Folders","folder",u,false)
            railButton("Tags","tag",u,tagsPage)
            railButton("More","square.grid.2x2",u,morePage)
        }.padding(.horizontal,22*u).padding(.vertical,11*u).frame(height:ampleText ? max(78,railUnits*u):railUnits*u).background { ExpandedFinish(asset:prefix+"folder_finishes",rect:CGRect(x:0,y:0,width:820,height:138)) }
    }
    private func railButton(_ title:String,_ glyph:String,_ u:CGFloat,_ selected:Bool) -> some View {
        Button { onRoot(title) } label: {
            VStack(spacing:8*u) { symbol(selected && title=="Notes" ? "house.fill" : selected && title=="Tags" ? "tag.fill" : glyph,u,39); text(title,23,u) }
                .frame(maxWidth:.infinity).frame(height:ampleText ? max(58,(railUnits-22)*u):(railUnits-22)*u)
                .foregroundColor(selected ? (dark ? rgb(0xffdfa5) : .white) : ink)
                .background { if selected { ExpandedFinish(asset:prefix+"folder_finishes",rect:CGRect(x:0,y:142,width:196,height:112)) } }
        }.buttonStyle(.plain).accessibilityIdentifier("tab-"+title.lowercased()).accessibilityAddTraits(selected ? .isSelected : [])
    }
    private func moreContent(_ u:CGFloat)->some View {
        VStack(alignment:.leading,spacing:20*u) {
            header("More","Explore your notes and collections.",u,trailing:"magnifyingglass"){onNavigate(.search)}
            simpleRow("Pinned & Favorite Notes","Your pinned and starred notes","star",u){onNavigate(.favorites)}.accessibilityIdentifier("more-favorites")
            simpleRow("Settings","Appearance and local preferences","gearshape",u){onNavigate(.settings)}
            if paper{
                simpleRow("Collections","Open your smart collection library","square.3.layers.3d",u){onNavigate(.collections)}
                simpleRow("Templates","Browse and use editable templates","doc.on.doc",u){onNavigate(.templates)}.accessibilityIdentifier("more-templates")
                simpleRow("Attachments","Browse your private attached files","paperclip",u){onNavigate(.attachments)}.accessibilityIdentifier("more-attachments")
            }
            simpleRow("Search","Find notes, folders and tags","magnifyingglass",u){onNavigate(.search)}
                .accessibilityIdentifier("more-search")
            simpleRow("Tags & Smart Collections","Organise your notes by tag or rule","tag",u){onNavigate(.tags)}
                .accessibilityIdentifier("more-tags")
            simpleRow("Archive","Your archived notes","archivebox",u){onNavigate(.collection("archived"))}
                .accessibilityIdentifier("more-archive")
            simpleRow("Folders","Browse your folders","folder",u){onOpenFolderLibrary()}
                .accessibilityIdentifier("more-folders")
            simpleRow("Create Folder","Make a new folder","folder.badge.plus",u){onNavigate(.createFolder)}
                .accessibilityIdentifier("more-create-folder")
            simpleRow("New Note","Create a note","square.and.pencil",u){onNew(nil)}
                .accessibilityIdentifier("more-new-note")
        }
    }
    /// A deliberate single operation is accepted exactly once. Neither a
    /// stale row nor a second tap can race the first disk transaction.
    private func run(_ work:@escaping ()async throws->Void){run("Updating…",work,onSuccess:{})}
    private func run(_ label:String,_ work:@escaping ()async throws->Void){run(label,work,onSuccess:{})}
    private func run(_ label:String,_ work:@escaping ()async throws->Void,onSuccess:@escaping()->Void) {
        let originSheet=sheet
        guard (pageActive || originSheet != nil),!pageMutationBusy,!folderSaving,!sheetSaving else{return}
        pageMutationBusy=true;mutationLabel=label;sheetError=""
        Task { @MainActor in
            defer{pageMutationBusy=false}
            do {
                try await work()
                if sheet==originSheet,(pageActive || originSheet != nil){onSuccess()}
            }catch{
                let message=(error as? NotesError) == .changedOnDisk
                    ? "This item changed. Review its latest contents and try again."
                    : "The requested change was not saved. Your existing notes were kept."
                if sheet==originSheet,originSheet != nil{sheetError=message}
                else if pageActive{self.error=message;showError=true}
            }
        }
    }
    private func rememberThenOpen(_ query:String,_ action:@escaping()->Void) {
        let value=query.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !pageMutationBusy else{return}
        if value.isEmpty{action();return}
        run("Saving search…",{try await onRememberSearch(value)},onSuccess:action)
    }
    private func illustration(_ index: Int, _ u: CGFloat,wide:Bool=false,custom:NoteCoverImage?=nil,paperIndex:Int?=nil,hidden:Bool=false) -> some View {
        NotesCoverArtwork(custom:custom,asset:prefix + "expand_thumb_" + String((0..<20).contains(index) ? index : 0),paperIndex:paperIndex,hidden:hidden)
            .frame(width:(ampleText ? 128 : wide ? 204 : 176)*u,height:(wide ? 118 : 104)*u).clipShape(RoundedRectangle(cornerRadius:18*u))
            .overlay(RoundedRectangle(cornerRadius:18*u).stroke(gold.opacity(0.24),lineWidth:0.6)).accessibilityHidden(true)
    }
    private func noteDate(_ date:Date)->String {
        let cal=Calendar.current
        let hour=date.formatted(date:.omitted,time:.shortened)
        if cal.isDateInToday(date) {return "Today, "+hour}
        if cal.isDateInYesterday(date) {return "Yesterday, "+hour}
        return date.formatted(date:.abbreviated,time:.shortened)
    }
    private func recentOrder(_ notes:[Note])->[Note] {
        notes.sorted {lhs,rhs in
            if lhs.updatedAt != rhs.updatedAt {return lhs.updatedAt > rhs.updatedAt}
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }
    private func noteArtIndex(_ note: Note) -> Int { note.resolvedArtworkIndex }
    private func noteExcerpt(_ note: Note) -> String {
        if note.richVersion == 1 {
            return note.body.components(separatedBy:"\n").map { line in
                note.kind == .checklist ? (expandedTask(line)?.text ?? RichTextCore.checklistProseText(line)) : line
            }.map{$0.trimmingCharacters(in:.whitespacesAndNewlines)}.filter{!$0.isEmpty}.joined(separator:" ")
        }
        return note.body.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
            .map { line in
                for prefix in ["- [x] ","- [X] ","- [ ] ","- ","* ","> "] where line.hasPrefix(prefix) {
                    return RichTextCore.importLegacy(String(line.dropFirst(prefix.count)),kind:.note).body
                }
                return RichTextCore.importLegacy(line,kind:.note).body
            }.joined(separator:" ")
    }
    private func noteShareBody(_ note:Note)->String {plainShareNoteBody(note)}
    private func noteWordCount(_ note:Note)->Int {
        let body=note.richVersion == 1 && note.kind == .checklist ? note.body.components(separatedBy:"\n").map{expandedTask($0)?.text ?? RichTextCore.checklistProseText($0)}.joined(separator:" "):note.body
        return body.split(whereSeparator:{$0.isWhitespace}).count
    }
    private func noteCard(_ note:Note,_ u:CGFloat,_ index:Int,context:String?=nil) -> some View {
        let noteColors=NotesPersonalizationUI.colors(note.themeIndex,dark:dark,paper:note.paperColor,pen:note.penColor)
        let cardGold=noteColors?.accent ?? gold
        let pinControl=context=="pinned" || (context==nil && note.pinned)
        let collectionPage:Bool = { if case .collection=destination {return true};return false }()
        return HStack(alignment:.top,spacing:14*u) {
            Button { if case .search=destination {rememberThenOpen(query){onNavigate(.detail(note.id))}}else{onNavigate(.detail(note.id))} } label: {
                HStack(spacing:14*u) {
                    illustration(noteArtIndex(note),u,wide:context != nil,custom:note.customCover,paperIndex:note.paperCoverIndex,hidden:note.hideCover==true)
                    VStack(alignment:.leading,spacing:5*u) {
                        text(note.displayTitle,29,u,serif:true,bold:true).foregroundColor(noteColors?.pen ?? (dark ? rgb(0xffeed3):rgb(0x11181c))).lineLimit(ampleText ? 3:1)
                        text(noteExcerpt(note),21,u).foregroundColor((note.penColor != nil ? noteColors?.pen:noteColors?.muted) ?? (dark ? rgb(0xe8e1d6):rgb(0x262a28))).lineLimit(ampleText ? 4:2)
                        if !collectionPage && !note.tags.isEmpty { HStack(spacing:5*u){
                            ForEach(book.tags.filter{note.tags.contains($0.id)}.prefix(2)){tag in text(tag.name,18,u).lineLimit(1).padding(.horizontal,8*u).background(Capsule().fill(cardGold.opacity(0.15)))}
                            if note.tags.count>2 {text("+"+String(note.tags.count-2),18,u).foregroundColor(cardGold)}
                        } }
                        HStack(spacing:6*u){
                            symbol("doc.text",u,19)
                            text((destination == .search ? "Notes · " : "")+noteDate(note.updatedAt),20,u).lineLimit(1).minimumScaleFactor(0.8)
                            if collectionPage {ForEach(book.tags.filter{note.tags.contains($0.id)}.prefix(2)){tag in text(tag.name,18,u).lineLimit(1).padding(.horizontal,6*u).background(Capsule().fill(cardGold.opacity(0.15)))}}
                        }.foregroundColor(noteColors?.muted ?? muted)
                    }.frame(maxWidth:.infinity,alignment:.leading)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("expanded-note-"+note.id.uuidString)
            HStack(spacing:14*u) {
                if !collectionPage {Button { run("Updating note…") { if pinControl { try await onMetadata(note,!note.pinned,nil,nil,nil) } else { try await onMetadata(note,nil,!note.favorite,nil,nil) } } } label: {symbol(pinControl ? (note.pinned ? "pin.fill" : "pin") : note.favorite ? "star.fill" : "star",u,28).foregroundColor(cardGold)}.accessibilityLabel(pinControl ? (note.pinned ? "Unpin" : "Pin") : note.favorite ? "Remove favorite" : "Favorite")}
                Menu {
                    Button {run("Updating note…"){try await onMetadata(note,nil,!note.favorite,nil,nil)}} label:{Label(note.favorite ? "Remove favorite":"Favorite",systemImage:note.favorite ? "star.slash":"star")}
                    Button {run("Updating note…"){try await onMetadata(note,!note.pinned,nil,nil,nil)}} label:{Label(note.pinned ? "Unpin":"Pin",systemImage:note.pinned ? "pin.slash":"pin")}
                    Button {run("Updating note…"){try await onMetadata(note,nil,nil,!note.archived,nil)}} label:{Label(note.archived ? "Restore":"Archive",systemImage:note.archived ? "arrow.uturn.backward":"archivebox")}
                    Button {onOpen(note)} label:{Label("Edit",systemImage:"pencil")}
                    Button {tagNote=note;chosenTags=Set(note.tags);sheet="noteTags"} label:{Label("Tags",systemImage:"tag")}
                } label: { symbol("ellipsis",u,27).frame(minWidth:35*u,minHeight:42*u).contentShape(Rectangle()) }.accessibilityIdentifier("note-options-"+note.id.uuidString)
            }.buttonStyle(.plain).padding(.top,5*u)
        }.padding(13*u).foregroundStyle(noteColors?.ink ?? ink).background {
            if (note.themeIndex != nil || note.paperColor != nil),let colors=noteColors {
                RoundedRectangle(cornerRadius:23*u).fill(colors.background)
                    .overlay(RoundedRectangle(cornerRadius:23*u).strokeBorder(colors.accent.opacity(0.50),lineWidth:0.8))
            } else {cardPlate(23*u)}
        }
    }
    private func createFolder(_ u: CGFloat) -> some View {
        VStack(alignment:.leading,spacing:13*u) {
            header("Create Folder","Set up a new folder to organise your notes.",u,trailing:"questionmark.circle"){createField=nil;showHelp=true}
            ZStack {
                if color==0 && icon==0 && cover==0 {
                    Image(prefix+"expand_create_hero").resizable().scaledToFit().frame(width:413*u,height:248*u)
                } else {
                    Circle().stroke(gold.opacity(0.35),lineWidth:1).frame(width:222*u,height:195*u)
                    Image(systemName:"folder.fill").resizable().scaledToFit().foregroundColor(rgb(palette[color])).frame(width:184*u,height:136*u)
                    if cover>=0 {
                        Image(prefix+"expand_cover_"+String(cover)).resizable().scaledToFill()
                            .frame(width:178*u,height:130*u)
                            .mask(Image(systemName:"folder.fill").resizable().scaledToFit())
                    }
                    if icon != 0 || cover < 0 {symbol(icons[icon],u,51).foregroundColor(.white).shadow(color:.black.opacity(0.5),radius:2).offset(y:14*u)}
                }
            }.frame(maxWidth:.infinity).frame(height:248*u).accessibilityHidden(true)
            section("Folder Name *","folder",u)
            TextField("e.g. Reading, Projects, Ideas…",text:$name).onChange(of:name){_ in folderFeedback=""}.focused($createField,equals:.name).submitLabel(.done).onSubmit {createField=nil}.font(.system(size: max(12,25*u))).padding(.horizontal,19*u).frame(height:ampleText ? max(44,64*u):64*u).background(plate(14*u)).padding(.leading,ampleText ? 20*u:73*u).padding(.trailing,18*u).accessibilityIdentifier("create-folder-name")
            section("Folder Colour","paintpalette",u)
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:(ampleText ? 14:25)*u),count:ampleText ? 4:7),spacing:12*u) {
                ForEach(palette.indices,id:\.self) { i in
                    Button { createField=nil; color=i } label: {
                        RoundedRectangle(cornerRadius:18*u).fill(rgb(palette[i])).frame(maxWidth:.infinity).frame(height:ampleText ? max(48,71*u):71*u)
                            .overlay { if i == color { Image(systemName:"checkmark").foregroundColor(.white) } }
                            .overlay(RoundedRectangle(cornerRadius:18*u).stroke(color == i ? gold : .clear,lineWidth:2))
                    }.buttonStyle(.plain).accessibilityLabel("Folder color "+String(i+1)).accessibilityIdentifier("folder-color-"+String(i)).accessibilityAddTraits(i==color ? .isSelected:[])
                }
            }.padding(.leading,ampleText ? 20*u:73*u).padding(.trailing,18*u)
            section("Folder Icon","square.3.layers.3d",u)
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:16*u),count:ampleText ? 4:7),spacing:14*u) {
                ForEach(icons.indices,id:\.self) { i in
                    Button { createField=nil; icon=i } label: {symbol(icons[i],u,32).frame(maxWidth:.infinity).frame(height:ampleText ? max(48,78*u):78*u).background(plate(15*u,i==icon))}
                        .buttonStyle(.plain).accessibilityLabel(icons[i]).accessibilityIdentifier("folder-icon-"+String(i)).accessibilityAddTraits(i==icon ? .isSelected:[])
                }
            }.padding(.leading,ampleText ? 20*u:73*u).padding(.trailing,18*u)
            section("Description (Optional)","doc.text",u)
            ZStack(alignment:.topLeading) {
                TextEditor(text:$description).focused($createField,equals:.description)
                    .font(.system(size:max(12,23*u)*typeMultiplier)).scrollContentBackground(.hidden)
                    .padding(.leading,9*u).padding(.trailing,86*u).padding(.top,4*u).padding(.bottom,30*u)
                    .frame(height:ampleText ? max(100,102*u):102*u)
                    .accessibilityIdentifier("create-folder-description")
                if description.isEmpty {
                    text("Add a short description for this folder…",24,u,serif:true)
                        .foregroundColor(muted).padding(.leading,23*u).padding(.trailing,86*u).padding(.top,13*u)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
                VStack {
                    Spacer()
                    HStack {
                        if createField != nil {Button("Done"){createField=nil}.font(.system(size:max(12,24*u),weight:.semibold)).buttonStyle(.plain).foregroundColor(gold).accessibilityIdentifier("create-folder-keyboard-done")}
                        Spacer()
                        text(String(description.utf16.count)+" / 160",20,u).foregroundColor(muted)
                    }
                }.padding(.leading,18*u).padding(.trailing,86*u).padding(.bottom,6*u)
            }.frame(height:ampleText ? max(100,102*u):102*u).background(alignment:.bottomTrailing){
                Image(prefix+"expand_description_sprig").resizable().scaledToFit().frame(width:76*u,height:83*u).padding(.trailing,4*u).padding(.bottom,4*u).allowsHitTesting(false).accessibilityHidden(true)
            }.background(plate(15*u)).padding(.leading,ampleText ? 20*u:73*u).padding(.trailing,18*u)
            section("Cover Artwork (Optional)","photo",u)
            if ampleText {ScrollView(.horizontal,showsIndicators:false){coverChoices(u)}}
            else {coverChoices(u).padding(.leading,59*u).padding(.trailing,18*u)}

        }
    }
    private func coverChoices(_ u:CGFloat)->some View {
        HStack(spacing:15*u) {
                ForEach(-1..<4,id:\.self) { i in
                    Button { createField=nil; cover=i } label: {
                        ZStack(alignment:.topTrailing) {
                            if i < 0 { VStack(spacing:6*u) {symbol("photo",u);text("None",20,u)}.frame(maxWidth:.infinity).frame(height:ampleText ? max(68,134*u):134*u).background(plate(13*u)) }
                            else {
                                Color.clear.overlay {Image(prefix+"expand_cover_"+String(i)).resizable().scaledToFill()}.clipped().frame(height:ampleText ? max(68,134*u):134*u).clipShape(RoundedRectangle(cornerRadius:13*u))
                            }
                            if cover==i { Image(systemName:"checkmark.circle.fill").foregroundColor(gold).padding(4) }
                        }.frame(width:ampleText ? max(90,135*u):135*u,height:ampleText ? max(68,134*u):134*u).contentShape(Rectangle()).overlay(RoundedRectangle(cornerRadius:13*u).stroke(cover==i ? gold : .clear,lineWidth:2))
                    }.buttonStyle(.plain).accessibilityLabel(i == -1 ? "No cover" : "Cover "+String(i+1)).accessibilityIdentifier("folder-cover-"+String(i)).accessibilityAddTraits(cover==i ? .isSelected:[])
                }
            }.disabled(folderSaving)
    }
    private func saveFolder(_ u:CGFloat) -> some View {
        VStack(spacing:4){
            if !folderFeedback.isEmpty{
                Label(folderFeedback,systemImage:"exclamationmark.circle")
                    .font(.footnote).foregroundColor(.red).multilineTextAlignment(.center)
                    .accessibilityIdentifier("folder-save-feedback")
            }
            Button {
                guard !folderSaving else{return}
                let clean=name.trimmingCharacters(in:.whitespacesAndNewlines)
                if clean.isEmpty{folderFeedback="Enter a folder name to save.";createField = .name;return}
                if book.folders.contains(where:{$0.name.caseInsensitiveCompare(clean) == .orderedSame}){
                    folderFeedback="Choose a unique folder name.";createField = .name;return
                }
                if clean.utf16.count>120{folderFeedback="Use a folder name of 120 characters or fewer.";createField = .name;return}
                if description.utf16.count>160{folderFeedback="Use 160 characters or fewer in the description.";createField = .description;return}
                let values=(clean,color,icon,description,cover)
                folderSaving=true;folderFeedback="";createField=nil
                Task{@MainActor in
                    defer{folderSaving=false}
                    do{try await onCreateFolder(values.0,values.1,values.2,values.3,values.4);onBack()}
                    catch{
                        folderFeedback=(error as? NotesError) == .changedOnDisk
                            ? "The notebook changed. Review and try saving again."
                            : "Folder was not saved. Your choices are still here."
                    }
                }
            } label: {
                HStack(spacing:8){
                    Image(prefix+"expand_save_sprig_left").resizable().scaledToFit().frame(width:57*u,height:min(18,39*u)).accessibilityHidden(true)
                    Spacer(minLength:3)
                    if folderSaving{ProgressView().tint(.white).scaleEffect(0.8)}
                    else { Image(systemName:"checkmark").font(.system(size:max(17,26*u),weight:.semibold)) }
                    Text(folderSaving ? "Saving…" : "Save Folder").font(.system(size:max(14,28*u),weight:.semibold,design:.serif))
                        .fixedSize(horizontal:false,vertical:true)
                    Spacer(minLength:3)
                    Image(prefix+"expand_save_sprig_right").resizable().scaledToFit().frame(width:57*u,height:min(18,39*u)).accessibilityHidden(true)
                }.padding(.horizontal,26*u).padding(.vertical,3).frame(maxWidth:.infinity)
                    .frame(minHeight:max(30,74*u))
                    .foregroundColor(dark ? rgb(0xffe9c7) : .white)
                    .background(actionMaterial(true))
                    .frame(minHeight:44).contentShape(Rectangle())
            }.buttonStyle(ExpandedPressStyle()).disabled(folderSaving).accessibilityIdentifier("save-folder")
        }
    }
    private func submitSearch() {
        searchFocused = false;paperSearchNativeFocused=false
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {run("Saving search…"){try await onRememberSearch(trimmed)}}
    }
    private func searchOptions(_ u:CGFloat)->some View {
        Menu {
            Button {searchFocused=false;order=0} label:{Label("Recently updated",systemImage:order==0 ? "checkmark":"clock")}.accessibilityIdentifier("search-sort-recent")
            Button {searchFocused=false;order=1} label:{Label("Title A–Z",systemImage:order==1 ? "checkmark":"textformat.abc")}.accessibilityIdentifier("search-sort-title")
            Divider()
            ForEach(0..<5){i in
                Button {searchFocused=false;category=i} label:{Label(["All results","Notes","Folders","Tags","Collections"][i],systemImage:category==i ? "checkmark":"line.3.horizontal.decrease")}.accessibilityIdentifier("search-menu-"+["all","notes","folders","tags","collections"][i])
            }
        } label:{
            symbol("slider.horizontal.3",u,31).frame(width:64*u,height:64*u)
                .background(Circle().fill(fill)).overlay(Circle().stroke(gold.opacity(0.55),lineWidth:0.8))
        }.buttonStyle(.plain).accessibilityLabel("Search options").accessibilityIdentifier("expanded-options")
        .accessibilityValue(order==0 ? "Recently updated":"Title A to Z")
    }
    private func searchFilters(_ u:CGFloat)->some View {
        HStack(spacing:8*u) {
            ForEach(0..<5){i in
                chip(["All","Notes","Folders","Tags","Collections"][i],["","doc.text","folder","tag","square.3.layers.3d"][i],u,active:category==i){category=i}
                    .frame(width:ampleText ? CGFloat([90,105,115,95,142][i]) : CGFloat([117,153,170,139,203][i])*u)
                    .accessibilityIdentifier("search-filter-"+["all","notes","folders","tags","collections"][i])
            }
        }
    }
    private func searchPage(_ u: CGFloat) -> some View {
        let q = query.trimmingCharacters(in:.whitespacesAndNewlines)
        let result=book.searchNotebook(q)
        let notes=result.notes
        let folders=q.isEmpty && category != 2 ? [] : result.folders
        let tags=q.isEmpty && category != 3 ? [] : result.tags
        let collections=q.isEmpty && category != 4 ? [] : result.collections
        let count = (category==0 || category==1 ? notes.count : 0) + (category==0 || category==2 ? folders.count : 0) + (category==0 || category==3 ? tags.count : 0) + (category==0 || category==4 ? collections.count : 0)
        let sortedFolders=order==0 ? folders : folders.sorted {$0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending}
        let sortedTags=order==0 ? tags : tags.sorted {$0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending}
        let sortedCollections=order==0 ? collections : collections.sorted {$0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending}
        return VStack(alignment:.leading,spacing:24*u) {
            header("Search","Find notes, folders, tags and more.",u)
            HStack {
                symbol("magnifyingglass",u,35)
                TextField("Search your notes…",text:$query).font(.custom("Georgia",fixedSize:max(12,29*u)*typeMultiplier)).focused($searchFocused).submitLabel(.search).onSubmit { submitSearch() }.accessibilityIdentifier("search-input")
                if !query.isEmpty { Button {query=""} label:{symbol("xmark.circle.fill",u)}.buttonStyle(.plain).accessibilityLabel("Clear search").accessibilityIdentifier("search-clear-query") }
                Button { submitSearch() } label:{symbol("viewfinder",u,38)}.buttonStyle(.plain).accessibilityIdentifier("search-submit").accessibilityLabel("Submit search")
            }.padding(.horizontal,24*u).frame(height:ampleText ? max(54,96*u):96*u)
              .background{ExpandedFinish(asset:prefix+"folder_finishes",rect:CGRect(x:0,y:0,width:820,height:138))}
            if ampleText {ScrollView(.horizontal,showsIndicators:false){searchFilters(u)}}
            else {searchFilters(u)}
            section("Recent Searches","clock",u,trailing:"Clear") {run("Clearing search history…"){try await onClearSearch()}}
            if book.recentSearches.isEmpty { text("No recent searches",22,u).foregroundColor(muted) }
            ScrollView(.horizontal,showsIndicators:false) {
                HStack { ForEach(book.recentSearches,id:\.self) { recent in chip(recent,"magnifyingglass",u){query=recent;submitSearch()} } }
            }
            HStack(spacing:12*u){symbol("doc.text",u,33).foregroundColor(gold);(text("Results",32,u,serif:true,bold:true)+text(" ("+String(count)+")",25,u));Spacer()}
            if count == 0 { text("No matching results.",24,u).foregroundColor(muted) }
            if category==0 || category==1 {
                LazyVStack(spacing:10*u){ForEach(Array((order==0 ? notes : notes.sorted {$0.displayTitle.localizedCaseInsensitiveCompare($1.displayTitle) == .orderedAscending}).enumerated()),id:\.element.id){item in noteCard(item.element,u,item.offset)}}
                    .padding(.leading,ampleText ? 12*u:36*u)
                    .overlay(alignment:.leading){if !notes.isEmpty{Rectangle().fill(LinearGradient(colors:[gold.opacity(0.9),gold.opacity(0.15)],startPoint:.top,endPoint:.bottom)).frame(width:max(0.8,2*u)).padding(.vertical,8*u).offset(x:6*u).allowsHitTesting(false).accessibilityHidden(true)}}
            }
            if category==0 || category==2 { ForEach(sortedFolders) { folder in simpleRow(folder.name,"Folder","folder",u) {rememberThenOpen(q){onOpenFolder(folder.id)}}.accessibilityIdentifier("search-folder-"+folder.id) } }
            if category==0 || category==3 { ForEach(sortedTags) { tag in simpleRow(tag.name,"Tag","tag",u) {rememberThenOpen(q){onNavigate(.collection("tag:"+tag.id))}} } }
            if category==0 || category==4 { ForEach(sortedCollections) { item in simpleRow(item.name,"Collection","square.3.layers.3d",u) {rememberThenOpen(q){onNavigate(item.id=="favorites" ? .favorites : .collection(item.id))}} } }
        }
    }
    private func simpleRow(_ title:String,_ subtitle:String,_ glyph:String,_ u:CGFloat, action:@escaping()->Void) -> some View {
        Button(action:action) {
            HStack {symbol(glyph,u,40).foregroundColor(gold); VStack(alignment:.leading,spacing:5*u) {text(title,31,u,serif:true,bold:true);text(subtitle,22,u).foregroundColor(muted)}; Spacer(); symbol("chevron.right",u,27)}
                .padding(20*u).background(plate(20*u))
        }.buttonStyle(.plain)
    }
    private func tagsContent(_ u:CGFloat) -> some View {
        VStack(alignment:.leading,spacing:23*u) {
            header("Tags & Smart Collections","Organise with tags and automatic collections.",u,trailing:"magnifyingglass") {onNavigate(.search)}
            section("My Tags ("+String(book.tags.count)+")","tag",u,trailing:"Manage") {sheetError="";sheet="manageTags"}
            LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:4),spacing:12*u) {
                ForEach(Array(book.tags.enumerated()),id:\.element.id) { item in tagPill(item.element,item.offset,u) }
                chip("Add Tag","plus",u) {draftName="";draftTagID=nil;draftTagExpected=nil;draftTagColor=0;sheetError="";sheet="tag"}.accessibilityIdentifier("add-tag")
            }
            section("Smart Collections","square.3.layers.3d",u,trailing:"Manage") {resetCollection();sheet="collection"}
            ForEach(["today","favorites","recent","archived"],id:\.self) { id in collectionRow(id,u) }
            ForEach(book.collections) { c in collectionRow(c.id,u) }
        }
    }
    private func tagPill(_ tag:NoteTag,_ index:Int,_ u:CGFloat)->some View {
        return Button {selectedBrowseTagID=tag.id;onNavigate(.collection("tag:"+tag.id))} label: {
            HStack(spacing:7*u){symbol("tag",u,24); text(tag.name,24,u).lineLimit(1).minimumScaleFactor(0.65)}
                .frame(maxWidth:.infinity).frame(height:65*u)
                .foregroundColor(selectedBrowseTagID==tag.id ? rgb(0xfff0ce) : dark ? rgb(0xffedd4) : ink)
                .background {
                    if selectedBrowseTagID==tag.id {ExpandedFinish(asset:prefix+"folder_finishes",rect:CGRect(x:200,y:142,width:216,height:76))}
                    else {Capsule().fill(rgb(tagPalette[min(max(tag.color,0),tagPalette.count-1)]).opacity(dark ? 0.6 : 0.35))}
                }
                .overlay(Capsule().stroke(gold.opacity(0.25),lineWidth:0.8))
        }.buttonStyle(.plain).accessibilityIdentifier("browse-tag-"+tag.id).accessibilityAddTraits(selectedBrowseTagID==tag.id ? .isSelected:[])
    }
    private func collectionDescription(_ id:String)->String {
        switch id {case "today":return "Notes created or edited today";case "favorites":return "Your pinned and starred notes";case "recent":return "Recently viewed and updated notes";case "archived":return "Your archived notes and collections";default:return "Notes matching this collection"}
    }
    private func collectionGlyph(_ id:String)->String {
        switch id {case "today": return "calendar.badge.checkmark";case "favorites": return "star";case "recent":return "clock";case "archived":return "archivebox";default:return "square.3.layers.3d"}
    }
    private func collectionName(_ id:String) -> String {
        switch id {case "today": return "Today"; case "favorites":return "Favorites";case "recent":return "Recent";case "archived":return "Archived";default:
            if id.hasPrefix("tag:") { return book.tags.first { $0.id==String(id.dropFirst(4)) }?.name ?? "Tag" }
            return book.collections.first {$0.id==id}?.name ?? "Collection"}
    }
    private func collectionNotes(_ id:String) -> [Note] {
        if id.hasPrefix("tag:") { return book.notes.filter { $0.tags.contains(String(id.dropFirst(4))) && !$0.archived } }
        return book.collectionNotes(id:id)
    }
    private func collectionRow(_ id:String,_ u:CGFloat) -> some View {
        Button {onNavigate(id=="favorites" ? .favorites : .collection(id))} label: {
            HStack(spacing:18*u) {
                if ["today","favorites","recent","archived"].contains(id) {
                    Image(prefix+"expand_smart_"+id).resizable().scaledToFill().frame(width:176*u,height:104*u)
                        .clipShape(RoundedRectangle(cornerRadius:18*u)).overlay(RoundedRectangle(cornerRadius:18*u).stroke(gold.opacity(0.24),lineWidth:0.6)).accessibilityHidden(true)
                } else {illustration(4,u)}
                symbol(collectionGlyph(id),u,39).foregroundColor(gold)
                VStack(alignment:.leading,spacing:8*u) {
                    text(collectionName(id),30,u,serif:true,bold:true)
                    text(collectionDescription(id),21,u).foregroundColor(muted).lineLimit(1)
                    HStack(spacing:6*u){symbol("doc.text",u,20);text(String(collectionNotes(id).count)+" notes",21,u)}.foregroundColor(muted)
                }
                Spacer();symbol("chevron.right",u,28)
            }.padding(12*u).background(plate(20*u))
        }.buttonStyle(.plain).accessibilityIdentifier("collection-"+id)
    }
    private func matchingRules(_ id:String,_ collection:NoteCollection?)->String {
        guard let collection=collection else {
            if id.hasPrefix("tag:"){return "Tag is "+collectionName(id)}
            return collectionDescription(id)
        }
        let names=book.tags.filter{collection.tagIDs.contains($0.id)}.map(\.name)
        let tagRule=names.isEmpty ? "All unarchived notes" : "Tag is "+names.joined(separator:collection.matchAll ? " and " : " or ")
        return tagRule+(collection.requireAttachment ? " • Has attachments" : "")
    }
    private func collectionFilterMatches(_ note: Note) -> Bool {
        let needle=Data(collectionFilterText.trimmingCharacters(in:.whitespacesAndNewlines).lowercased().precomposedStringWithCanonicalMapping.utf8)
        if needle.isEmpty { return true }
        let tags=book.tags.filter{note.tags.contains($0.id)}.map(\.name)
        return ([note.title,searchableNoteText(note)]+tags).contains { Data($0.lowercased().precomposedStringWithCanonicalMapping.utf8).range(of:needle) != nil }
    }
    private func collectionSortControl(_ u: CGFloat) -> some View {
        Menu {
            Button{order=0}label:{Label("Collection order",systemImage:order==0 ? "checkmark":"list.bullet")}
            Button{order=1}label:{Label("Recently updated",systemImage:order==1 ? "checkmark":"clock")}
            Button{order=2}label:{Label("Title",systemImage:order==2 ? "checkmark":"textformat.abc")}
        } label: {
            HStack(spacing:7*u) {symbol("arrow.up.arrow.down",u,24);text("Sort",23,u);symbol("chevron.down",u,19)}
                .padding(.horizontal,12*u).frame(maxWidth:.infinity).frame(minHeight:65*u)
                .background { ExpandedFinish(asset:prefix+"folder_finishes",rect:CGRect(x:420,y:142,width:190,height:74)) }
        }.buttonStyle(.plain).accessibilityIdentifier("collection-sort").accessibilityValue(order==2 ? "Title":order==1 ? "Recently updated":"Collection order")
    }
    private func gridNoteCard(_ note: Note, _ u: CGFloat) -> some View {
        let colors=NotesPersonalizationUI.colors(note.themeIndex,dark:dark,paper:note.paperColor,pen:note.penColor)
        return Button {
            collectionFilterFocused=false
            onNavigate(.detail(note.id))
        } label: {
            VStack(alignment:.leading,spacing:8*u) {
                NotesCoverArtwork(custom:note.customCover,asset:prefix+"expand_thumb_"+String(noteArtIndex(note)),paperIndex:note.paperCoverIndex,hidden:note.hideCover==true)
                    .frame(height:110*u).frame(maxWidth:.infinity).clipped()
                    .clipShape(RoundedRectangle(cornerRadius:12*u)).accessibilityHidden(true)
                text(note.displayTitle,27,u,serif:true,bold:true).lineLimit(2).foregroundColor(colors?.pen ?? ink)
                text(noteExcerpt(note),21,u).lineLimit(2).foregroundColor((note.penColor != nil ? colors?.pen:colors?.muted) ?? muted)
                text(noteDate(note.updatedAt),18,u).lineLimit(1).foregroundColor(colors?.muted ?? muted)
            }.padding(12*u).frame(maxWidth:.infinity,alignment:.leading).background {
                if (note.themeIndex != nil || note.paperColor != nil),let colors{
                    RoundedRectangle(cornerRadius:20*u).fill(colors.background)
                        .overlay(RoundedRectangle(cornerRadius:20*u).strokeBorder(colors.accent.opacity(0.5),lineWidth:0.8))
                }else{plate(20*u)}
            }
        }.buttonStyle(.plain).accessibilityIdentifier("expanded-note-"+note.id.uuidString)
    }
    private func collection(_ id:String,_ u:CGFloat) -> some View {
        let notes=collectionNotes(id)
        let c=book.collections.first {$0.id==id}
        let known=book.allCollections.contains{$0.id==id} || (id.hasPrefix("tag:") && book.tags.contains{"tag:"+$0.id==id})
        let filtered=notes.filter(collectionFilterMatches)
        let sorted=order==1 ? recentOrder(filtered) : (order==2 ? filtered.sorted {$0.displayTitle.localizedCaseInsensitiveCompare($1.displayTitle) == .orderedAscending} : filtered)
        return VStack(alignment:.leading,spacing:22*u) {
            if !known {
                header("Collection unavailable","This collection or tag no longer exists.",u)
            } else {
            header(collectionName(id),c?.description.isEmpty == false ? (c?.description ?? "") : "A focused collection for your notes and materials.",u,leading:"square.3.layers.3d",trailing:"magnifyingglass") {onNavigate(.search)}
            HStack(spacing:9*u) {
                HStack {symbol("doc.text",u,24);text(String(notes.count)+" Notes",22,u)}.padding(13*u).background(plate(25*u))
                if let latest=notes.map(\.updatedAt).max() {
                    HStack {symbol("calendar",u,25);if Calendar.current.isDateInToday(latest){text("Updated Today",22,u)}else{Text(latest,style:.date).font(.system(size:max(10,20*u)))}}.padding(13*u).background(plate(25*u))
                }
                Spacer(minLength:0)
                if c != nil { chip("Edit Collection","pencil",u) {if let c=c {if c.paperRules != nil{onNavigate(.collectionForm(c.id))}else{prepareCollection(c);sheet="editCollection"}}} }
            }
            HStack(spacing:17*u) {
                symbol("tag",u,45).foregroundColor(gold)
                VStack(alignment:.leading,spacing:6*u) {text("Collection Type",21,u);text("Smart Collection",23,u,bold:true)}
                Rectangle().fill(gold.opacity(0.4)).frame(width:0.7,height:65*u)
                symbol("sparkles",u,38).foregroundColor(gold)
                VStack(alignment:.leading,spacing:5*u) {text("Matching Rules",21,u,bold:true);text(matchingRules(id,c),21,u).lineLimit(2)}
                Spacer(minLength:0)
            }.padding(19*u).background(plate(20*u)).padding(.horizontal,ampleText ? 0:-18*u)
            HStack(spacing:16*u) {
                chip("Add Note","leaf",u,active:true) {collectionFilterFocused=false;onNew(nil)}.frame(width:ampleText ? nil:303*u).accessibilityIdentifier("collection-add-note")
                chip("Filter","line.3.horizontal.decrease",u,active:collectionFilterVisible){
                    collectionFilterVisible.toggle()
                    if !collectionFilterVisible {collectionFilterText="";collectionFilterFocused=false}
                }.frame(width:ampleText ? nil:267*u).accessibilityIdentifier("collection-filter")
                collectionSortControl(u).frame(width:ampleText ? nil:252*u)
            }.padding(.horizontal,ampleText ? 0:-20*u)
            if collectionFilterVisible {
                TextField("Filter collection…",text:$collectionFilterText)
                    .focused($collectionFilterFocused).submitLabel(.search).onSubmit{collectionFilterFocused=false}
                    .font(.system(size:max(12,26*u))).padding(14*u).background(plate(20*u))
                    .accessibilityIdentifier("collection-filter-input")
            }
            HStack {
                text("Notes in this Collection",33,u,serif:true,bold:true)
                Rectangle().fill(gold.opacity(0.4)).frame(height:0.8)
                HStack(spacing:5*u) {
                    Button {grid=false;collectionFilterFocused=false} label:{
                        symbol("list.bullet",u,29).frame(width:67*u,height:47*u)
                            .background { ExpandedFinish(asset:prefix+"folder_finishes",rect:grid ? CGRect(x:420,y:142,width:190,height:74) : CGRect(x:200,y:142,width:216,height:76)) }
                    }.buttonStyle(.plain).accessibilityLabel("List view").accessibilityIdentifier("collection-list").accessibilityAddTraits(grid ? [] : .isSelected)
                    Button {grid=true;collectionFilterFocused=false} label:{
                        symbol("square.grid.2x2",u,25).frame(width:55*u,height:47*u)
                            .background { ExpandedFinish(asset:prefix+"folder_finishes",rect:grid ? CGRect(x:200,y:142,width:216,height:76) : CGRect(x:420,y:142,width:190,height:74)) }
                    }.buttonStyle(.plain).accessibilityLabel("Grid view").accessibilityIdentifier("collection-grid").accessibilityAddTraits(grid ? .isSelected : [])
                }
            }.padding(.horizontal,ampleText ? 0:-18*u)
            if grid {
                LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())]) {
                    ForEach(sorted) { n in gridNoteCard(n,u) }
                }
            } else { LazyVStack(spacing:9*u){ForEach(Array(sorted.enumerated()),id:\.element.id){item in noteCard(item.element,u,item.offset)}}.padding(.horizontal,ampleText ? 0:-20*u) }
            if filtered.isEmpty {text("No notes match this collection yet.",23,u).foregroundColor(muted)}
            }
        }
    }
    private func countHeading(_ title:String,_ glyph:String,_ count:Int,_ u:CGFloat)->some View {
        HStack(spacing:12*u) {
            symbol(glyph,u,32).foregroundColor(gold)
            text(title,32,u,serif:true,bold:true)
            Rectangle().fill(gold.opacity(0.4)).frame(height:0.8)
            text(String(count)+" Notes",22,u)
        }
    }
    private func addFavoriteNote() {
        // Pinned is deliberately a pinned-first grouped view, as in the
        // reference; All is an independent, deduplicated union.
        switch category {
        case 2: onNewFavoriteContext("favorites")
        case 3: sheet="favoriteContext"
        default: onNewFavoriteContext("pinned")
        }
    }
    private var favoriteContextSheet: some View {
        VStack(alignment:.leading,spacing:16) {
            Text("Create Note").font(.system(.title2,design:.serif))
            Text("Choose where your new note belongs.").font(.subheadline).foregroundColor(muted)
            favoriteContextChoice("Pinned Note","pin.fill","pinned","favorite-add-pinned")
            favoriteContextChoice("Favorite Note","star.fill","favorites","favorite-add-starred")
            sheetAction("Cancel",icon:"xmark",primary:false){pendingFavoriteContext=nil;sheet=nil}.frame(maxWidth:.infinity)
        }.padding(24).foregroundStyle(ink).presentationDetents([.medium])
            .modifier(ExpandedSheetSurface(color:dark ? rgb(0x17222c) : rgb(0xf8efe2)))
    }
    private func favoriteContextChoice(_ label:String,_ glyph:String,_ context:String,_ id:String)->some View {
        Button {pendingFavoriteContext=context;sheet=nil} label:{
            HStack(spacing:12) {Image(systemName:glyph).foregroundColor(gold);Text(label);Spacer();Image(systemName:"chevron.right").foregroundColor(gold)}
                .padding(14).background(plate(15))
        }.buttonStyle(.plain).accessibilityIdentifier(id)
    }
    private func favoriteFilters(_ u:CGFloat)->some View {
        HStack(spacing:14*u) {
            chip("Pinned","pin",u,active:category==0 || category==1){category=1}
                .frame(width:ampleText ? nil:167*u).accessibilityIdentifier("favorites-filter-pinned").accessibilityValue("Pinned first, remaining favorites below").accessibilityHint("Shows pinned notes first, then starred notes not already pinned.")
            chip("Favorites","star",u,active:category==2){category=2}
                .frame(width:ampleText ? nil:168*u).accessibilityIdentifier("favorites-filter-favorites").accessibilityValue("Favorites only")
            chip("All","square.grid.2x2",u,active:category==3){category=3}
                .frame(width:ampleText ? nil:136*u).accessibilityIdentifier("favorites-filter-all").accessibilityValue("All pinned or favorite notes")
            Spacer(minLength:0)
            Menu {
                Button{order=0}label:{Label("Recently updated",systemImage:order==0 ? "checkmark":"clock")}.accessibilityIdentifier("favorites-sort-recent")
                Button{order=1}label:{Label("Title A–Z",systemImage:order==1 ? "checkmark":"textformat.abc")}.accessibilityIdentifier("favorites-sort-title")
            } label:{
                HStack(spacing:7*u){symbol("arrow.up.arrow.down",u,24);text("Sort",23,u);symbol("chevron.down",u,19)}
                    .padding(.horizontal,12*u).frame(maxWidth:.infinity).frame(minHeight:ampleText ? 48:65*u)
                    .background{ExpandedFinish(asset:prefix+"folder_finishes",rect:CGRect(x:420,y:142,width:190,height:74))}
            }.frame(width:ampleText ? nil:172*u).buttonStyle(.plain).accessibilityIdentifier("favorites-sort").accessibilityValue(order==0 ? "Recently updated":"Title A to Z")
        }.padding(.horizontal,ampleText ? 0:-18*u)
    }
    private func favorites(_ u:CGFloat) -> some View {
        let live=recentOrder(book.notes.filter{!$0.archived})
        let ordered=order==0 ? live : live.sorted {$0.displayTitle.localizedCaseInsensitiveCompare($1.displayTitle) == .orderedAscending}
        let pinned=ordered.filter(\.pinned)
        let favorite=ordered.filter(\.favorite)
        let union=ordered.filter{$0.pinned || $0.favorite}
        let visibleFavorites=category==2 ? favorite : favorite.filter{!$0.pinned}
        return VStack(alignment:.leading,spacing:20*u) {
            header("Pinned & Favorite Notes","Your most important and loved notes, in one place.",u,leading:"star",trailing:"magnifyingglass"){onNavigate(.search)}
            if ampleText {ScrollView(.horizontal,showsIndicators:false){favoriteFilters(u).frame(minWidth:480)}}
            else {favoriteFilters(u)}
            if category==0 || category==1 {
                countHeading("Pinned Notes","pin.fill",pinned.count,u)
                LazyVStack(spacing:8*u){ForEach(Array(pinned.enumerated()),id:\.element.id){item in noteCard(item.element,u,item.offset,context:"pinned")}}.padding(.horizontal,ampleText ? 0:-18*u)
                if pinned.isEmpty {text("No pinned notes",24,u).foregroundColor(muted)}
            }
            if category != 3 {
                countHeading("Favorite Notes","star",visibleFavorites.count,u)
                LazyVStack(spacing:8*u){ForEach(Array(visibleFavorites.enumerated()),id:\.element.id){item in noteCard(item.element,u,item.offset,context:"favorites")}}.padding(.horizontal,ampleText ? 0:-18*u)
                if visibleFavorites.isEmpty {text(category==2 ? "No favorite notes" : "No additional favorite notes",24,u).foregroundColor(muted)}
            } else {
                countHeading("All Saved Notes","star",union.count,u)
                LazyVStack(spacing:8*u){ForEach(Array(union.enumerated()),id:\.element.id){item in noteCard(item.element,u,item.offset,context:nil)}}.padding(.horizontal,ampleText ? 0:-18*u)
                if union.isEmpty {text("No pinned or favorite notes",24,u).foregroundColor(muted)}
            }
        }
    }
    private var deleteNoteSheet: some View {
        VStack(alignment:.leading,spacing:16) {
            Label("Move to Bin",systemImage:"trash").font(.system(.title2,design:.serif)).foregroundColor(ink)
            if let note=pendingDeleteNote {
                Text(note.displayTitle).font(.headline)
            }
            Text("This moves the note and its attached files to Recently Deleted, where you can restore them.").font(.subheadline).foregroundColor(muted)
            if !sheetError.isEmpty {Text(sheetError).font(.footnote).foregroundColor(.red)}
            if pageMutationBusy{ProgressView(mutationLabel).accessibilityIdentifier("expanded-mutation-progress")}
            HStack(spacing:12) {
                sheetAction("Cancel",icon:"xmark",primary:false){pendingDeleteNote=nil;sheet=nil}.frame(maxWidth:.infinity).accessibilityIdentifier("detail-delete-cancel")
                Button("Move to Bin",role:.destructive) {
                    if let note=pendingDeleteNote {
                        run("Deleting note…",{try await onDeleteNote(note)},onSuccess:{
                            pendingDeleteNote=nil
                            shouldPopAfterDelete=destination == .detail(note.id)
                            sheet=nil
                        })
                    }
                }.frame(maxWidth:.infinity).padding(12).background(plate(18)).accessibilityIdentifier("detail-delete-confirm")
            }.buttonStyle(.plain)
        }.padding(24).foregroundStyle(paper ? paperPalette.text:ink).disabled(pageMutationBusy).interactiveDismissDisabled(pageMutationBusy).presentationDetents([.medium]).modifier(ExpandedSheetSurface(color:paper ? paperPalette.surface:dark ? rgb(0x17222c) : rgb(0xf8efe2)))
    }
    private func detailHeader(_ note:Note,_ u:CGFloat)->some View {
        VStack(alignment:.leading,spacing:9*u) {
            HStack(spacing:10*u) {
                circle("arrow.left",u,"Back",action:onBack).accessibilityIdentifier("expanded-back")
                Image(prefix+"leaf").resizable().scaledToFit().frame(width:49*u,height:63*u).accessibilityHidden(true)
                text("Grapsee Notes",29,u,serif:true)
                Spacer(minLength:0)
                circle("pencil",u,"Edit note"){onOpen(note)}.accessibilityIdentifier("detail-edit")
                if note.stickers.isEmpty{
                    ShareLink(item:note.displayTitle+"\n\n"+noteShareBody(note)) {symbol("square.and.arrow.up",u,28).frame(width:61*u,height:61*u).background(Circle().fill(fill))}.buttonStyle(.plain).accessibilityLabel("Share note").accessibilityIdentifier("detail-share")
                }else{
                    // The existing Legacy reader can also export real visual
                    // artwork; untouched legacy notes retain their share path.
                    Button{paperShareTarget=note}label:{
                        symbol("square.and.arrow.up",u,28).frame(width:61*u,height:61*u).background(Circle().fill(fill))
                            .frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel("Share note").accessibilityIdentifier("detail-share")
                }
                circle(note.favorite ? "star.fill" : "star",u,note.favorite ? "Remove favorite" : "Favorite"){run("Updating note…"){try await onMetadata(note,nil,!note.favorite,nil,nil)}}.foregroundColor(gold).accessibilityIdentifier("detail-favorite").accessibilityAddTraits(note.favorite ? .isSelected : [])
                Menu {
                    Button(note.pinned ? "Unpin":"Pin"){run("Updating note…"){try await onMetadata(note,!note.pinned,nil,nil,nil)}}.accessibilityIdentifier("detail-pin")
                    Button(note.archived ? "Restore note" : "Archive note"){run("Updating note…"){try await onMetadata(note,nil,nil,!note.archived,nil)}}.accessibilityIdentifier(note.archived ? "detail-restore" : "detail-archive")
                    Button{tagNote=note;chosenTags=Set(note.tags);sheet="noteTags"}label:{Label("Manage tags",systemImage:"tag")}
                    Button(role:.destructive){pendingDeleteNote=note;sheetError="";sheet="deleteNote"}label:{Label("Delete note",systemImage:"trash")}.accessibilityIdentifier("detail-delete")
                } label:{symbol("ellipsis",u,29).frame(width:64*u,height:64*u).background(Circle().fill(fill))}.buttonStyle(.plain).accessibilityIdentifier("detail-more").accessibilityLabel("More options")
            }
            text(note.displayTitle,49,u,serif:true,bold:true).foregroundStyle(documentPen).fixedSize(horizontal:false,vertical:true)
                .frame(maxWidth:575*u,alignment:.leading).accessibilityAddTraits(.isHeader).accessibilityIdentifier("expanded-detail")
        }
    }
    @ViewBuilder private func detail(_ id:UUID,_ u:CGFloat) -> some View {
        if let note=book.notes.first(where: {$0.id==id}) {
            VStack(alignment:.leading,spacing:22*u) {
                detailHeader(note,u)
                if note.customCover != nil || note.artworkIndex != nil || note.paperCoverIndex != nil {
                    NotesCoverArtwork(custom:note.customCover,asset:prefix+"expand_thumb_"+String(note.artworkIndex ?? 0),paperIndex:note.paperCoverIndex,hidden:note.hideCover==true)
                        .frame(height:180*u).frame(maxWidth:.infinity).clipped().clipShape(RoundedRectangle(cornerRadius:18*u))
                        .overlay(RoundedRectangle(cornerRadius:18*u).strokeBorder(gold.opacity(0.35),lineWidth:0.8))
                        .accessibilityLabel("Selected note cover").accessibilityIdentifier("detail-note-cover").padding(.horizontal,-22)
                        .accessibilityValue(note.customCover != nil ? "Custom image":"Artwork "+String((note.artworkIndex ?? 0)+1))
                }
                let actualTags=book.tags.filter{note.tags.contains($0.id)}
                if actualTags.isEmpty {
                    chip("Add Tag","tag",u){tagNote=note;chosenTags=Set(note.tags);sheet="noteTags"}.frame(width:145*u).accessibilityIdentifier("detail-tags")
                } else {
                    ScrollView(.horizontal,showsIndicators:false) {
                        HStack(spacing:8*u) {
                            ForEach(Array(actualTags.enumerated()),id:\.element.id) {item in
                                Button {
                                    if item.offset==0 {tagNote=note;chosenTags=Set(note.tags);sheet="noteTags"}
                                    else {onNavigate(.collection("tag:"+item.element.id))}
                                } label:{
                                    text(item.element.name,24,u).lineLimit(1).padding(.horizontal,17*u).frame(height:55*u)
                                        .background {ExpandedFinish(asset:prefix+"folder_finishes",rect:CGRect(x:420,y:142,width:190,height:74))}
                                }.buttonStyle(.plain).accessibilityLabel(item.offset==0 ? "Manage tags" : "Open tag "+item.element.name).accessibilityIdentifier(item.offset==0 ? "detail-tags" : "detail-tag-"+item.element.id)
                            }
                        }
                    }
                }
                HStack {
                    HStack(spacing:8*u){symbol("doc.text",u,25);text(noteDate(note.updatedAt),22,u).lineLimit(1).minimumScaleFactor(0.8)}
                    Spacer()
                    text(String(noteWordCount(note))+" words",22,u)
                }.foregroundColor(muted)
                Rectangle().fill(gold.opacity(0.5)).frame(width:90*u,height:1)
                LazyVStack(alignment:.leading,spacing:13*u) {
                    if note.richVersion==1 {
                        ForEach(expandedRichLines(note)) { line in
                            richDocumentLine(note,line,u)
                        }
                    } else {
                        ForEach(Array(note.body.components(separatedBy:"\n").enumerated()),id:\.offset) { line in
                            markdownLine(line.element,u,note,line.offset)
                        }
                    }
                    if !note.stickers.isEmpty{PaperNoteStickerReaderBoard(stickers:note.stickers)}
                    Rectangle().fill(gold.opacity(0.4)).frame(height:0.8).padding(.vertical,7*u)
                    section("Attachments ("+String(note.attachments.count)+")","paperclip",u,trailing:"Add") {onPickAttachment(note.id)}
                    LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible()),GridItem(.flexible())],spacing:13*u) {
                    ForEach(note.attachments) { attachment in
                        let drawing=isDrawingNoteAttachment(attachment)
                        Button {onViewAttachment(attachment)} label:{
                            VStack(alignment:.leading,spacing:9*u){
                                symbol(drawing ? "paintbrush.pointed" : attachment.name.lowercased().hasSuffix(".pdf") ? "doc.richtext" : attachment.name.lowercased().hasSuffix(".csv") ? "tablecells" : "doc.text",u,38).foregroundColor(gold)
                                text(attachment.name,21,u).lineLimit(2)
                                if drawing{text("Editable drawing",19,u).foregroundColor(muted)}
                                text(ByteCountFormatter.string(fromByteCount:Int64(attachment.byteCount),countStyle:.file),19,u).foregroundColor(muted)
                            }.frame(maxWidth:.infinity,alignment:.leading).padding(13*u).background(plate(15*u))
                        }.buttonStyle(.plain).accessibilityIdentifier(drawing ? "detail-drawing-"+attachment.id : "detail-attachment-"+attachment.id)
                            .contextMenu { Button("Remove attachment",role:.destructive){pendingAttachment=attachment;pendingAttachmentNote=note.id;showAttachmentDelete=true}.accessibilityIdentifier("attachment-remove-"+attachment.id) }
                    }
                }
                    if note.attachments.isEmpty {text("No attachments",23,u).foregroundColor(muted)}
                }.padding(22*u).background {
                    if detailHasPaper,let colors=detailColors{
                        RoundedRectangle(cornerRadius:28*u).fill(colors.background)
                            .overlay(RoundedRectangle(cornerRadius:28*u).strokeBorder(colors.accent.opacity(0.40),lineWidth:0.8))
                    } else {cardPlate(28*u)}
                }.padding(.horizontal,ampleText ? 0:-22*u)
            }
        } else { header("Note not found","This note may have been removed.",u) }
    }
    /// Render canonical rich text directly. Prefixes are hidden only for actual
    /// persisted checklist records, never for a literal '- [ ]' in a note.
    @ViewBuilder private func richDocumentLine(_ note:Note,_ line:ExpandedRichLine,_ u:CGFloat)->some View {
        if line.text.isEmpty && !line.callout {
            Spacer(minLength:9)
        } else {
            let task=note.kind == .checklist ? expandedTask(line.text):nil
            let visible=task?.text ?? (note.kind == .checklist ? RichTextCore.checklistProseText(line.text):line.text)
            let origin=line.start+(task?.prefixUTF16 ?? (note.kind == .checklist ? RichTextCore.checklistProseOffset(line.text):0))
            let range=NSRange(location:origin,length:visible.utf16.count)
            let runs=NotesRichDisplay.project(line.runs,onto:range).filter{$0.key != "list" && $0.key != "quote" && $0.key != "indent"}
            let font=UIFont(name:"Georgia",size:16*typeMultiplier) ?? .systemFont(ofSize:16*typeMultiplier)
            let styled=NotesRichDisplay.attributed(visible,runs:runs,font:font,ink:UIColor(task?.checked==true && note.penColor==nil ? muted:documentPen),struck:task?.checked==true)
            HStack(alignment:.top,spacing:8) {
                if let task {
                    Button {run("Updating checklist…"){try await onToggleChecklist(note,line.id)}} label:{Image(systemName:task.checked ? "checkmark.square.fill":"square").font(.system(size:21)).foregroundColor(gold).frame(width:44,height:44)}
                        .buttonStyle(.plain).accessibilityLabel(task.checked ? "Mark incomplete":"Mark complete")
                        .accessibilityAddTraits(task.checked ? .isSelected:[]).accessibilityIdentifier("detail-check-"+String(line.id))
                }
                if line.quoted {Rectangle().fill(gold).frame(width:3,height:24).accessibilityHidden(true)}
                if line.list == "bullet" {
                    Text("•").font(.system(size:19)).foregroundColor(gold).accessibilityHidden(true)
                } else if line.number>0 {
                    Text(String(line.number)+".").font(.system(size:16)).foregroundColor(gold).accessibilityHidden(true)
                }
                if line.callout && visible.isEmpty {
                    // The stored paragraph can be empty: preserve its real
                    // block material without inventing placeholder characters.
                    HStack {
                        Image(systemName:"lightbulb").foregroundColor(gold)
                        Spacer(minLength:12)
                    }.padding(8).frame(minHeight:36)
                        .background(Color(red:181/255.0,green:152/255.0,blue:92/255.0).opacity(0.12),in:RoundedRectangle(cornerRadius:5))
                        .overlay(RoundedRectangle(cornerRadius:5).strokeBorder(gold.opacity(0.52),lineWidth:1))
                        .accessibilityLabel("Empty callout").accessibilityIdentifier("detail-callout-"+String(line.id))
                } else {
                    ExpandedNativeRichText(attributed:styled,identifier:"detail-rich-line-"+String(line.id),linkTint:NotesRichDisplay.linkInk(UIColor(ink)))
                        .frame(maxWidth:.infinity,alignment:.leading)
                }
            }.padding(.leading,CGFloat(line.indent)/4*min(72*typeMultiplier,120*u))
                .padding(.vertical,line.heading ? 5:0).padding(line.quoted && !line.codeBlock && !line.callout ? 8:0)
                .background(line.quoted && !line.codeBlock && !line.callout ? gold.opacity(0.10):Color.clear,in:RoundedRectangle(cornerRadius:8))
        }
    }
    @ViewBuilder private func markdownLine(_ value:String,_ u:CGFloat,_ note:Note,_ lineIndex:Int) -> some View {
        if value.hasPrefix("#") {
            if lineIndex>0 {Rectangle().fill(gold.opacity(0.45)).frame(height:0.7).padding(.leading,50*u)}
            HStack(alignment:.center,spacing:13*u) {
                symbol(lineIndex==0 ? "leaf" : "book",u,38).foregroundColor(gold)
                text(value.trimmingCharacters(in:CharacterSet(charactersIn:"# ")),34,u,serif:true,bold:true).foregroundStyle(documentPen)
            }
        } else if value.hasPrefix("- [ ]") || value.hasPrefix("- [x]") || value.hasPrefix("- [X]") {
            HStack(alignment:.top,spacing:10*u) {
                Button {run("Updating checklist…"){try await onToggleChecklist(note,lineIndex)}} label:{symbol(value.hasPrefix("- [ ]") ? "square" : "checkmark.square.fill",u,27).foregroundColor(gold)}.buttonStyle(.plain).accessibilityLabel(value.hasPrefix("- [ ]") ? "Mark complete" : "Mark incomplete").accessibilityIdentifier("detail-check-"+String(lineIndex))
                text(String(value.dropFirst(5)).trimmingCharacters(in:.whitespaces),27,u).foregroundStyle(documentPen)
            }.padding(.leading,50*u)
        } else if value.hasPrefix(">") {
            HStack(alignment:.top,spacing:11*u){symbol("leaf",u,33).foregroundColor(gold);text(String(value.dropFirst()).trimmingCharacters(in:.whitespaces),26,u,serif:true).italic().foregroundStyle(documentPen)}
                .padding(14*u).frame(maxWidth:.infinity,alignment:.leading).background(plate(16*u))
        } else if value.hasPrefix("- ") {
            HStack(alignment:.top,spacing:10*u) {text("•",27,u).foregroundColor(gold);text(String(value.dropFirst(2)),25,u).foregroundStyle(documentPen)}.padding(.leading,50*u)
        } else {
            legacyInline(value,25,u).padding(.leading,50*u)
        }
    }
    private func legacyInline(_ value:String,_ size:CGFloat,_ u:CGFloat)->some View {
        let projection=RichTextCore.importLegacy(value,kind:.note)
        let font=UIFont.systemFont(ofSize:max(10,size*u)*typeMultiplier)
        return ExpandedNativeRichText(attributed:NotesRichDisplay.attributed(projection.body,runs:projection.runs,font:font,ink:UIColor(documentPen)),identifier:"detail-legacy-text")
            .frame(maxWidth:.infinity,alignment:.leading)
    }
    private func resetCollection() {
        draftCollectionID=nil;draftCollectionExpected=nil;draftName="";chosenTags=[];matchAll=false;requireAttachment=false;collectionDescriptionText="";sheetError=""
    }
    private func prepareCollection(_ value:NoteCollection) {
        draftCollectionID=value.id;draftCollectionExpected=value;draftName=value.name;chosenTags=Set(value.tagIDs);matchAll=value.matchAll;requireAttachment=value.requireAttachment;collectionDescriptionText=value.description;sheetError=""
    }
    private func sheetHeading(_ title:String,icon:String)->some View{
        HStack(spacing:12){
            Image(systemName:icon).font(.system(size:23,weight:.medium))
                .foregroundColor(gold).frame(width:42,height:42).background(plate(14))
                .accessibilityHidden(true)
            Text(title).font(.system(.title2,design:.serif)).foregroundColor(ink)
            Spacer()
        }
    }
    private func sheetAction(_ label:String,icon:String,primary:Bool,action:@escaping ()->Void)->some View{
        Button(action:action){
            HStack(spacing:7){
                Image(systemName:icon).font(.system(size:15,weight:.medium))
                Text(label).font(.system(size:14,weight:.semibold))
            }
            .foregroundColor(primary ? (dark ? rgb(0xffe9c7):.white):ink)
            .padding(.horizontal,15).padding(.vertical,6)
            .frame(minWidth:primary ? 104:74,minHeight:34).background(actionMaterial(primary))
            .frame(minHeight:44).contentShape(Rectangle())
        }.buttonStyle(ExpandedPressStyle())
    }
    private func saveEditSheet(){
        guard !sheetSaving,!pageMutationBusy,let kind=sheet else{return}
        let name=draftName.trimmingCharacters(in:.whitespacesAndNewlines)
        if kind != "noteTags" && name.isEmpty{
            sheetError=kind=="tag" ? "Enter a tag name.":"Enter a collection name."
            return
        }
        let tagID=draftTagID,collectionID=draftCollectionID,note=tagNote
        let expectedTag=draftTagExpected,expectedCollection=draftCollectionExpected
        let colour=draftTagColor,selected=Array(chosenTags).sorted()
        let all=matchAll,attachments=requireAttachment,description=collectionDescriptionText
        if kind=="tag"&&book.tags.contains(where:{$0.id != tagID&&$0.name.caseInsensitiveCompare(name) == .orderedSame}){
            sheetError="Choose a unique tag name.";return
        }
        if (kind=="collection"||kind=="editCollection")&&book.collections.contains(where:{$0.id != collectionID&&$0.name.caseInsensitiveCompare(name) == .orderedSame}){
            sheetError="Choose a unique collection name.";return
        }
        sheetSaving=true;sheetError=""
        Task{@MainActor in
            defer{sheetSaving=false}
            do{
                switch kind{
                case "tag":
                    if tagID != nil {guard let expectedTag else{throw NotesError.changedOnDisk};try await onEditTag(expectedTag,name,colour)}
                    else{try await onCreateTag(name,colour)}
                case "noteTags":
                    guard let note else{throw NotesError.missingNote}
                    try await onSaveNoteTags(note,selected)
                case "editCollection":
                    guard let expectedCollection else{throw NotesError.invalidMetadata}
                    try await onEditCollection(expectedCollection,name,selected,all,attachments,description)
                case "collection":
                    try await onCreateCollection(name,selected,all,attachments,description)
                default:throw NotesError.invalidMetadata
                }
                if sheet==kind{sheet=nil}
            }catch{
                sheetError=(error as? NotesError) == .changedOnDisk
                    ? "This item changed. Review the latest contents and try again."
                    : "Not saved. Your choices are still here."
            }
        }
    }
    @ViewBuilder private var editSheet: some View {
        VStack(alignment:.leading,spacing:16) {
            sheetHeading(sheet=="manageTags" ? "Manage Tags" : sheet=="tag" ? (draftTagID==nil ? "Add Tag" : "Edit Tag") : sheet=="noteTags" ? "Note Tags" : sheet=="editCollection" ? "Edit Collection" : "Create Collection",
                icon:(sheet=="manageTags"||sheet=="noteTags"||sheet=="tag") ? "tag":"square.3.layers.3d")
            if sheet=="manageTags" {
                ScrollView {
                    ForEach(book.tags) {tag in
                        HStack {
                            Button {draftTagID=tag.id;draftTagExpected=tag;draftName=tag.name;draftTagColor=tag.color;sheetError="";sheet="tag"} label:{Label(tag.name,systemImage:"pencil").frame(maxWidth:.infinity,alignment:.leading)}.buttonStyle(.plain).accessibilityIdentifier("tag-edit-"+tag.name)
                            Button(role:.destructive){pendingDeleteTag=tag;showDeleteTag=true}label:{Image(systemName:"trash")}.accessibilityIdentifier("tag-delete-"+tag.name)
                        }.padding(.vertical,8)
                    }
                }
                sheetAction("Add Tag",icon:"plus",primary:true){draftName="";draftTagID=nil;draftTagExpected=nil;draftTagColor=0;sheet="tag"}
                sheetAction("Done",icon:"checkmark",primary:false){sheet=nil}
            } else {
                if sheet != "noteTags" { TextField("Name",text:$draftName).onChange(of:draftName){_ in sheetError=""}.textFieldStyle(.roundedBorder).accessibilityIdentifier(sheet=="tag" ? "tag-name" : "collection-name") }
                if sheet == "tag" {
                    Text("Tag Colour").font(.headline)
                    HStack(spacing:8) {
                        ForEach(tagPalette.indices,id:\.self) { i in
                            Button { draftTagColor=i } label:{
                                Circle().fill(rgb(tagPalette[i])).frame(width:30,height:30)
                                    .overlay { if draftTagColor==i { Image(systemName:"checkmark").foregroundColor(.white).font(.system(size:13,weight:.bold)) } }
                                    .overlay(Circle().stroke(draftTagColor==i ? gold : .clear,lineWidth:2))
                            }.buttonStyle(.plain).accessibilityIdentifier("tag-color-"+String(i)).accessibilityLabel("Tag color "+String(i+1)).accessibilityAddTraits(draftTagColor==i ? .isSelected : [])
                        }
                    }
                }
                if sheet != "tag" {
                    ScrollView {
                        if sheet=="collection" || sheet=="editCollection" {
                            TextField("Description",text:$collectionDescriptionText).textFieldStyle(.roundedBorder).accessibilityIdentifier("collection-description")
                            Toggle("Match every selected tag",isOn:$matchAll).accessibilityIdentifier("collection-rules")
                            Toggle("Has attachments",isOn:$requireAttachment).accessibilityIdentifier("collection-has-attachments")
                            Text("Matching tags").font(.headline)
                        }
                        ForEach(book.tags) { tag in
                            Button {if chosenTags.contains(tag.id){chosenTags.remove(tag.id)}else{chosenTags.insert(tag.id)}} label:{ HStack {Text(tag.name); Spacer(); Image(systemName:chosenTags.contains(tag.id) ? "checkmark.square.fill" : "square")}}.buttonStyle(.plain).padding(.vertical,8).accessibilityIdentifier((sheet=="noteTags" ? "note-tag-" : "collection-tag-")+tag.name)
                        }
                        if sheet=="collection" && !book.collections.isEmpty {
                            Divider()
                            Text("Manage collections").font(.headline)
                            ForEach(book.collections) { collection in
                                HStack {
                                    Button {if collection.paperRules != nil{sheet=nil;onNavigate(.collectionForm(collection.id))}else{prepareCollection(collection);sheet="editCollection"}} label:{Label(collection.name,systemImage:"pencil").frame(maxWidth:.infinity,alignment:.leading)}.buttonStyle(.plain)
                                    Button(role:.destructive){pendingDeleteCollection=collection;showDeleteCollection=true}label:{Image(systemName:"trash")}
                                }.padding(.vertical,8)
                            }
                        }
                    }
                }
                if sheet=="editCollection" {
                    Button(role:.destructive){pendingDeleteCollection=draftCollectionExpected;showDeleteCollection=true}label:{Label("Delete Collection",systemImage:"trash")}.accessibilityIdentifier("collection-delete")
                }
                HStack {
                    sheetAction("Cancel",icon:"xmark",primary:false){sheet=nil}
                    Spacer()
                    sheetAction(sheetSaving ? "Saving…" : "Save",icon:sheetSaving ? "clock":"checkmark",primary:true){saveEditSheet()}
                        .accessibilityIdentifier(sheet=="tag" ? "save-tag" : sheet=="noteTags" ? "save-note-tags" : "save-collection")
                }
            }
            if !sheetError.isEmpty {Label(sheetError,systemImage:"exclamationmark.circle").foregroundColor(.red).font(.footnote).accessibilityIdentifier("expanded-save-feedback")}
            if pageMutationBusy{ProgressView(mutationLabel).accessibilityIdentifier("expanded-mutation-progress")}
        }.padding(24).foregroundStyle(ink).disabled(sheetSaving || pageMutationBusy).interactiveDismissDisabled(sheetSaving || pageMutationBusy).presentationDetents([.medium,.large]).modifier(ExpandedSheetSurface(color: paper ? paperPalette.surface:dark ? rgb(0x17222c) : rgb(0xf8efe2)))
        .overlay{
            if showDeleteTag{
                NotesDecisionCard(title:"Delete tag?",message:"This removes the tag from notes and collection rules. Your notes are preserved.",confirm:"Delete",cancel:"Cancel",destructive:true,headerGlyph:"tag",confirmGlyph:"trash",action:{
                    showDeleteTag=false
                    if let tag=pendingDeleteTag{run("Deleting tag…"){try await onDeleteTag(tag)}}
                    pendingDeleteTag=nil
                },dismiss:{showDeleteTag=false;pendingDeleteTag=nil})
            }else if showDeleteCollection{
                NotesDecisionCard(title:"Delete collection?",message:"This removes the collection, not the notes it contains.",confirm:"Delete",cancel:"Cancel",destructive:true,headerGlyph:"square.3.layers.3d",confirmGlyph:"trash",action:{
                    showDeleteCollection=false
                    if let item=pendingDeleteCollection{run("Deleting collection…",{try await onDeleteCollection(item)},onSuccess:{
                        if case .collection(let active)=destination,active==item.id{shouldPopAfterDelete=true}
                        sheet=nil
                    })}
                    pendingDeleteCollection=nil
                },dismiss:{showDeleteCollection=false;pendingDeleteCollection=nil})
            }
        }
    }
}

// A decorative scaled native composition of the real current Home. It is
// never a screen image, has no fake OS status or inert nested controls, and
// the surrounding Light/Dark button remains the one actual action.
private struct PaperThemeHomeMiniature:View{
    let p:GrapseePaperPalette
    let greeting,date:String
    let pinned,recent:[Note]
    private let quick:[(String,String)]=[("New Note","new_note"),("Checklist","checklist"),("Scan","scan"),("Draw","draw")]
    private let shortcuts:[(String,String)]=[("Folders","folders"),("Tags","tags"),("Collections","collections"),("Archive","archive")]
    private let tabs:[(String,String)]=[("Notes","notes_current"),("Folders","folder_tab"),("","create"),("Tags","tag_tab"),("More","more_tab")]
    var body:some View{
        GeometryReader{geo in
            let scale=min(geo.size.width/136,geo.size.height/302)
            miniature.frame(width:136,height:302)
                .scaleEffect(scale,anchor:.center)
                .frame(width:geo.size.width,height:geo.size.height)
        }.background(p.background,in:RoundedRectangle(cornerRadius:13))
            .clipShape(RoundedRectangle(cornerRadius:13))
            .environment(\.dynamicTypeSize,.medium)
            .allowsHitTesting(false)
    }
    private var miniature:some View{
        VStack(alignment:.leading,spacing:0){
            brand
            hero.padding(.top,4)
            quickActions.padding(.top,4)
            line.padding(.top,4)
            pinnedSection.padding(.top,4)
            recentSection.padding(.top,6)
            Spacer(minLength:2)
            line
            shortcutsBar.padding(.top,3).padding(.bottom,4)
            line
            tabBar.padding(.top,2)
        }.padding(.horizontal,8).padding(.top,14).padding(.bottom,7)
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            .background(p.background)
    }
    private var line:some View{Rectangle().fill(p.divider).frame(height:0.3)}
    private var brand:some View{
        HStack(spacing:2){
            PaperHomeArt(name:"feather",dark:p.dark).frame(width:12.7,height:12.1)
            PaperCopy(value:"Grapsee Notes",size:5.8,bold:true,color:p.text).lineLimit(1)
            Spacer(minLength:1)
            PaperHomeArt(name:"search",dark:p.dark).frame(width:9.8,height:9.5)
            GrapseePaperIcon(name:"Bell",size:7.6,color:p.text).padding(.leading,2)
        }.frame(height:15)
    }
    private var hero:some View{
        HStack(spacing:2){
            VStack(alignment:.leading,spacing:2){
                PaperCopy(value:date,size:4.4,color:p.secondary).lineLimit(1)
                PaperCopy(value:greeting,size:10,bold:true,color:p.text).lineLimit(1).minimumScaleFactor(0.6)
                    .overlay(alignment:.bottomTrailing){PaperHomeArt(name:"greeting_stroke",dark:p.dark).frame(width:31.9,height:3.2).offset(y:2)}
            }.frame(maxWidth:.infinity,alignment:.leading)
            PaperHomeArt(name:"sleeping_kitten",dark:p.dark).frame(width:45.8,height:29.8)
        }.frame(height:30)
    }
    private var quickActions:some View{
        HStack(spacing:2){
            ForEach(quick.indices,id:\.self){index in
                let item=quick[index]
                VStack(spacing:1){
                    PaperHomeArt(name:item.1,dark:p.dark).frame(maxWidth:25).frame(height:17.2)
                    PaperCopy(value:item.0,size:4.1,bold:true,color:p.text).lineLimit(1).minimumScaleFactor(0.7)
                }.frame(maxWidth:.infinity)
            }
        }.frame(height:24)
    }
    private var pinnedSection:some View{
        VStack(alignment:.leading,spacing:2){
            HStack(spacing:2){
                PaperHomeArt(name:"pin",dark:p.dark).frame(width:8.9,height:9.9)
                PaperCopy(value:"Pinned",size:6.2,bold:true,color:p.text)
                Spacer()
                PaperCopy(value:"View all",size:4.3,bold:true,color:p.action)
                GrapseePaperIcon(name:"ChevronRight",size:5.3,color:p.action)
            }.frame(height:13)
            if pinned.isEmpty{PaperCopy(value:"No pinned notes",size:4.6,color:p.secondary).frame(height:65,alignment:.topLeading)}
            else{
                HStack(alignment:.top,spacing:6){
                    ForEach(pinned){note in
                        VStack(alignment:.leading,spacing:1){
                            ZStack(alignment:.bottomLeading){
                                PaperRibbon().fill(note.resolvedArtworkIndex%2==0 ? Color(red:0.67,green:0.42,blue:0.80):Color(red:0.99,green:0.72,blue:0.16))
                                    .frame(width:3,height:4.5).offset(x:4,y:3.8)
                                PaperNoteArtwork(note:note,dark:p.dark).aspectRatio(160.0/177.0,contentMode:.fit).clipShape(RoundedRectangle(cornerRadius:4))
                            }.padding(.bottom,4)
                            PaperCopy(value:note.displayTitle,size:4.7,bold:true,color:p.text).lineLimit(1)
                            PaperCopy(value:paperHomeTimestamp(note.updatedAt),size:4,color:p.secondary).lineLimit(1)
                        }.frame(maxWidth:.infinity,alignment:.topLeading)
                    }
                    if pinned.count==1{Color.clear.frame(maxWidth:.infinity).frame(height:1)}
                }.frame(height:76,alignment:.top)
            }
        }
    }
    private var recentSection:some View{
        VStack(alignment:.leading,spacing:2){
            HStack{
                PaperCopy(value:"Recent Notes",size:6.2,bold:true,color:p.text)
                Spacer()
                PaperHomeArt(name:"view_filter",dark:p.dark).frame(width:8.2,height:7)
            }.frame(height:11)
            if recent.isEmpty{PaperCopy(value:"No recent notes",size:4.6,color:p.secondary).frame(height:34,alignment:.topLeading)}
            else{
                ForEach(recent){note in
                    HStack(spacing:4){
                        PaperNoteArtwork(note:note,dark:p.dark).frame(width:18.9,height:15.1).clipShape(RoundedRectangle(cornerRadius:3.4))
                        VStack(alignment:.leading,spacing:1){
                            PaperCopy(value:note.displayTitle,size:5.1,bold:true,color:p.text).lineLimit(1)
                            PaperCopy(value:paperHomeTimestamp(note.updatedAt),size:4.2,color:p.secondary).lineLimit(1)
                        }.frame(maxWidth:.infinity,alignment:.leading)
                        GrapseePaperIcon(name:"Ellipsis",size:6.8,color:p.text)
                    }.frame(height:17)
                }
            }
        }
    }
    private var shortcutsBar:some View{
        HStack(spacing:1){
            ForEach(shortcuts.indices,id:\.self){index in
                let item=shortcuts[index]
                VStack(spacing:1){
                    PaperHomeArt(name:item.1,dark:p.dark).frame(maxWidth:13).frame(height:9.5)
                    PaperCopy(value:item.0,size:3.9,color:p.text).lineLimit(1).minimumScaleFactor(0.7)
                }.frame(maxWidth:.infinity)
            }
        }.frame(height:17)
    }
    private var tabBar:some View{
        HStack(spacing:1){
            ForEach(tabs.indices,id:\.self){index in
                let item=tabs[index]
                VStack(spacing:1){
                    PaperHomeArt(name:item.1,dark:p.dark).frame(maxWidth:item.0.isEmpty ? 15.3:12.5).frame(height:item.0.isEmpty ? 16.2:8.2)
                    if !item.0.isEmpty{PaperCopy(value:item.0,size:4,bold:item.0=="Notes",color:item.0=="Notes" ? p.action:p.secondary).lineLimit(1)}
                }.frame(maxWidth:.infinity)
            }
        }.frame(height:17)
    }
}

private struct PaperPDFReadKey:Equatable{
    let noteID:UUID
    let files:[NoteAttachment]
}
private struct ExpandedRichLine: Identifiable {
    let id:Int
    let start:Int
    let text:String
    let list:String?
    let number:Int
    let indent:Int
    let heading:Bool
    let quoted:Bool
    let codeBlock:Bool
    let callout:Bool
    let runs:[RichRun]
}
private func expandedRichLines(_ note:Note)->[ExpandedRichLine] {
    var offset=0,cursor=0
    var numbers=NotesWritingListCounter()
    let documentLength=note.body.utf16.count
    let sorted=note.richRuns.sorted{$0.start<$1.start}
    var active:[RichRun]=[]
    return note.body.components(separatedBy:"\n").enumerated().map { index,line in
        let end=offset+line.utf16.count,limit=min(end+1,documentLength)
        active.removeAll{$0.end<=offset}
        while cursor<sorted.count && sorted[cursor].start<limit {
            if sorted[cursor].end>offset{active.append(sorted[cursor])};cursor+=1
        }
        let block=offset<limit ? active : []
        let list=block.first(where:{$0.key=="list"})?.value
        let indent=min(4,max(0,Int(block.first(where:{$0.key=="indent"})?.value ?? "0") ?? 0))
        let quoted=block.contains{$0.key=="quote"&&$0.value=="true"}
        let number=numbers.next(kind:(list=="numbered"||list=="ordered") ? "numbered":nil,level:indent)
        let result=ExpandedRichLine(id:index,start:offset,text:line,list:list,number:number,indent:indent,heading:block.contains{$0.key=="heading"},quoted:quoted,codeBlock:block.contains{$0.key=="code-block"&&$0.value=="true"},callout:block.contains{$0.key=="callout"&&$0.value=="true"},runs:block)
        offset=end+1
        return result
    }
}
/// Use the exact same persisted task grammar as the editor, search,
/// share and checklist mutations; never trim user-authored leading spaces.
private func expandedTask(_ line:String)->(text:String,checked:Bool,prefixUTF16:Int)? {
    guard let task=RichTextCore.parseTaskLine(line) else{return nil}
    return (task.text,task.checked,task.prefixLength)
}
/// UIKit's native attributed read-only text is selectable, supports explicit
/// selected URL links, and lays out with real dynamic width and height. No
/// editable control, hidden placeholder, or serialized Markdown is displayed.
struct ExpandedNativeRichText:UIViewRepresentable {
    let attributed:NSAttributedString
    let identifier:String
    var linkTint:UIColor?=nil
    func makeUIView(context:Context)->UITextView {
        // Use the editor's actual TextKit paragraph layout for code blocks and
        // inline formatting; links are selectable only in this read-only view.
        let storage=NSTextStorage(),layout=NotesWritingLayout(),container=NSTextContainer(size:.zero)
        storage.addLayoutManager(layout);layout.addTextContainer(container)
        let text=UITextView(frame:.zero,textContainer:container);text.isEditable=false;text.isSelectable=true;text.isScrollEnabled=false
        text.backgroundColor = .clear;text.textContainerInset = .zero;text.textContainer.lineFragmentPadding=0
        text.adjustsFontForContentSizeCategory=true;text.dataDetectorTypes=[]
        text.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        text.accessibilityIdentifier=identifier
        return text
    }
    func updateUIView(_ text:UITextView,context:Context) {
        if text.attributedText?.isEqual(to:attributed) != true {text.attributedText=attributed}
        if let linkTint {text.linkTextAttributes=[.foregroundColor:linkTint,.underlineStyle:NSUnderlineStyle.single.rawValue]}
        text.accessibilityIdentifier=identifier
    }
    func sizeThatFits(_ proposal:ProposedViewSize,uiView:UITextView,context:Context)->CGSize? {
        guard let width=proposal.width,width>0,width.isFinite else{return nil}
        let fit=uiView.sizeThatFits(CGSize(width:width,height:CGFloat.greatestFiniteMagnitude))
        return CGSize(width:width,height:max(1,ceil(fit.height)))
    }
}


// Actual composite owner + attachment identity: copied notebooks can contain
// equal attachment IDs but a preview/delete may never target another owner.
private struct PaperAttachmentRemoval{
    let snapshot:NotesSnapshot
    let pairs:[(noteId:UUID,attachmentId:String)]
}
private struct PaperAttachmentPreviewRequest:Identifiable{
    let id=UUID()
    let initial:PaperAttachmentEntry
    let pages:[PaperAttachmentEntry]
    init(initial:PaperAttachmentEntry,candidates:[PaperAttachmentEntry]){
        self.initial=initial
        pages=candidates.contains(where:{$0.id==initial.id && $0.file==initial.file}) ? candidates:[initial]
    }
    func contains(_ entry:PaperAttachmentEntry)->Bool{
        pages.contains(where:{$0.id==entry.id && $0.file==entry.file})
    }
}
private struct PaperAttachmentEntry:Identifiable{
    let note:Note
    let file:NoteAttachment
    var id:String{note.id.uuidString+"-"+file.id}
    var ext:String{(file.name as NSString).pathExtension.lowercased()}
    var type:UTType{UTType(filenameExtension:ext) ?? .data}
    var category:String{
        if file.sourceKind == .scan{return "Scans"}
        if file.sourceKind == .image || type.conforms(to:.image){return "Photos"}
        if file.sourceKind == .audio || type.conforms(to:.audio){return "Audio"}
        return "Files"
    }
    var glyph:String{
        if category=="Photos"{return "Image"}
        if category=="Audio"{return "AudioLines"}
        if category=="Scans"{return "ScanText"}
        if isDrawingNoteAttachment(file){return "Brush"}
        return "FileText"
    }
}
private enum PaperAttachmentPixels{
    static func decode(_ data:Data,maximum:Int=1600)->CGImage?{
        guard !data.isEmpty,data.count<=10*1024*1024,
              let source=CGImageSourceCreateWithData(data as CFData,[kCGImageSourceShouldCache:false] as CFDictionary),
              let props=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
              let w=props[kCGImagePropertyPixelWidth] as? NSNumber,let h=props[kCGImagePropertyPixelHeight] as? NSNumber,
              w.intValue>0,h.intValue>0,w.intValue<=16000,h.intValue<=16000,
              Int64(w.intValue)*Int64(h.intValue)<=64_000_000 else{return nil}
        return CGImageSourceCreateThumbnailAtIndex(source,0,[
            kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,
            kCGImageSourceThumbnailMaxPixelSize:maximum,kCGImageSourceShouldCacheImmediately:true
        ] as CFDictionary)
    }
    static func metadata(_ file:NoteAttachment)->String{
        let ext=(file.name as NSString).pathExtension.lowercased()
        if ext=="pdf",let provider=CGDataProvider(data:file.data as CFData),let pdf=CGPDFDocument(provider),pdf.numberOfPages>0{return "\(pdf.numberOfPages) "+(pdf.numberOfPages==1 ? "page":"pages")}
        if let type=UTType(filenameExtension:ext),type.conforms(to:.audio),let player=try? AVAudioPlayer(data:file.data),player.duration.isFinite{
            let seconds=max(0,Int(player.duration.rounded()))
            return String(format:"%02d:%02d",seconds/60,seconds%60)
        }
        if let type=UTType(filenameExtension:ext),type.conforms(to:.image),let source=CGImageSourceCreateWithData(file.data as CFData,nil),
           let props=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
           let width=props[kCGImagePropertyPixelWidth] as? NSNumber,let height=props[kCGImagePropertyPixelHeight] as? NSNumber{
            return "\(width.intValue) × \(height.intValue)"
        }
        return ByteCountFormatter.string(fromByteCount:Int64(file.byteCount),countStyle:.file)
    }
}
private struct PaperAttachmentThumb:View{
    let entry:PaperAttachmentEntry
    @Environment(\.colorScheme) private var scheme
    @State private var image:UIImage?
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    var body:some View{
        GeometryReader{geo in
            ZStack{
                p.fill
                if let image{Image(uiImage:image).resizable().scaledToFill().frame(width:geo.size.width,height:geo.size.height).clipped()}
                else{GrapseePaperIcon(name:entry.glyph,size:28,color:p.secondary)}
            }
        }.task(id:entry.file){
            image=nil
            let data=entry.file.data
            let raster=await Task.detached(priority:.utility){PaperAttachmentPixels.decode(data,maximum:400)}.value
            guard !Task.isCancelled else{return};image=raster.map{UIImage(cgImage:$0)}
        }.accessibilityHidden(true)
    }
}
private struct PaperAttachmentLibraryRow:View{
    let entry:PaperAttachmentEntry
    @Environment(\.colorScheme) private var scheme
    @State private var info=""
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    private var tone:Color{entry.category=="Audio" ? p.action:entry.category=="Scans" ? p.blue:p.destructive}
    var body:some View{
        VStack(spacing:0){
            HStack(spacing:14){
                GrapseePaperIcon(name:entry.glyph,size:22,color:tone).frame(width:44,height:44).background(tone.opacity(0.12),in:RoundedRectangle(cornerRadius:12))
                VStack(alignment:.leading,spacing:3){
                    PaperCopy(value:entry.file.name,size:14.5,bold:true,color:p.text)
                    PaperCopy(value:entry.note.displayTitle+(info.isEmpty ? "":" · "+info),size:12,color:p.secondary)
                }.frame(maxWidth:.infinity,alignment:.leading)
            }.frame(minHeight:75).contentShape(Rectangle())
            Rectangle().fill(p.divider).frame(height:0.7).padding(.leading,58)
        }.task(id:entry.file){
            info=""
            let file=entry.file
            let result=await Task.detached(priority:.utility){PaperAttachmentPixels.metadata(file)}.value
            guard !Task.isCancelled else{return};info=result
        }
    }
}
// This presentation owns only the notebook copy operation. The normal
// settings sheet and every other share/export route remain independent.
private struct PaperNotebookBackupSheetRequest:Identifiable{let id=UUID()}
private struct PaperNotebookBackupRequest:Identifiable,Sendable{let id:UUID;let bytes:Data}

@MainActor private struct PaperNotebookBackupView<Header:View>:View{
    let p:GrapseePaperPalette
    let current:()->Bool
    let capture:()->(FileNotesStore,NotesSnapshot)
    @ViewBuilder let header:()->Header
    @State private var flow=PaperNotebookExportLifecycle()
    @State private var request:PaperNotebookBackupRequest?
    @State private var receipt:String?

    private var busy:Bool{flow.phase != .idle}
    private var progress:String?{
        switch flow.phase{
        case .idle:return nil
        case .preparing:return "Preparing notebook copy…"
        case .presenting:return "Choose where to save the notebook copy."
        case .verifying:return "Checking the saved copy…"
        }
    }
    var body:some View{
        let renderedOwner=flow.actionOwner
        VStack(alignment:.leading,spacing:16){
            header()
            ScrollView{
                VStack(alignment:.leading,spacing:18){
                    PaperCopy(value:"Local notebook",size:19,bold:true,color:p.text)
                    PaperCopy(value:"Cloud synchronization is not available. Export an actual local notebook copy with notes, folders, attachments, archive, Bin and saved versions. Separate drafts, interrupted media, recovery copies, reminders, template preferences and the read-only artwork library is not duplicated into backups.",size:14,color:p.secondary)
                    Button{prepare(renderedOwner:renderedOwner)}label:{
                        Text("Export notebook file").frame(minHeight:44).contentShape(Rectangle())
                    }.disabled(busy).accessibilityIdentifier("paper-backup-export")
                    if let progress{
                        HStack(spacing:8){
                            if case .presenting = flow.phase{}else{ProgressView()}
                            Text(progress)
                        }
                            .font(.subheadline).foregroundColor(p.secondary).accessibilityIdentifier("paper-backup-progress")
                    }
                    if let receipt{
                        PaperCopy(value:receipt,size:14,color:p.text).accessibilityIdentifier("paper-backup-receipt")
                    }
                }.padding(.horizontal,22)
            }
        }.background(p.background.ignoresSafeArea()).buttonStyle(.plain)
            .overlay(alignment:.topLeading){
                if let request{
                    PaperNotebookExportPresenter(request:request,
                        active:{current() && flow.phase == .presenting(request.id)},
                        completion:{result in complete(request,result:result)},
                        cancellation:{cancel(request.id)},dismissed:{awaitReceipt(request.id)})
                        .id(request.id)
                }
            }
    }
    private func prepare(renderedOwner:UUID){
        guard current(),let id=flow.begin(renderedOwner:renderedOwner) else{return}
        receipt=nil
        let (store,expected)=capture()
        Task{
            do{
                let bytes=try await Task.detached(priority:.utility){
                    try store.validatedExportBytes(expected:expected,maximumBytes:64*1024*1024)
                }.value
                guard current(),flow.prepared(id) else{return}
                request=PaperNotebookBackupRequest(id:id,bytes:bytes)
            }catch{
                guard current(),flow.finish(.preparing(id)) else{return}
                if let error=error as? PaperNotebookExportError{receipt=error.localizedDescription}
                else if (error as? NotesError) == .changedOnDisk{receipt="The saved notebook changed. Reopen Settings and try again. No copy was exported."}
                else{receipt="Could not prepare a valid saved notebook copy. No copy was exported. The original notebook was not changed by this operation."}
            }
        }
    }
    private func cancel(_ id:UUID){
        guard current(),request?.id==id,flow.finish(.presenting(id)) else{return}
        request=nil;receipt="Export canceled. The original notebook was not changed by this operation."
    }
    private func awaitReceipt(_ id:UUID){
        // The legacy iOS 16 binding falls before onCompletion, and it has
        // no cancellation callback. Never treat that transition as success
        // or guess whether it was canceled or a late provider response.
        Task{
            try? await Task.sleep(nanoseconds:30_000_000_000)
            guard current(),request?.id==id,flow.finish(.presenting(id)) else{return}
            request=nil;receipt="No save confirmation was received. Check the selected destination before relying on a copy. The original notebook was not changed by this operation."
        }
    }
    private func complete(_ completed:PaperNotebookBackupRequest,result:Result<URL,Error>){
        guard current(),request?.id==completed.id,flow.phase == .presenting(completed.id) else{return}
        let id=completed.id
        // Clear the actual matching presentation before a late Binding
        // setter or native callback could reach a subsequent request.
        request=nil
        switch result{
        case .failure:
            guard flow.finish(.presenting(id)) else{return}
            receipt="The provider did not report a successful export. The original notebook was not changed by this operation."
        case .success(let url):
            guard flow.verify(id) else{return}
            Task{
                let verified=await Task.detached(priority:.utility){
                    PaperNotebookBackupReadback.verify(url,expected:completed.bytes)
                }.value
                guard current(),flow.finish(.verifying(id)) else{return}
                switch verified{
                case .verified:receipt="Notebook copy saved and verified. The exported bytes match the prepared saved notebook exactly."
                case .different:receipt="The provider reported that the copy was saved, but its contents did not match the prepared notebook. Do not rely on this copy."
                case .unavailable:receipt=PaperNotebookBackupReadback.unverifiedMessage
                }
            }
            Task{
                try? await Task.sleep(nanoseconds:30_000_000_000)
                guard current(),flow.finish(.verifying(id)) else{return}
                receipt=PaperNotebookBackupReadback.unverifiedMessage
            }
        }
    }
}

@MainActor private struct PaperNotebookExportPresenter:View{
    let request:PaperNotebookBackupRequest
    let active:()->Bool
    let completion:(Result<URL,Error>)->Void
    let cancellation:()->Void
    let dismissed:()->Void
    @State private var presented=false
    private var nativePresentation:Binding<Bool>{Binding(get:{active() && presented},set:{value in
        guard active() else{return}
        let fell=presented && !value;presented=value
        if fell{dismissed()}
    })}
    private var anchor:some View{
        Color.clear.frame(width:0,height:0).allowsHitTesting(false).accessibilityHidden(true)
            .task{guard !Task.isCancelled,active() else{return};presented=true}
    }
    var body:some View{
        if #available(iOS 17.0,*){
            anchor.fileExporter(isPresented:nativePresentation,document:PaperExportFile(request.bytes),contentTypes:[.json],defaultFilename:"Grapsee-notebook.json",onCompletion:completion,onCancellation:cancellation)
        }else{
            anchor.fileExporter(isPresented:nativePresentation,document:PaperExportFile(request.bytes),contentType:.json,defaultFilename:"Grapsee-notebook.json",onCompletion:completion)
        }
    }
}
private enum PaperNotebookBackupReadback{
    static let unverifiedMessage="The provider reported that the copy was saved, but its contents could not be verified. The original notebook was not changed by this operation."
    // The returned actual user-selected output is the sole authorized URL.
    // No external writes, directory enumeration, or fallback destination.
    static func verify(_ selected:URL,expected:Data)->PaperNotebookCopyVerification{
        guard selected.isFileURL else{return .unavailable}
        let scoped=selected.startAccessingSecurityScopedResource()
        defer{if scoped{selected.stopAccessingSecurityScopedResource()}}
        var coordinationError:NSError?,result:PaperNotebookCopyVerification = .unavailable
        NSFileCoordinator().coordinate(readingItemAt:selected,options:.withoutChanges,error:&coordinationError){url in
            do{result=try inspectPaperNotebookCopy(at:url,expected:expected)}
            catch{result = .unavailable}
        }
        return coordinationError==nil ? result:.unavailable
    }
}

private struct PaperExportFile:FileDocument{
    static var readableContentTypes:[UTType]{[.data]}
    let data:Data
    init(_ data:Data){self.data=data}
    init(configuration:ReadConfiguration)throws{guard let data=configuration.file.regularFileContents else{throw NotesError.invalidMetadata};self.data=data}
    func fileWrapper(configuration:WriteConfiguration)throws->FileWrapper{FileWrapper(regularFileWithContents:data)}
}
private struct PaperShareBundle:Identifiable,Sendable{let id=UUID();let directory:URL;let urls:[URL]}
private enum PaperExportLocal{
    static func name(_ source:String,fallback:String)->String{
        let safe=source.replacingOccurrences(of:"/",with:"_").replacingOccurrences(of:"\\",with:"_").components(separatedBy:.controlCharacters).joined().trimmingCharacters(in:.whitespacesAndNewlines)
        guard !safe.isEmpty,safe != ".",safe != ".." else{return fallback}
        if safe.count<=120{return safe}
        let ext=(safe as NSString).pathExtension
        let base=String((safe as NSString).deletingPathExtension.prefix(105))
        return ext.isEmpty ? base:base+"."+String(ext.prefix(12))
    }
    static func make(_ files:[(String,Data)])throws->PaperShareBundle{
        let directory=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        do{
            try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:false)
            var urls:[URL]=[]
            for (name,data) in files{
                guard !data.isEmpty,data.count<=32*1024*1024 else{throw NotesError.invalidMetadata}
                let url=directory.appendingPathComponent(Self.name(name,fallback:"Note"))
                guard !urls.contains(url) else{throw NotesError.invalidMetadata}
                try data.write(to:url,options:[.atomic,.completeFileProtection]);urls.append(url)
            }
            return PaperShareBundle(directory:directory,urls:urls)
        }catch{try? FileManager.default.removeItem(at:directory);throw error}
    }
}
private struct PaperActivitySheet:UIViewControllerRepresentable{
    let bundle:PaperShareBundle
    let finish:()->Void
    func makeUIViewController(context:Context)->UIActivityViewController{
        let controller=UIActivityViewController(activityItems:bundle.urls,applicationActivities:nil)
        controller.completionWithItemsHandler={_,_,_,_ in DispatchQueue.main.async{finish()}}
        return controller
    }
    func updateUIViewController(_ controller:UIActivityViewController,context:Context){}
}
private struct PaperLocalPDFView:UIViewRepresentable{
    let data:Data
    func makeUIView(context:Context)->PDFView{
        let view=PDFView();view.autoScales=true;view.displayMode = .singlePageContinuous;view.document=PDFDocument(data:data);return view
    }
    func updateUIView(_ view:PDFView,context:Context){}
}
private struct PaperLocalQuickLook:UIViewControllerRepresentable{
    let url:URL
    func makeCoordinator()->Coordinator{Coordinator(url:url)}
    func makeUIViewController(context:Context)->QLPreviewController{
        let controller=QLPreviewController();controller.dataSource=context.coordinator;return controller
    }
    func updateUIViewController(_ controller:QLPreviewController,context:Context){}
    final class Coordinator:NSObject,QLPreviewControllerDataSource{
        let url:URL;init(url:URL){self.url=url}
        func numberOfPreviewItems(in controller:QLPreviewController)->Int{1}
        func previewController(_ controller:QLPreviewController,previewItemAt index:Int)->QLPreviewItem{url as NSURL}
    }
}
private enum PaperDerivativeMode:String,Identifiable{case crop,markup;var id:String{rawValue}}
private struct PaperAttachmentDetail:View{
    let initial:PaperAttachmentEntry
    let pages:[PaperAttachmentEntry]
    let folderName:(String?)->String
    let close:()->Void
    let openParent:(PaperAttachmentEntry)->Void
    let remove:(PaperAttachmentEntry)async throws->Void
    let saveDerivative:(PaperAttachmentEntry,String,Data)async throws->Void
    @State private var selectedID:String?
    @State private var fullscreen=false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var image:UIImage?
    @State private var info=""
    @State private var zoom:CGFloat=1
    @State private var zoomBase:CGFloat=1
    @State private var export=false
    @State private var shared:PaperShareBundle?
    @State private var shareCleanup:URL?
    @State private var preview:PaperShareBundle?
    @State private var previewCleanup:URL?
    @State private var nativePreview=false
    @State private var editMode:PaperDerivativeMode?
    @State private var details=false
    @State private var confirmDelete=false
    @State private var busy=false
    @State private var error:String?
    @State private var active=true
    @State private var life=UUID()
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    private var entry:PaperAttachmentEntry{pages.first(where:{$0.id==(selectedID ?? initial.id)}) ?? initial}
    private var pageIndex:Int{pages.firstIndex(where:{$0.id==entry.id}) ?? 0}
    private var positionLabel:String{entry.category=="Photos" ? "\(pageIndex+1) of \(max(1,pages.count))":"Attachment"}
    private var byteLabel:String{ByteCountFormatter.string(fromByteCount:Int64(entry.file.byteCount),countStyle:.file)}
    var body:some View{
        GeometryReader{geometry in
            let shortPhoto=entry.category=="Photos" && geometry.size.height<790 && dynamicTypeSize <= .large
            let photoHeight=shortPhoto ? min(440,geometry.size.width):440
        VStack(spacing:0){
            HStack(spacing:0){
                actionIcon("ChevronLeft","Back","paper-attachment-back",close)
                Spacer()
                PaperCopy(value:positionLabel,size:17.2,bold:true,color:p.text).accessibilityIdentifier("paper-attachment-position")
                Spacer()
                actionIcon("Share","Share original","paper-attachment-share"){share()}
                actionIcon("Ellipsis","Details","paper-attachment-more"){details=true}
            }.padding(.horizontal,8)
            ScrollView{
                VStack(alignment:.leading,spacing:shortPhoto ? 9:13){
                    VStack(alignment:.leading,spacing:10){
                        PaperCopy(value:entry.file.name,size:21,bold:true,color:p.text).accessibilityIdentifier("paper-attachment-title")
                        PaperCopy(value:(entry.category=="Photos" ? "Image":(info.isEmpty ? entry.category:info))+" · "+byteLabel,size:12.8,color:p.secondary)
                            .accessibilityIdentifier("paper-attachment-byte-count")
                    }.padding(.horizontal,22).padding(.bottom,shortPhoto ? 7:12)
                    actualPreview(maxPhotoHeight:photoHeight)
                    if entry.category=="Photos"{imageNavigation}
                    Rectangle().fill(p.divider).frame(height:0.7).padding(.horizontal,22).padding(.vertical,shortPhoto ? 7:9)
                    PaperCopy(value:"In this note",size:13,bold:true,color:p.secondary).padding(.horizontal,22)
                    Button{openParent(entry)}label:{
                        HStack(spacing:14){
                            if entry.category=="Photos"{PaperAttachmentThumb(entry:entry).frame(width:55,height:44).clipShape(RoundedRectangle(cornerRadius:10))}
                            else{PaperNoteArtwork(note:entry.note,dark:p.dark).frame(width:55,height:44).clipShape(RoundedRectangle(cornerRadius:10))}
                            VStack(alignment:.leading,spacing:4){PaperCopy(value:entry.note.displayTitle,size:15,bold:true,color:p.text);PaperCopy(value:folderName(entry.note.folderId),size:12.5,color:p.secondary).accessibilityIdentifier("paper-attachment-parent-folder")}
                            Spacer();GrapseePaperIcon(name:"ChevronRight",size:16,color:p.secondary)
                        }.padding(.horizontal,22).frame(minHeight:54).contentShape(Rectangle())
                    }.accessibilityIdentifier("paper-attachment-parent")
                    if let error{PaperCopy(value:error,size:13,color:p.destructive).padding(.horizontal,22)}
                    if busy{ProgressView("Preparing file…")}
                }.padding(.vertical,20)
            }.scrollIndicators(.hidden)
            Rectangle().fill(p.divider).frame(height:0.7)
            HStack(spacing:0){
                bottom("Download","Save","paper-attachment-save"){export=true}
                bottom("Crop","Crop","paper-attachment-crop",enabled:image != nil){editMode = .crop}
                bottom("PencilLine","Mark up","paper-attachment-markup",enabled:image != nil){editMode = .markup}
                bottom("Info","Details","paper-attachment-details"){details=true}
                bottom("Trash2","Delete","paper-attachment-delete"){confirmDelete=true}
            }.padding(.vertical,4).padding(.horizontal,5)
        }
        }.background(p.background.ignoresSafeArea()).buttonStyle(.plain)
            .task(id:entry.id){
                let currentID=entry.id,file=entry.file
                let isPhoto=entry.category=="Photos"
                info="";image=nil;zoom=1;zoomBase=1
                let result=await Task.detached(priority:.utility){(PaperAttachmentPixels.metadata(file),isPhoto ? PaperAttachmentPixels.decode(file.data,maximum:2048):nil)}.value
                guard !Task.isCancelled,entry.id==currentID else{return};info=result.0;image=result.1.map{UIImage(cgImage:$0)}
            }
            .fullScreenCover(isPresented:$fullscreen){
                if let image{PaperAttachmentFullscreen(image:image,name:entry.file.name,close:{fullscreen=false})}
            }
            .fileExporter(isPresented:$export,document:PaperExportFile(entry.file.data),contentType:entry.type,defaultFilename:PaperExportLocal.name(entry.file.name,fallback:"Attachment")){result in
                if case .failure(let failure)=result{error=failure.localizedDescription}
            }
            .sheet(item:$shared,onDismiss:{removeTemporaryShare()}){
                PaperActivitySheet(bundle:$0,finish:{shared=nil})
            }
            .sheet(isPresented:$nativePreview,onDismiss:{removeTemporaryPreview()}){
                if let url=preview?.urls.first{PaperLocalQuickLook(url:url)}
            }
            .sheet(item:$editMode){mode in
                if let image{PaperAttachmentEditSheet(mode:mode,image:image,close:{editMode=nil},save:{data in
                    let stem=(entry.file.name as NSString).deletingPathExtension
                    let suffix=mode == .crop ? "-crop.png":"-markup.png"
                    try await saveDerivative(entry,PaperExportLocal.name(String(stem.prefix(80))+suffix,fallback:"Edited image.png"),data)
                    editMode=nil
                })}
            }
            .sheet(isPresented:$details){detailSheet}
            .confirmationDialog("Delete attached copy?",isPresented:$confirmDelete,titleVisibility:.visible){
                Button("Delete attachment",role:.destructive){
                    let selected=entry
                    busy=true;Task{@MainActor in defer{busy=false};do{try await remove(selected);close()}catch{self.error="The attachment changed or could not be removed."}}
                }
                Button("Cancel",role:.cancel){}
            }message:{Text("Only this note's attachment is removed. The original outside Grapsee is unchanged.")}
            .onAppear{active=true}
            .onDisappear{
                active=false;life=UUID()
                if shared==nil{removeTemporaryShare()}
                if !nativePreview{removeTemporaryPreview()}
            }
    }
    private func go(_ delta:Int){
        let next=pageIndex+delta
        guard !busy,!fullscreen,pages.indices.contains(next) else{return}
        image=nil;info="";zoom=1;zoomBase=1;error=nil;selectedID=pages[next].id
    }
    private var imageNavigation:some View{
        HStack(spacing:0){
            actionIcon("ChevronLeft","Previous image","paper-attachment-previous"){go(-1)}.disabled(pageIndex==0).opacity(pageIndex==0 ? 0.35:1)
            Spacer()
            HStack(spacing:6){
                let first=max(0,min(pageIndex-1,pages.count-3))
                ForEach(first..<min(pages.count,first+3),id:\.self){position in
                    Circle().fill(position==pageIndex ? p.action:p.divider).frame(width:6,height:6)
                }
            }.accessibilityHidden(true)
            Spacer()
            actionIcon("ChevronRight","Next image","paper-attachment-next"){go(1)}.disabled(pageIndex+1>=pages.count).opacity(pageIndex+1>=pages.count ? 0.35:1)
            actionIcon("Maximize2","Expand image","paper-attachment-fullscreen"){fullscreen=true}.disabled(image==nil)
        }.padding(.horizontal,15)
    }
    private func actualPreview(maxPhotoHeight:CGFloat)->some View{
        Group{
            if let image{
                GeometryReader{geo in
                    ScrollView([.horizontal,.vertical],showsIndicators:zoom>1){
                        Image(uiImage:image).resizable().scaledToFit().frame(width:geo.size.width*zoom,height:geo.size.height*zoom)
                    }.gesture(MagnificationGesture().onChanged{value in zoom=max(1,min(6,zoomBase*value))}.onEnded{_ in zoomBase=zoom})
                        .simultaneousGesture(DragGesture(minimumDistance:28).onEnded{value in
                            guard zoom<=1.01,abs(value.translation.width)>55,abs(value.translation.width)>1.6*abs(value.translation.height) else{return}
                            go(value.translation.width<0 ? 1:-1)
                        })
                }.aspectRatio(CGFloat(image.size.width/max(1,image.size.height)),contentMode:.fit).frame(maxHeight:maxPhotoHeight)
                    .accessibilityLabel("Actual attached image").accessibilityIdentifier("paper-attachment-image")
            }else if entry.ext=="pdf"{
                PaperLocalPDFView(data:entry.file.data).frame(height:400).accessibilityIdentifier("paper-attachment-pdf")
            }else{
                VStack(spacing:12){
                    GrapseePaperIcon(name:entry.glyph,size:80,color:p.action)
                    Button("Open original file"){openNative()}.frame(minHeight:44).accessibilityIdentifier("paper-attachment-open-native")
                    PaperCopy(value:"This file opens in the device's native viewer. Image editing is available for images.",size:13,color:p.secondary).multilineTextAlignment(.center)
                }.padding(25).frame(maxWidth:.infinity,minHeight:220).background(p.fill)
            }
        }
    }
    private func actionIcon(_ name:String,_ label:String,_ id:String,_ action:@escaping()->Void)->some View{
        Button(action:action){GrapseePaperIcon(name:name,size:20,color:p.text).frame(width:44,height:44).contentShape(Rectangle())}
            .disabled(busy).accessibilityLabel(label).accessibilityIdentifier(id)
    }
    private func bottom(_ glyph:String,_ label:String,_ id:String,enabled:Bool=true,_ action:@escaping()->Void)->some View{
        Button(action:action){
            VStack(spacing:4){
                GrapseePaperIcon(name:glyph,size:20,color:enabled ? p.text:p.muted)
                PaperCopy(value:label,size:11.2,color:enabled ? p.secondary:p.muted)
            }.frame(maxWidth:.infinity,minHeight:48).contentShape(Rectangle())
        }.disabled(!enabled || busy).accessibilityLabel(label).accessibilityIdentifier(id)
    }
    private var detailSheet:some View{
        VStack(alignment:.leading,spacing:14){
            HStack{PaperCopy(value:"File details",size:20,bold:true,color:p.text);Spacer();Button("Done"){details=false}.frame(minHeight:44)}
            PaperCopy(value:entry.file.name,size:16,bold:true,color:p.text)
            PaperCopy(value:"Type: "+(entry.ext.isEmpty ? "Unknown":entry.ext.uppercased()),size:14,color:p.text)
            PaperCopy(value:"Size: "+ByteCountFormatter.string(fromByteCount:Int64(entry.file.byteCount),countStyle:.file),size:14,color:p.text)
            if !info.isEmpty{PaperCopy(value:info,size:14,color:p.text)}
            PaperCopy(value:entry.file.addedAt.map{"Added "+$0.formatted(date:.abbreviated,time:.shortened)} ?? "Original attachment date not recorded",size:13,color:p.secondary)
            PaperCopy(value:"Note: "+entry.note.displayTitle,size:14,color:p.text)
            Spacer()
        }.padding(22).background(p.background.ignoresSafeArea())
    }
    private func share(){
        guard !busy else{return};busy=true
        let file=entry.file,token=life
        Task{@MainActor in
            defer{busy=false}
            do{let value=try await Task.detached(priority:.userInitiated){try PaperExportLocal.make([(file.name,file.data)])}.value
                guard active,life==token else{try? FileManager.default.removeItem(at:value.directory);return}
                shareCleanup=value.directory;shared=value
            }catch{self.error="The original file could not be prepared for sharing."}
        }
    }
    private func openNative(){
        guard !busy else{return};busy=true
        let file=entry.file,token=life
        Task{@MainActor in
            defer{busy=false}
            do{let value=try await Task.detached(priority:.userInitiated){try PaperExportLocal.make([(file.name,file.data)])}.value
                guard active,life==token else{try? FileManager.default.removeItem(at:value.directory);return}
                previewCleanup=value.directory;preview=value;nativePreview=true
            }catch{self.error="The original file could not be opened."}
        }
    }
    private func removeTemporaryShare(){if let url=shareCleanup{try? FileManager.default.removeItem(at:url)};shareCleanup=nil}
    private func removeTemporaryPreview(){if let url=previewCleanup{try? FileManager.default.removeItem(at:url)};previewCleanup=nil;preview=nil}
}
private struct PaperAttachmentFullscreen:View{
    let image:UIImage
    let name:String
    let close:()->Void
    @Environment(\.colorScheme) private var scheme
    @State private var zoom:CGFloat=1
    @State private var base:CGFloat=1
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    var body:some View{
        VStack(spacing:0){
            HStack{
                PaperCopy(value:name,size:15,bold:true,color:p.text).frame(maxWidth:.infinity,alignment:.leading)
                Button(action:close){GrapseePaperIcon(name:"X",size:22,color:p.text).frame(width:44,height:44).contentShape(Rectangle())}
                    .accessibilityLabel("Close expanded image").accessibilityIdentifier("paper-attachment-fullscreen-close")
            }.padding(.horizontal,15)
            GeometryReader{geo in
                ScrollView([.horizontal,.vertical],showsIndicators:zoom>1){
                    Image(uiImage:image).resizable().scaledToFit().frame(width:geo.size.width*zoom,height:geo.size.height*zoom)
                }.gesture(MagnificationGesture().onChanged{value in zoom=max(1,min(6,base*value))}.onEnded{_ in base=zoom})
                    .onTapGesture(count:2){zoom=zoom>1 ? 1:2;base=zoom}
                    .accessibilityLabel("Expanded attached image").accessibilityIdentifier("paper-attachment-expanded-image")
            }
        }.background(p.background.ignoresSafeArea()).buttonStyle(.plain)
    }
}
private struct PaperMarkupCanvas:UIViewRepresentable{
    @Binding var drawing:PKDrawing
    var ink:UIColor
    var erasing:Bool
    func makeCoordinator()->Coordinator{Coordinator(owner:self)}
    func makeUIView(context:Context)->PKCanvasView{
        let view=PKCanvasView();view.backgroundColor = .clear;view.isOpaque=false;view.drawingPolicy = .anyInput
        view.isScrollEnabled=false;view.delegate=context.coordinator;return view
    }
    func updateUIView(_ view:PKCanvasView,context:Context){
        context.coordinator.owner=self
        if view.drawing.dataRepresentation() != drawing.dataRepresentation(){view.drawing=drawing}
        if erasing{view.tool=PKEraserTool(.vector)}else{view.tool=PKInkingTool(.pen,color:ink,width:5)}
    }
    final class Coordinator:NSObject,PKCanvasViewDelegate{
        var owner:PaperMarkupCanvas;init(owner:PaperMarkupCanvas){self.owner=owner}
        func canvasViewDrawingDidChange(_ canvasView:PKCanvasView){owner.drawing=canvasView.drawing}
    }
}
private struct PaperAttachmentEditSheet:View{
    let mode:PaperDerivativeMode
    let image:UIImage
    let close:()->Void
    let save:(Data)async throws->Void
    @Environment(\.colorScheme) private var scheme
    @State private var left=0.0
    @State private var top=0.0
    @State private var right=1.0
    @State private var bottomEdge=1.0
    @State private var drawing=PKDrawing()
    @State private var canvasSize=CGSize.zero
    @State private var ink:Color = .red
    @State private var erasing=false
    @State private var busy=false
    @State private var error:String?
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    var body:some View{
        VStack(spacing:10){
            HStack{
                Button("Cancel",action:close).frame(minHeight:44).disabled(busy)
                Spacer()
                PaperCopy(value:mode == .crop ? "Crop copy":"Mark up copy",size:18,bold:true,color:p.text)
                Spacer()
                Button("Save copy"){apply()}.frame(minHeight:44).disabled(busy).accessibilityIdentifier("paper-attachment-edit-apply")
            }.padding(.horizontal,20)
            GeometryReader{geo in
                let aspect=image.size.width/max(1,image.size.height)
                let width=min(geo.size.width,geo.size.height*aspect),height=width/aspect
                ZStack{
                    Image(uiImage:image).resizable().scaledToFit().frame(width:width,height:height)
                    if mode == .crop{
                        Rectangle().strokeBorder(p.action,lineWidth:2)
                            .frame(width:width*CGFloat(right-left),height:height*CGFloat(bottomEdge-top))
                            .position(x:width*CGFloat((left+right)/2),y:height*CGFloat((top+bottomEdge)/2))
                    }else{PaperMarkupCanvas(drawing:$drawing,ink:UIColor(ink),erasing:erasing).frame(width:width,height:height)}
                }.frame(width:width,height:height)
                    .onAppear{canvasSize=CGSize(width:width,height:height)}
                    .onChange(of:width){_ in
                        let next=CGSize(width:width,height:height)
                        if canvasSize.width>0,canvasSize.height>0,!drawing.strokes.isEmpty{
                            drawing=drawing.transformed(using:CGAffineTransform(scaleX:next.width/canvasSize.width,y:next.height/canvasSize.height))
                        }
                        canvasSize=next
                    }
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
            }.frame(maxHeight:.infinity)
            if mode == .crop{
                VStack{
                    Slider(value:$left,in:0...max(0.01,right-0.05)){Text("Left edge")}.accessibilityIdentifier("paper-crop-left")
                    Slider(value:$right,in:min(0.99,left+0.05)...1){Text("Right edge")}.accessibilityIdentifier("paper-crop-right")
                    Slider(value:$top,in:0...max(0.01,bottomEdge-0.05)){Text("Top edge")}.accessibilityIdentifier("paper-crop-top")
                    Slider(value:$bottomEdge,in:min(0.99,top+0.05)...1){Text("Bottom edge")}.accessibilityIdentifier("paper-crop-bottom")
                }.tint(p.action).padding(.horizontal,22)
            }else{
                HStack{
                    ColorPicker("Ink",selection:$ink,supportsOpacity:false)
                    Button(erasing ? "Pen":"Eraser"){erasing.toggle()}
                    Button("Clear markup"){drawing=PKDrawing()}.disabled(drawing.strokes.isEmpty)
                }.padding(.horizontal,22).frame(minHeight:44)
            }
            PaperCopy(value:"Edits attach a new image copy, up to 2048 pixels per side. The original file is kept.",size:12,color:p.secondary).padding(.horizontal,22)
            if let error{PaperCopy(value:error,size:13,color:p.destructive).padding(.horizontal,22)}
            if busy{ProgressView()}
        }.padding(.vertical,8).background(p.background.ignoresSafeArea()).interactiveDismissDisabled(busy)
    }
    private func apply(){
        guard !busy,let raster=image.cgImage else{return}
        let result:UIImage?
        if mode == .crop{
            let w=CGFloat(raster.width),h=CGFloat(raster.height)
            let rect=CGRect(x:w*CGFloat(left),y:h*CGFloat(top),width:w*CGFloat(right-left),height:h*CGFloat(bottomEdge-top)).integral
                .intersection(CGRect(x:0,y:0,width:w,height:h))
            result=raster.cropping(to:rect).map{UIImage(cgImage:$0)}
        }else{
            guard canvasSize.width>0,canvasSize.height>0 else{return}
            let size=CGSize(width:CGFloat(raster.width),height:CGFloat(raster.height))
            let format=UIGraphicsImageRendererFormat();format.scale=1
            result=UIGraphicsImageRenderer(size:size,format:format).image{_ in
                image.draw(in:CGRect(origin:.zero,size:size))
                let overlay=drawing.image(from:CGRect(origin:.zero,size:canvasSize),scale:size.width/canvasSize.width)
                overlay.draw(in:CGRect(origin:.zero,size:size))
            }
        }
        guard let data=result?.pngData(),!data.isEmpty,data.count<=10*1024*1024 else{error="This edited image exceeds the attachment limit.";return}
        busy=true
        Task{@MainActor in defer{busy=false};do{try await save(data)}catch{self.error="The edited copy could not be saved. The original is unchanged."}}
    }
}


private enum PaperNoteShareFormat:String,CaseIterable,Identifiable,Sendable{
    case pdf="PDF document",text="Plain text",png="Image",markdown="Markdown"
    var id:String{rawValue}
    var extensionName:String{switch self{case .pdf:return "pdf";case .text:return "txt";case .png:return "png";case .markdown:return "md"}}
    var action:String{switch self{case .pdf:return "Share PDF";case .text:return "Share text";case .png:return "Share PNG";case .markdown:return "Share Markdown"}}
    var glyph:String{switch self{case .pdf:return "FileText";case .text:return "FileType";case .png:return "Image";case .markdown:return "FileCode"}}
    var subtitle:String{
        switch self{case .pdf:return "Keep the page layout and images";case .text:return "Just the words and lists";case .png:return "Save the page as a PNG";case .markdown:return "Keep headings, links and checklists"}
    }
}
private enum PaperNoteExport{
    static func cover(_ note:Note,dark:Bool)->UIImage?{
        guard note.hideCover != true else{return nil}
        if let selected=note.coverVisual{return UIImage(data:selected.display)}
        if let custom=note.customCover{return UIImage(data:custom.data)}
        if let asset=PaperDocumentCoverGeometry.asset(paperIndex:note.paperCoverIndex,artworkIndex:note.artworkIndex,dark:dark){
            return UIImage(named:asset)
        }
        if note.paperCoverIndex != nil || note.artworkIndex != nil{return nil}
        let names=["paper_p2","paper_p3",dark ? "paper_book0d":"paper_book0l",dark ? "paper_book1d":"paper_book1l"]
        return UIImage(named:names[note.resolvedArtworkIndex%4])
    }
    // Export exactly the optional state the writer chose; never generate dates,
    // author names or stars as samples. Detached groups retain their user values.
    private static func templateDetails(_ note:Note)->[String]{
        guard let model=note.templatePresentation else{return []}
        var lines:[String]=[]
        if let month=model.selectedMonth{lines.append("Calendar month: "+month)}
        if !model.completedDates.isEmpty{lines.append("Completed dates: "+model.completedDates.joined(separator:", "))}
        let ranges=model.fieldRanges(body:note.body)
        for (index,g) in model.groups.enumerated(){
            guard let stars=model.ratings[g.id] else{continue}
            let name=g.fields.first.flatMap{ranges?[$0.id]}.map{(note.body as NSString).substring(with:$0)}
            let label=name?.trimmingCharacters(in:.whitespacesAndNewlines)
            lines.append((label?.isEmpty==false ? String(label!.prefix(240)):"Book "+String(index+1))+": "+String(stars)+" / 5")
        }
        return lines
    }
    private struct TemplateArt{
        let caption:String
        let name:String
        let image:UIImage
    }
    private static func templateArt(_ note:Note,dark:Bool)throws->[TemplateArt]{
        guard let m=note.templatePresentation else{return []}
        return try m.groups.flatMap{PaperDocumentMedia.slots(m.templateId,group:$0.key)}.filter{!m.hiddenDefaultMedia.contains($0)}.map{slot in
            guard let image=UIImage(named:PaperDocumentMedia.asset(slot,dark:dark)) else{throw NotesError.invalidMetadata}
            return TemplateArt(caption:PaperDocumentMedia.description(slot),name:"template-"+slot+".png",image:image)
        }
    }
    static func render(_ note:Note,format:PaperNoteShareFormat,includeCover:Bool,dark:Bool)throws->PaperShareBundle{
        let withCover=includeCover && note.hideCover != true
        let stem=String(PaperExportLocal.name(note.displayTitle,fallback:"Note").prefix(90))
        let coverImage=withCover ? cover(note,dark:dark):nil
        if withCover && coverImage==nil{throw NotesError.invalidMetadata}
        var files:[(String,Data)]=[]
        let stickerText=note.stickers.isEmpty ? "":"\n\nStickers (artwork not embedded in text; choose PDF or PNG for images):\n"+note.stickers.map{"• "+$0.art.title}.joined(separator:"\n")
        let stickerMarkdown=note.stickers.isEmpty ? "":"\n\n## Stickers\n\nArtwork is not embedded in Markdown. Choose PDF or PNG for images.\n\n"+note.stickers.map{"- "+escape($0.art.title)}.joined(separator:"\n")
        let details=templateDetails(note)
        let detailText=details.isEmpty ? "":"\n\n"+details.joined(separator:"\n")
        let art=(format == .text || format == .markdown) ? try templateArt(note,dark:dark):[]
        var portableFiles:[String:Data]=[:],plainVisuals="",markdownVisuals=""
        func addVisual(_ v:PaperVisual,_ role:String)throws{
            let ext=v.record.sourceType.rawValue
            let name="visual-"+v.record.sourceSha256+"."+ext
            if let existing=portableFiles[name],existing != v.source{throw NotesError.invalidDocument}
            portableFiles[name]=v.source
            let label=v.record.alt.isEmpty ? role:v.record.alt
            let state=v.record.frameCount>1 ? " (animated GIF)":""
            plainVisuals+="\n"+role+": "+label+state+" ("+name+")"
            markdownVisuals+="\n\n"+escape(role+state)+": !["+escape(label)+"]("+name+")"
        }
        if format == .text || format == .markdown{
            for item in note.inlineVisuals ?? []{try addVisual(item.visual,"In-note image")}
            if let v=note.paperVisual{try addVisual(v,"Writing paper")}
            if withCover,let v=note.coverVisual{try addVisual(v,"Original cover")}
        }
        switch format{
        case .text:
            files.append((stem+".txt",Data((note.displayTitle+"\n\n"+plainShareNoteBody(note)+detailText+stickerText+plainVisuals+art.map{"\nIllustration: "+$0.caption+" ("+$0.name+")"}.joined()).utf8)))
            if let coverImage,let bytes=coverImage.pngData(){files.append((stem+"-cover.png",bytes))}
        case .markdown:
            let coverFile="cover.png"
            let header=withCover ? "![Cover]("+coverFile.replacingOccurrences(of:" ",with:"%20")+")\n\n":""
            let meta=details.isEmpty ? "":"\n\n"+details.map{escape($0)}.joined(separator:"  \n")
            let artLinks=art.map{"\n\n!["+escape($0.caption)+"]("+$0.name+")"}.joined()
            let output="# "+escape(note.displayTitle)+"\n\n"+header+markdown(note)+meta+stickerMarkdown+artLinks+markdownVisuals
            files.append((stem+".md",Data(output.utf8)))
            if let coverImage,let data=coverImage.pngData(){files.append((coverFile,data))}
        case .pdf:
            files.append((stem+".pdf",try pdf(note,cover:coverImage,dark:dark)))
        case .png:
            files.append((stem+".png",try png(note,cover:coverImage,dark:dark)))
        }
        if withCover && (format == .text || format == .markdown){
            let expected=(format == .markdown ? "cover.png":stem+"-cover.png")
            guard files.contains(where:{$0.0==expected}) else{throw NotesError.invalidMetadata}
        }
        for item in art{
            guard let bytes=item.image.pngData(),!bytes.isEmpty else{throw NotesError.invalidMetadata}
            files.append((item.name,bytes))
        }
        for name in portableFiles.keys.sorted(){if let data=portableFiles[name]{files.append((name,data))}}
        guard files.reduce(0,{$0+$1.1.count})<=64*1024*1024 else{throw NotesError.invalidMetadata}
        return try PaperExportLocal.make(files)
    }
    private static func escape(_ text:String)->String{
        var result=""
        for character in text{
            if "\\`*_[]{ }<>#|~".contains(character) && character != " "{result+="\\"}
            result.append(character)
        }
        return result
    }
    static func markdown(_ note:Note)->String{
        guard note.richVersion==1 else{return note.body}
        return expandedRichLines(note).map{line in
            let task=note.kind == .checklist ? expandedTask(line.text):nil
            let text=task?.text ?? (note.kind == .checklist ? RichTextCore.checklistProseText(line.text):line.text)
            let start=line.start+(task?.prefixUTF16 ?? (note.kind == .checklist ? RichTextCore.checklistProseOffset(line.text):0))
            let runs=NotesRichDisplay.project(line.runs,onto:NSRange(location:start,length:text.utf16.count))
            if line.codeBlock{return "```\n"+text+"\n```"}
            let prefix:String
            if let task{prefix=task.checked ? "- [x] ":"- [ ] "}
            else if let heading=line.runs.first(where:{$0.key=="heading"}).flatMap({Int($0.value)}){prefix=String(repeating:"#",count:min(6,max(1,heading)))+" "}
            else if line.list=="bullet"{prefix="- "}
            else if line.number>0{prefix=String(line.number)+". "}
            else if line.quoted{prefix="> "}
            else{prefix=""}
            let source=text as NSString
            var cuts=Set([0,source.length])
            for run in runs where run.start>=0 && run.end<=source.length && run.end>run.start{cuts.insert(run.start);cuts.insert(run.end)}
            let sorted=cuts.sorted()
            let body=zip(sorted,sorted.dropFirst()).map{from,to->String in
                let raw=source.substring(with:NSRange(location:from,length:to-from))
                let covering=runs.filter{$0.start<=from && $0.end>=to}
                var result=escape(raw)
                // A run's explicit validated link uses its actual target, not
                // inferred URLs or a remote fetch. Inline wrappers stay local.
                if covering.contains(where:{$0.key=="code" && $0.value=="true"}){
                    let fence=raw.contains("`") ? "``":"`";result=fence+raw+fence
                }else{
                    if covering.contains(where:{$0.key=="bold" && $0.value=="true"}){result="**"+result+"**"}
                    if covering.contains(where:{$0.key=="italic" && $0.value=="true"}){result="*"+result+"*"}
                    if covering.contains(where:{$0.key=="strike" && $0.value=="true"}){result="~~"+result+"~~"}
                    if covering.contains(where:{$0.key=="underline" && $0.value=="true"}){result="<u>"+result+"</u>"}
                }
                if let link=covering.first(where:{$0.key=="link"}),RichTextCore.canonicalValue(key:"link",value:link.value)==link.value{
                    let target=link.value.replacingOccurrences(of:"<",with:"%3C").replacingOccurrences(of:">",with:"%3E").replacingOccurrences(of:" ",with:"%20")
                    result="["+result+"](<"+target+">)"
                }
                return result
            }.joined()
            return String(repeating:"  ",count:line.indent)+prefix+body
        }.joined(separator:"\n")
    }
    private static func document(_ note:Note,cover:UIImage?,dark:Bool,splitStickerPages:Bool)throws->NSAttributedString{
        let p=GrapseePaperPalette(dark:dark)
        let user=NotesPersonalizationUI.colors(note.themeIndex,dark:dark,paper:note.paperColor,pen:note.penColor)
        let ink=UIColor(user?.pen ?? p.text)
        let base=GrapseePaperTypography.uiFont(15.3)
        let result=NSMutableAttributedString(string:"")
        func add(_ text:String,font:UIFont=GrapseePaperTypography.uiFont(15.3),color:UIColor?=nil){
            result.append(NSAttributedString(string:text,attributes:[.font:font,.foregroundColor:color ?? ink]))
        }
        func addImage(_ image:UIImage,width:CGFloat,height:CGFloat){
            let attachment=NSTextAttachment()
            attachment.image=image
            let scale=min(width/max(1,image.size.width),height/max(1,image.size.height))
            attachment.bounds=CGRect(x:0,y:0,width:image.size.width*scale,height:image.size.height*scale)
            result.append(NSAttributedString(attachment:attachment));add("\n\n")
        }
        if let cover{
            if note.coverVisual != nil || PaperDocumentCoverGeometry.hasExplicit(custom:note.customCover,paperIndex:note.paperCoverIndex,
                    artworkIndex:note.artworkIndex,hidden:note.hideCover==true){
                // Same center-fit crop as the live document banner, at the
                // actual 540-point TextKit content width on PDF/PNG. Keep
                // the original full cover bytes for text/Markdown sidecars.
                let width:CGFloat=540
                let height=width/PaperDocumentCoverGeometry.widthToHeight
                let size=CGSize(width:width,height:height)
                guard let actual=PaperDocumentCoverGeometry.centerFillRect(source:cover.size,target:size) else{throw NotesError.invalidMetadata}
                let format=UIGraphicsImageRendererFormat();format.scale=1;format.opaque=false
                let banner=UIGraphicsImageRenderer(size:size,format:format).image{_ in cover.draw(in:actual)}
                let attachment=NSTextAttachment()
                attachment.image=banner;attachment.bounds=CGRect(origin:.zero,size:size)
                result.append(NSAttributedString(attachment:attachment));add("\n\n")
            }else{addImage(cover,width:160,height:177)}
        }
        add(note.displayTitle+"\n",font:GrapseePaperTypography.uiFont(28,bold:true))
        add(note.updatedAt.formatted(date:.abbreviated,time:.shortened)+"\n\n",font:GrapseePaperTypography.uiFont(12.8),color:UIColor(p.secondary))
        let chosen=note.inlineVisuals ?? []
        var position:[String:Int]=[:],drawn=Set<String>()
        if let m=note.templatePresentation,let r=m.fieldRanges(body:note.body){
            for g in m.groups{
                for f in g.fields{if let range=r[f.id]{position[f.id]=NSMaxRange(range)}}
                if let final=g.fields.last.flatMap({r[$0.id]}){position[g.id]=NSMaxRange(final)}
            }
        }
        func visual(_ item:PaperInlineVisual)throws{
            guard let image=UIImage(data:item.visual.display) else{throw NotesError.invalidDocument}
            addImage(image,width:500,height:360)
            if item.visual.record.frameCount>1{add("Animation: still frame in this export.\n",font:GrapseePaperTypography.uiFont(12.8))}
            drawn.insert(item.id)
        }
        if let model=note.templatePresentation,model.layoutAttached,let ranges=model.fieldRanges(body:note.body){
            let accent=UIColor(paperDocumentAccent(model,p))
            func placed(_ anchor:String,_ id:String)throws{
                for item in chosen where item.anchorKind==anchor && item.anchorId==id && !drawn.contains(item.id){try visual(item)}
            }
            func authored(_ slot:String,_ size:CGFloat)throws{
                guard !model.hiddenDefaultMedia.contains(slot) else{return}
                guard let image=UIImage(named:PaperDocumentMedia.asset(slot,dark:dark)) else{throw NotesError.invalidMetadata}
                addImage(image,width:size,height:size)
            }
            if model.templateId=="paper-daily-journal"{try authored("k8",60)}
            if model.templateId=="paper-project-brief"{add("⚑\n",font:base,color:accent)}
            for g in model.groups{
                let style=PaperDocumentSectionStyle.resolve(g.kind)
                let panel:[PaperDocumentSectionStyle]=[.actionLedger,.evidence,.ledger,.memory,.ideaCards,.questionBlocks,.comparison,.cornell]
                let condensed=panel.contains(style)
                let ruled:[PaperDocumentSectionStyle]=[.ruled,.reflection,.ledger,.actionLedger,.evidence,.metadata,.cornell]
                if style == .book{
                    for slot in PaperDocumentMedia.slots(model.templateId,group:g.key){try authored(slot,65)}
                }
                for f in g.fields{
                    guard let r=ranges[f.id] else{throw NotesError.invalidDocument}
                    let canonical=(note.body as NSString).substring(with:r)
                    let task=f.kind=="task" ? RichTextCore.parseTaskLine(canonical):nil
                    let prefix=task?.prefixLength ?? 0,visible=task?.text ?? canonical
                    let size:CGFloat=f.kind=="heading" ? 18:15.3
                    let color=f.kind=="heading" ? accent:ink
                    let font=GrapseePaperTypography.uiFont(size,bold:f.kind=="heading")
                    let start=result.length
                    if style == .dayRail || style == .timeline{add("│  ",font:base,color:accent)}
                    if style == .quote{add("│  ",font:base,color:accent)}
                    if let task{add(task.checked ? "☑  ":"☐  ",font:font,color:color)}
                    let rows=NotesRichDisplay.attributed(visible,runs:NotesRichDisplay.project(note.richRuns,onto:NSRange(location:r.location+prefix,length:visible.utf16.count)),font:font,ink:color,struck:task?.checked==true)
                    result.append(rows);add("\n",font:font,color:color)
                    let attrs=NSMutableParagraphStyle();attrs.paragraphSpacing=f.kind=="heading" ? 6:4;attrs.headIndent=condensed ? 12:0
                    result.addAttribute(.paragraphStyle,value:attrs,range:NSRange(location:start,length:result.length-start))
                    if ruled.contains(style) && f.kind != "heading"{add("────────────────────────\n",font:GrapseePaperTypography.uiFont(10),color:UIColor(p.divider))}
                    try placed("field",f.id)
                }
                if style != .book{for slot in PaperDocumentMedia.slots(model.templateId,group:g.key) where slot != "k8"{try authored(slot,95)}}
                if g.kind=="real-month-grid",let month=model.selectedMonth{
                    add("Calendar month: "+month+"\n",font:GrapseePaperTypography.uiFont(13,bold:true))
                    let completion=model.completedDates
                    if !completion.isEmpty{add("Completed: "+completion.joined(separator:", ")+"\n",font:GrapseePaperTypography.uiFont(13))}
                }
                if g.kind=="editable-book-card",let value=model.ratings[g.id]{add("Rating: "+String(value)+" / 5\n",font:GrapseePaperTypography.uiFont(13,bold:true),color:accent)}
                try placed("group",g.id);add("\n")
            }
            for item in chosen where !drawn.contains(item.id){try visual(item)}
        }else{
        if note.richVersion==1{
            for line in expandedRichLines(note){
                let task=note.kind == .checklist ? expandedTask(line.text):nil
                let text=task?.text ?? (note.kind == .checklist ? RichTextCore.checklistProseText(line.text):line.text)
                let start=line.start+(task?.prefixUTF16 ?? (note.kind == .checklist ? RichTextCore.checklistProseOffset(line.text):0))
                let runs=NotesRichDisplay.project(line.runs,onto:NSRange(location:start,length:text.utf16.count))
                    .filter{$0.key != "list" && $0.key != "quote" && $0.key != "indent"}
                if let task{add(task.checked ? "☑  ":"☐  ")}
                else if line.list=="bullet"{add("•  ")}
                else if line.number>0{add(String(line.number)+".  ")}
                else if line.quoted{add("│  ")}
                result.append(NotesRichDisplay.attributed(text,runs:runs,font:base,ink:ink,struck:task?.checked==true))
                add("\n")
                let end=line.start+line.text.utf16.count
                for item in chosen where !drawn.contains(item.id){
                    if let id=item.anchorId,let at=position[id],at<=end{try visual(item)}
                }
            }
        }else{
            let imported=RichTextCore.importLegacy(note.body,kind:note.kind)
            result.append(NotesRichDisplay.attributed(imported.body,runs:imported.runs,font:base,ink:ink));add("\n")
        }
        for item in chosen where !drawn.contains(item.id){try visual(item)}
        let details=templateDetails(note)
        if !details.isEmpty{add("\n"+details.joined(separator:"\n")+"\n")}
        for item in try templateArt(note,dark:dark){
            add(item.caption+"\n",font:GrapseePaperTypography.uiFont(12.8),color:UIColor(p.secondary))
            addImage(item.image,width:120,height:130)
        }
        }
        if !note.stickers.isEmpty{
            // Every pixel comes from the actual portable embedded artworks.
            // The export shares the exact body-width/center/rotation model.
            let board=try stickerRaster(note.stickers)
            guard let raster=board.cgImage else{throw NotesError.invalidMetadata}
            let height=raster.height
            let sliceHeight=splitStickerPages ? 640:height
            for top in stride(from:0,to:height,by:sliceHeight){
                let pixels=min(sliceHeight,height-top)
                guard let slice=raster.cropping(to:CGRect(x:0,y:CGFloat(top),width:CGFloat(raster.width),height:CGFloat(pixels))) else{throw NotesError.invalidMetadata}
                let attachment=NSTextAttachment()
                attachment.image=UIImage(cgImage:slice)
                attachment.bounds=CGRect(x:0,y:0,width:CGFloat(raster.width),height:CGFloat(pixels))
                result.append(NSAttributedString(attachment:attachment));add("\n")
            }
        }
        if !note.attachments.isEmpty{
            add("\nAttachments\n",font:GrapseePaperTypography.uiFont(18,bold:true))
            var pixels=0
            for file in note.attachments{
                add(file.name+"\n",font:GrapseePaperTypography.uiFont(13,bold:true))
                let ext=(file.name as NSString).pathExtension
                if let type=UTType(filenameExtension:ext),type.conforms(to:.image){
                    guard let raster=PaperAttachmentPixels.decode(file.data,maximum:900) else{throw NotesError.invalidMetadata}
                    pixels += raster.width*raster.height
                    guard pixels<=12_000_000 else{throw NotesError.invalidMetadata}
                    addImage(UIImage(cgImage:raster),width:500,height:380)
                }
            }
        }
        return result
    }
    private static func stickerRaster(_ stickers:[NoteStickerPlacement])throws->UIImage{
        guard !stickers.isEmpty,validNoteStickers(stickers) else{throw NotesError.invalidMetadata}
        let width:CGFloat=540
        let height=ceil(width*CGFloat(PaperNoteStickerImages.heightUnits(stickers)))
        guard height>0,height<=ceil(width*CGFloat(NoteStickerLimits.maximumHeight)) else{throw NotesError.invalidMetadata}
        let format=UIGraphicsImageRendererFormat();format.scale=1;format.opaque=false
        var failed=false
        let board=UIGraphicsImageRenderer(size:CGSize(width:width,height:height),format:format).image{renderer in
            let context=renderer.cgContext
            for item in stickers{
                // Keep the existing bounded decode cache; do not retain a
                // separate full array of all decoded sticker images.
                guard let image=PaperNoteStickerImages.image(item.art) else{failed=true;return}
                let w=CGFloat(item.width)*width,h=CGFloat(item.height)*width
                context.saveGState()
                context.translateBy(x:CGFloat(item.centerX)*width,y:CGFloat(item.centerY)*width)
                context.rotate(by:CGFloat(item.rotationDegrees)*CGFloat.pi/180)
                image.draw(in:CGRect(x:-w/2,y:-h/2,width:w,height:h))
                context.restoreGState()
            }
        }
        guard !failed else{throw NotesError.invalidMetadata}
        return board
    }
    private static func background(_ note:Note,dark:Bool)->UIColor{
        let palette=GrapseePaperPalette(dark:dark)
        return UIColor(NotesPersonalizationUI.colors(note.themeIndex,dark:dark,paper:note.paperColor,pen:note.penColor)?.background ?? palette.background)
    }
    private static func drawWritingPaper(_ v:PaperVisual?,in bounds:CGRect){
        guard let v,let image=UIImage(data:v.display),let target=PaperDocumentCoverGeometry.centerFillRect(source:image.size,target:bounds.size),
              let ctx=UIGraphicsGetCurrentContext() else{return}
        ctx.saveGState();ctx.clip(to:bounds)
        image.draw(in:target.offsetBy(dx:bounds.minX,dy:bounds.minY),blendMode:.normal,alpha:0.18);ctx.restoreGState()
    }
    static func pdf(_ note:Note,cover:UIImage?,dark:Bool)throws->Data{
        let storage=NSTextStorage(attributedString:try document(note,cover:cover,dark:dark,splitStickerPages:true))
        let manager=NSLayoutManager();storage.addLayoutManager(manager)
        let bounds=CGRect(x:0,y:0,width:612,height:792),margin:CGFloat=36
        var pages:[NSRange]=[]
        var consumed=0
        // TextKit owns actual pagination and glyph/attachment placement. No
        // screenshot, string truncation or placeholder image is exported.
        while consumed<manager.numberOfGlyphs{
            guard pages.count<180 else{throw NotesError.invalidMetadata}
            let container=NSTextContainer(size:CGSize(width:bounds.width-2*margin,height:bounds.height-2*margin))
            container.lineFragmentPadding=0;manager.addTextContainer(container)
            manager.ensureLayout(for:container)
            let range=manager.glyphRange(for:container)
            guard range.length>0,NSMaxRange(range)>consumed else{throw NotesError.invalidMetadata}
            pages.append(range);consumed=NSMaxRange(range)
        }
        guard !pages.isEmpty else{throw NotesError.invalidMetadata}
        let bg=background(note,dark:dark)
        let data=UIGraphicsPDFRenderer(bounds:bounds).pdfData{context in
            for range in pages{
                context.beginPage();bg.setFill();context.cgContext.fill(bounds);drawWritingPaper(note.paperVisual,in:bounds)
                manager.drawBackground(forGlyphRange:range,at:CGPoint(x:margin,y:margin))
                manager.drawGlyphs(forGlyphRange:range,at:CGPoint(x:margin,y:margin))
            }
        }
        guard !data.isEmpty,data.count<=32*1024*1024 else{throw NotesError.invalidMetadata}
        return data
    }
    static func png(_ note:Note,cover:UIImage?,dark:Bool)throws->Data{
        let storage=NSTextStorage(attributedString:try document(note,cover:cover,dark:dark,splitStickerPages:false))
        let manager=NSLayoutManager();storage.addLayoutManager(manager)
        let width:CGFloat=612,margin:CGFloat=36,limit:CGFloat=8192
        let container=NSTextContainer(size:CGSize(width:width-2*margin,height:limit-2*margin));container.lineFragmentPadding=0
        manager.addTextContainer(container);manager.ensureLayout(for:container)
        let range=manager.glyphRange(for:container),used=manager.usedRect(for:container)
        guard NSMaxRange(range)==manager.numberOfGlyphs else{throw NotesError.invalidMetadata}
        let height=max(200,ceil(used.height)+2*margin)
        guard height<=limit else{throw NotesError.invalidMetadata}
        let format=UIGraphicsImageRendererFormat();format.scale=1;format.opaque=true
        let bg=background(note,dark:dark)
        let image=UIGraphicsImageRenderer(size:CGSize(width:width,height:height),format:format).image{context in
            let bounds=CGRect(x:0,y:0,width:width,height:height);bg.setFill();context.cgContext.fill(bounds);drawWritingPaper(note.paperVisual,in:bounds)
            manager.drawBackground(forGlyphRange:range,at:CGPoint(x:margin,y:margin))
            manager.drawGlyphs(forGlyphRange:range,at:CGPoint(x:margin,y:margin))
        }
        guard let data=image.pngData(),data.count<=32*1024*1024 else{throw NotesError.invalidMetadata}
        return data
    }
}
private struct PaperSharePage:View{
    let note:Note
    let folderName:String
    let close:()->Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var format:PaperNoteShareFormat = .pdf
    @State private var includeCover=true
    @State private var busy=false
    @State private var error:String?
    @State private var bundle:PaperShareBundle?
    @State private var cleanup:URL?
    @State private var life=UUID()
    @State private var active=true
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    var body:some View{
        GeometryReader{geometry in
            let short=geometry.size.height<790 && dynamicTypeSize <= .large
        VStack(spacing:0){
            ZStack{
                PaperCopy(value:"Share note",size:17.2,bold:true,color:p.text).accessibilityAddTraits(.isHeader)
                HStack{
                    Button(action:close){GrapseePaperIcon(name:"ChevronLeft",size:23,color:p.text).frame(width:44,height:44).contentShape(Rectangle())}
                        .disabled(busy).accessibilityLabel("Back").accessibilityIdentifier("paper-share-back")
                    Spacer()
                }.padding(.horizontal,8)
            }
            ScrollView{
                VStack(alignment:.leading,spacing:0){
                    VStack(spacing:12){
                        if note.hideCover != true{PaperNoteArtwork(note:note,dark:p.dark,forceCover:true).frame(width:116,height:129).clipped().clipShape(RoundedRectangle(cornerRadius:11)).padding(.bottom,short ? 12:17)}
                        PaperCopy(value:note.displayTitle,size:19,bold:true,color:p.text).multilineTextAlignment(.center)
                        PaperCopy(value:folderName+" · "+paperNotebookDate(note.updatedAt),size:12.5,color:p.secondary).multilineTextAlignment(.center)
                    }.frame(maxWidth:.infinity).padding(.top,short ? 20:24).padding(.bottom,short ? 17:23)
                    Rectangle().fill(p.divider).frame(height:0.7)
                    PaperCopy(value:"Send a copy",size:18,bold:true,color:p.text).padding(.vertical,short ? 17:20)
                    ForEach(PaperNoteShareFormat.allCases){value in
                        Button{format=value;error=nil}label:{
                            HStack(spacing:14){
                                GrapseePaperIcon(name:value.glyph,size:22,color:value==format ? p.action:p.secondary)
                                    .frame(width:44,height:44).background((value==format ? p.action:p.secondary).opacity(0.13),in:RoundedRectangle(cornerRadius:12))
                                VStack(alignment:.leading,spacing:4){
                                    PaperCopy(value:value.rawValue,size:14.5,bold:true,color:p.text)
                                    PaperCopy(value:value.subtitle,size:12,color:p.secondary)
                                }.frame(maxWidth:.infinity,alignment:.leading)
                                ZStack{
                                    Circle().strokeBorder(value==format ? p.action:p.divider,lineWidth:1.2).frame(width:21,height:21)
                                    if value==format{Circle().fill(p.primaryFill).frame(width:12,height:12)}
                                }.frame(width:44,height:44)
                            }.frame(minHeight:70).contentShape(Rectangle())
                        }.disabled(busy || bundle != nil).accessibilityIdentifier("paper-share-format-"+value.extensionName).accessibilityAddTraits(value==format ? .isSelected:[])
                    }
                    Rectangle().fill(p.divider).frame(height:0.7).padding(.top,8)
                    Button{
                        guard note.hideCover != true else{return}
                        includeCover.toggle()
                    }label:{
                        HStack(spacing:10){
                            GrapseePaperIcon(name:"BookImage",size:20,color:p.text)
                            PaperCopy(value:"Include cover",size:14.8,color:p.text)
                            Spacer()
                            Toggle("Include cover",isOn:Binding(get:{note.hideCover != true && includeCover},set:{_ in}))
                                .labelsHidden().tint(p.primaryFill).allowsHitTesting(false).accessibilityHidden(true)
                        }.frame(maxWidth:.infinity,minHeight:54,alignment:.leading).contentShape(Rectangle())
                    }.disabled(busy || bundle != nil || note.hideCover==true)
                        .accessibilityLabel("Include cover").accessibilityValue(note.hideCover != true && includeCover ? "1":"0")
                        .accessibilityAddTraits(note.hideCover != true && includeCover ? .isSelected:[])
                        .accessibilityIdentifier("paper-share-include-cover")
                    if note.hideCover==true{PaperCopy(value:"This note has no cover.",size:12,color:p.secondary)}
                    else if includeCover && (format == .markdown || format == .text){
                        PaperCopy(value:"The cover is shared as a separate image alongside the text file.",size:12,color:p.secondary)
                    }
                    if !note.stickers.isEmpty && (format == .markdown || format == .text){
                        PaperCopy(value:"This format omits sticker artwork. Choose PDF or PNG to include the complete visual sticker region.",size:12,color:p.secondary)
                            .accessibilityIdentifier("paper-share-sticker-format-notice").fixedSize(horizontal:false,vertical:true)
                    }
                    if let error{PaperCopy(value:error,size:13,color:p.destructive).padding(.top,8)}
                }.padding(.horizontal,22).padding(.bottom,12)
            }.scrollIndicators(.hidden)
            Button{prepare()}label:{
                HStack(spacing:10){
                    if busy{ProgressView().tint(p.onPrimary)}else{GrapseePaperIcon(name:"Share",size:19,color:p.onPrimary)}
                    PaperCopy(value:busy ? "Preparing…":format.action,size:15,bold:true,color:p.onPrimary)
                }.frame(maxWidth:.infinity,minHeight:49).background(p.primaryFill,in:RoundedRectangle(cornerRadius:15)).contentShape(Rectangle())
            }.disabled(busy).padding(.horizontal,22).padding(.vertical,7).accessibilityIdentifier("paper-share-send")
        }
        }.background(p.background.ignoresSafeArea()).buttonStyle(.plain)
            .sheet(item:$bundle,onDismiss:{cleanupFiles()}){value in PaperActivitySheet(bundle:value,finish:{bundle=nil})}
            .onAppear{active=true}
            .onDisappear{active=false;life=UUID();if bundle==nil{cleanupFiles()}}
            .interactiveDismissDisabled(busy)
    }
    private func prepare(){
        guard !busy else{return}
        let selected=format,withCover=includeCover && note.hideCover != true,dark=p.dark,token=life,source=note
        busy=true;error=nil
        Task{@MainActor in
            defer{busy=false}
            do{
                let result=try await Task.detached(priority:.userInitiated){try PaperNoteExport.render(source,format:selected,includeCover:withCover,dark:dark)}.value
                guard active,life==token else{try? FileManager.default.removeItem(at:result.directory);return}
                cleanup=result.directory;bundle=result
            }catch{
                if !source.stickers.isEmpty && selected == .png{
                    self.error="The full page with its stickers could not fit in a single PNG. Try PDF; no partial image was prepared."
                }else if !source.stickers.isEmpty && selected == .pdf{
                    self.error="The full note and sticker artwork could not be exported. No partial copy was prepared."
                }else{
                    self.error=selected == .png ? "This note is too large for a single image. Try PDF or text; your writing is unchanged.":"The requested copy could not be prepared. No note was changed."
                }
            }
        }
    }
    private func cleanupFiles(){if let cleanup{try? FileManager.default.removeItem(at:cleanup)};cleanup=nil}
}


/// Dedicated saved-note reminder editor. Date and time are real local
/// Calendar values. This release has verified one-time scheduling only;
/// unsupported recurrence/offsets must never create a fake alarm.
private struct PaperSavedReminderPage:View{
    let note:Note
    let folder:String
    let service:PaperReminderService?
    let close:()->Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var dynamicType
    @State private var selection=Date().addingTimeInterval(3600)
    @State private var loadedDate:Date?
    @State private var repeatMode:PaperReminderRepeat = .once
    @State private var alertMinutes=0
    @State private var zoneID=TimeZone.current.identifier
    @State private var month=Date()
    @State private var existing:PaperReminder?
    @State private var loading=true
    @State private var busy=false
    @State private var readable=false
    @State private var error:String?
    @State private var showTime=false
    @State private var timeCandidate=Date()
    @State private var confirmRemove=false
    @State private var saveOwner=UUID()
    @State private var saveTask:Task<Void,Never>?
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    private var calendar:Calendar{var value=Calendar.current;value.firstWeekday=2;value.timeZone=TimeZone(identifier:zoneID) ?? .current;return value}
    private var selectedPlan:PaperReminderPlan{PaperReminderPresentation.plan(selection:selection,existing:existing,loadedDate:loadedDate,repeatMode:repeatMode,alertMinutes:alertMinutes,zoneID:zoneID)}
    private var validSelection:Bool{PaperReminderPresentation.canConfirm(selectedPlan,existing:existing)}
    private var monthStart:Date{calendar.dateInterval(of:.month,for:month)?.start ?? month}
    private var monthTitle:String{let f=DateFormatter();f.timeZone=calendar.timeZone;f.setLocalizedDateFormatFromTemplate("MMMM yyyy");return f.string(from:month)}
    private var calendarDays:[Date]{
        guard let interval=calendar.dateInterval(of:.month,for:month) else{return []}
        let start=interval.start
        let offset=(calendar.component(.weekday,from:start)-calendar.firstWeekday+7)%7
        guard let first=calendar.date(byAdding:.day,value:-offset,to:start),let range=calendar.range(of:.day,in:.month,for:start) else{return []}
        let count=((offset+range.count+6)/7)*7
        return (0..<count).compactMap{calendar.date(byAdding:.day,value:$0,to:first)}
    }
    var body:some View{
        GeometryReader{viewport in
            // Real shorter native viewport, not a fixed reference height.
            // Keep all actual touch areas and allow six-week/large text scroll.
            let compact=viewport.size.height<810 && dynamicType <= .large && calendarDays.count<=35
            reminderContent(compact:compact)
        }
    }
    private func reminderContent(compact:Bool)->some View{
        let owner=saveOwner
        return VStack(spacing:0){
            ZStack{
                PaperCopy(value:"Reminder",size:17.2,bold:true,color:p.text).accessibilityAddTraits(.isHeader)
                HStack{
                    icon("ChevronLeft","Back","paper-reminder-back",action:close)
                    Spacer()
                    Button{save(owner:owner)}label:{
                        PaperCopy(value:"Save",size:15,bold:true,color:p.action).frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                    }.disabled(loading || busy || !readable || !validSelection).accessibilityIdentifier("paper-reminder-confirm")
                }.padding(.horizontal,12)
            }
            ScrollView{
                VStack(alignment:.leading,spacing:0){
                    HStack(spacing:14){
                        PaperNoteArtwork(note:note,dark:p.dark,forceCover:true).frame(width:54,height:48).clipShape(RoundedRectangle(cornerRadius:10))
                        VStack(alignment:.leading,spacing:5){
                            PaperCopy(value:note.displayTitle,size:16,bold:true,color:p.text)
                            PaperCopy(value:folder,size:13,color:p.secondary)
                        }
                        Spacer()
                    }.padding(.top,15).padding(.bottom,compact ? 20:26)
                    Rectangle().fill(p.divider).frame(height:0.7)
                    HStack{
                        PaperCopy(value:monthTitle,size:19,bold:true,color:p.text)
                        Spacer()
                        icon("ChevronLeft","Previous month","paper-reminder-prev-month"){changeMonth(-1)}
                        icon("ChevronRight","Next month","paper-reminder-next-month"){changeMonth(1)}
                    }.padding(.top,compact ? 16:20)
                    monthCalendar.padding(.top,10).padding(.bottom,compact ? 14:20)
                    Rectangle().fill(p.divider).frame(height:0.7)
                    Button{
                        timeCandidate=selection;showTime=true
                    }label:{
                        reminderRow("Time",glyph:"Clock3",value:PaperReminderPresentation.time(selection,zoneID:zoneID),interactive:true,compact:compact)
                    }.disabled(busy || loading).accessibilityIdentifier("paper-reminder-time")
                    Rectangle().fill(p.divider).frame(height:0.7).padding(.leading,34)
                    Menu{
                        ForEach(PaperReminderRepeat.allCases,id:\.rawValue){value in
                            Button{repeatMode=value;error=nil}label:{if repeatMode==value{Label(PaperReminderPresentation.repeatLabel(value),systemImage:"checkmark")}else{Text(PaperReminderPresentation.repeatLabel(value))}}
                        }
                    }label:{reminderRow("Repeat",glyph:"Repeat",value:PaperReminderPresentation.repeatLabel(repeatMode),interactive:true,compact:compact)}
                        .disabled(busy || loading).accessibilityLabel("Repeat").accessibilityValue(PaperReminderPresentation.repeatLabel(repeatMode))
                        .accessibilityIdentifier("paper-reminder-repeat")
                    Rectangle().fill(p.divider).frame(height:0.7).padding(.leading,34)
                    Menu{
                        ForEach([0,5,15,60],id:\.self){value in
                            Button{alertMinutes=value;error=nil}label:{if alertMinutes==value{Label(PaperReminderPresentation.alertLabel(value),systemImage:"checkmark")}else{Text(PaperReminderPresentation.alertLabel(value))}}
                        }
                    }label:{reminderRow("Alert",glyph:"Bell",value:PaperReminderPresentation.alertLabel(alertMinutes),interactive:true,compact:compact)}
                        .disabled(busy || loading).accessibilityLabel("Alert").accessibilityValue(PaperReminderPresentation.alertLabel(alertMinutes))
                        .accessibilityIdentifier("paper-reminder-alert")
                    if repeatMode != .once || alertMinutes>0{
                        PaperCopy(value:"Time zone: "+zoneID,size:11.5,color:p.secondary)
                        if zoneID != TimeZone.current.identifier{Button("Use current device time zone"){zoneID=TimeZone.current.identifier;month=selection}.frame(minHeight:44).disabled(busy)}
                    }
                    if !validSelection && !loading{PaperCopy(value:"Choose a future alert time, allowing for the selected early alert.",size:12,color:p.secondary)}
                    if let existing{
                        VStack(alignment:.leading,spacing:5){
                            PaperCopy(value:PaperReminderPresentation.status(existing),size:13,bold:true,color:existing.status == .failed ? p.destructive:p.secondary)
                                .accessibilityIdentifier("paper-reminder-staged")
                            if let failure=existing.failure{PaperCopy(value:failure,size:12,color:p.secondary)}
                        }.padding(.vertical,compact ? 6:8)
                    }
                    if let error{PaperCopy(value:error,size:13,color:p.destructive).accessibilityIdentifier("paper-reminder-feedback").padding(.vertical,8)}
                    if busy || loading{ProgressView("Checking local reminder…").padding(.vertical,8)}
                    Button{confirmRemove=true}label:{
                        PaperCopy(value:"Remove reminder",size:14,bold:true,color:p.destructive).frame(maxWidth:.infinity,minHeight:44).contentShape(Rectangle())
                    }.disabled(existing==nil || busy || !readable).accessibilityIdentifier("paper-reminder-remove-stage").padding(.top,compact ? 6:13)
                }.padding(.horizontal,22).padding(.bottom,12).frame(maxWidth:560)
            }.scrollIndicators(.hidden)
        }.background(p.background.ignoresSafeArea()).buttonStyle(.plain)
            .task{await load()}
            .onDisappear{saveTask?.cancel();saveTask=nil;saveOwner=UUID();busy=false}
            .interactiveDismissDisabled(busy)
            .sheet(isPresented:$showTime){
                VStack(spacing:16){
                    PaperCopy(value:"Reminder time",size:20,bold:true,color:p.text)
                    DatePicker("Time",selection:$timeCandidate,displayedComponents:.hourAndMinute).datePickerStyle(.wheel).tint(p.action)
                        .environment(\.timeZone,calendar.timeZone).accessibilityIdentifier("paper-reminder-datepicker-time")
                    Button("Apply"){applyTime();showTime=false}.font(GrapseePaperTypography.font(15,bold:true)).foregroundStyle(p.onPrimary)
                        .frame(maxWidth:.infinity,minHeight:49).background(p.primaryFill,in:RoundedRectangle(cornerRadius:13))
                    Button("Cancel"){showTime=false}.frame(minHeight:44)
                }.padding(22).presentationDetents([.medium]).background(p.background.ignoresSafeArea())
            }
            .confirmationDialog("Remove reminder?",isPresented:$confirmRemove,titleVisibility:.visible){
                Button("Remove reminder",role:.destructive){remove()}
                Button("Cancel",role:.cancel){}
            }message:{Text("The note and any checklist due date stay unchanged.")}
    }
    private func icon(_ name:String,_ label:String,_ id:String,action:@escaping()->Void)->some View{
        Button(action:action){GrapseePaperIcon(name:name,size:20,color:p.text).frame(width:44,height:44).contentShape(Rectangle())}
            .disabled(busy).accessibilityLabel(label).accessibilityIdentifier(id)
    }
    private func reminderCalendarLabel(_ day:Date,weekday:Bool=false,narrow:Bool=false)->String{
        let formatter=DateFormatter()
        formatter.locale=calendar.locale ?? .current
        formatter.calendar=calendar;formatter.timeZone=calendar.timeZone
        if weekday{formatter.dateFormat=narrow ? "EEEEE":"EEEE"}
        else{formatter.dateStyle = .full;formatter.timeStyle = .none}
        return formatter.string(from:day)
    }
    private var monthCalendar:some View{
        GeometryReader{geometry in
        ScrollView(.horizontal,showsIndicators:false){
            VStack(spacing:3){
                HStack(spacing:0){
                    // The genuine contiguous calendar already begins on
                    // Monday in the selected zone. Localize its narrow and full
                    // weekday names from those very dates, not static letters.
                    ForEach(Array(calendarDays.prefix(7)),id:\.self){day in
                        PaperCopy(value:reminderCalendarLabel(day,weekday:true,narrow:true),size:12,bold:true,color:p.secondary)
                            .frame(maxWidth:.infinity,minHeight:34)
                            .accessibilityLabel(reminderCalendarLabel(day,weekday:true))
                    }
                }
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(minimum:44),spacing:0),count:7),spacing:3){
                    ForEach(calendarDays,id:\.self){day in
                        let today=calendar.isDateInToday(day)
                        let selected=calendar.isDate(day,inSameDayAs:selection)
                        let currentMonth=calendar.isDate(day,equalTo:month,toGranularity:.month)
                        let enabled=calendar.startOfDay(for:day)>=calendar.startOfDay(for:Date())
                        Button{chooseDay(day)}label:{
                            PaperCopy(value:String(calendar.component(.day,from:day)),size:14,bold:selected,color:selected ? p.onPrimary:enabled && currentMonth ? p.text:p.muted)
                                .frame(width:36,height:36).background(selected ? p.primaryFill:Color.clear,in:Circle())
                                .overlay(Circle().strokeBorder(today && !selected ? p.action:Color.clear,lineWidth:1))
                                .frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                        }.disabled(!enabled || busy).accessibilityLabel(reminderCalendarLabel(day))
                            .accessibilityIdentifier("paper-reminder-day-"+String(calendar.component(.year,from:day))+"-"+String(calendar.component(.month,from:day))+"-"+String(calendar.component(.day,from:day)))
                            .accessibilityAddTraits(selected ? .isSelected:[])
                    }
                }
            }.frame(width:max(308,geometry.size.width))
        }.frame(maxWidth:.infinity)
        }.frame(height:CGFloat(calendarDays.count/7)*47+37)
        .accessibilityIdentifier("paper-reminder-calendar")
    }
    private func reminderRow(_ title:String,glyph:String,value:String,interactive:Bool,compact:Bool)->some View{
        HStack(spacing:12){
            GrapseePaperIcon(name:glyph,size:20,color:p.text)
            PaperCopy(value:title,size:14.8,color:p.text)
            Spacer()
            PaperCopy(value:value,size:13,color:p.secondary)
            if interactive{GrapseePaperIcon(name:"ChevronRight",size:16,color:p.secondary)}
        }.frame(minHeight:compact ? 66:76).contentShape(Rectangle())
    }
    private func changeMonth(_ value:Int){
        guard let next=calendar.date(byAdding:.month,value:value,to:monthStart) else{return}
        let current=calendar.dateInterval(of:.month,for:Date())?.start ?? Date()
        if next>=current{month=next}
    }
    private func chooseDay(_ day:Date){
        let time=calendar.dateComponents([.hour,.minute],from:selection)
        guard let hour=time.hour,let minute=time.minute,let combined=calendar.date(bySettingHour:hour,minute:minute,second:0,of:day),
              calendar.isDate(combined,inSameDayAs:day) else{error="Choose a valid local time.";return}
        let components=calendar.dateComponents([.hour,.minute],from:combined)
        guard components.hour==hour,components.minute==minute else{error="This time is unavailable in the current time zone.";return}
        selection=combined;month=day;error=nil
    }
    private func applyTime(){
        let time=calendar.dateComponents([.hour,.minute],from:timeCandidate)
        guard let hour=time.hour,let minute=time.minute,let combined=calendar.date(bySettingHour:hour,minute:minute,second:0,of:selection) else{return}
        let actual=calendar.dateComponents([.hour,.minute],from:combined)
        guard actual.hour==hour,actual.minute==minute else{error="Choose a valid local time.";return}
        selection=combined;error=nil
    }
    private func load()async{
        defer{loading=false}
        guard let service else{error="Local reminder storage is unavailable.";return}
        do{
            existing=try await service.list().first{$0.noteID==note.id && $0.status != .canceled}
            if let existing{adopt(existing)}
            else if let due=note.checklistDueAt,due>Date(){selection=due}
            month=selection;readable=true
        }catch{self.error="The local reminder could not be read; it has not been changed."}
    }
    private func adopt(_ row:PaperReminder){
        repeatMode=row.repeatMode;alertMinutes=row.alertMinutes;zoneID=row.zoneID ?? TimeZone.current.identifier
        if let next=row.plan.next(after:Date()){
            selection=next.dueAt;loadedDate=selection
        }else{
            selection=Date().addingTimeInterval(max(3600,Double(row.alertMinutes)*60+60));loadedDate=nil
        }
        month=selection
    }
    private func save(owner:UUID){
        guard saveOwner==owner,!busy,readable,let service,validSelection else{return}
        let expected=existing,chosen=selectedPlan
        busy=true;error=nil
        saveTask=Task{@MainActor in
            defer{if saveOwner==owner{busy=false;saveTask=nil}}
            do{
                // Only explicit Save requests actual OS permission. Preserve
                // the selected local intent if the device denies scheduling.
                let permission=try? await service.requestPermission()
                guard saveOwner==owner,!Task.isCancelled else{return}
                guard PaperReminderPresentation.canConfirm(chosen,existing:expected) else{error="That alert time passed while permission was pending.";return}
                let latest=try await service.list().first{$0.noteID==note.id && $0.status != .canceled}
                guard saveOwner==owner,!Task.isCancelled else{return}
                guard latest==expected else{existing=latest;loadedDate=nil;if let latest{adopt(latest)};error="The reminder changed. Review its current status and choose again.";return}
                let outcome:PaperReminder
                if let latest,latest.plan==chosen{
                    if latest.status == .failed{outcome=try await service.retry(id:latest.id,expectedGeneration:latest.generation)}
                    else{outcome=latest}
                }else{
                    outcome=try await service.scheduleSaved(noteID:note.id,dueAt:chosen.dueAt,expected:expected,checkExpected:true,repeatMode:chosen.repeatMode,alertMinutes:chosen.alertMinutes,zoneID:chosen.zoneID ?? zoneID)
                }
                guard saveOwner==owner,!Task.isCancelled else{return}
                existing=outcome;loadedDate=selection
                if outcome.status == .scheduled{close()}
                else{error=outcome.failure ?? (permission==false ? "Notifications are disabled. The chosen local reminder was retained; it is not scheduled.":outcome.status.displayLabel)}
            }catch{
                guard saveOwner==owner,!Task.isCancelled else{return}
                self.error=(error as? LocalizedError)?.errorDescription ?? "The reminder change could not be verified."
            }
        }
    }
    private func remove(){
        guard let expected=existing,!busy,let service else{return}
        busy=true;error=nil
        Task{@MainActor in
            defer{busy=false}
            do{
                let latest=try await service.list().first{$0.noteID==note.id && $0.status != .canceled}
                guard latest==expected else{existing=latest;loadedDate=nil;if let latest{adopt(latest)};error="The reminder changed. Review it before removing.";return}
                try await service.cancel(id:expected.id,expected:expected,checkExpected:true);existing=nil;close()
            }catch{self.error="The reminder cancellation could not be verified. Your note is unchanged."}
        }
    }
}

/// A genuine local in-app Draft widget. No launcher grant, fake widget
/// configuration, exported title or automatic recovery mutation.
struct PaperDraftDeskUIContext {
    let refreshID:UUID
    let open:@MainActor (PaperDraftDeskAction,PaperDraftDeskSnapshot,UUID,@MainActor ()->Bool) async throws -> Void
}
private struct PaperDraftDeskUIKey:EnvironmentKey{
    static let defaultValue:PaperDraftDeskUIContext?=nil
}
extension EnvironmentValues{
    var paperDraftDeskUI:PaperDraftDeskUIContext?{
        get{self[PaperDraftDeskUIKey.self]}
        set{self[PaperDraftDeskUIKey.self]=newValue}
    }
}
private struct PaperDraftDeskPage:View{
    let notebook:FileNotesStore
    let close:()->Void
    let openNote:(Note)->Void
    let openFolder:(String)->Void
    let openReminders:()->Void
    let newNote:()->Void
    let newCheck:()->Void
    let newDrawing:()->Void
    @Environment(\.paperDraftDeskUI) private var context
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var textSize
    @AppStorage("grapsee.paper.draftWidget.preview") private var showPreview=false
    @State private var snapshot:PaperDraftDeskSnapshot?
    @State private var completedRequest:PaperDraftDeskLoadKey?
    @State private var activeRequest:PaperDraftDeskLoadKey?
    @State private var observedRoot:UUID?
    @State private var refreshID=UUID()
    @State private var loadOwner=UUID()
    @State private var pageActive=false
    @State private var loading=true
    @State private var opening=false
    @State private var feedback:String?
    private var p:GrapseePaperPalette{.init(dark:scheme == .dark)}
    private enum RenderRole:Hashable{case refresh,tile,preview,records}
    private struct RenderIdentity:Hashable{
        let request:PaperDraftDeskLoadKey
        let owner:UUID
        let role:RenderRole
    }
    private var currentLoadKey:PaperDraftDeskLoadKey{.init(root:context?.refreshID,refresh:refreshID)}
    // The root may change before its .task begins. Never render or activate
    // a previous ready snapshot under the new current request in that gap.
    private var checking:Bool{
        activeRequest != currentLoadKey || !currentLoadKey.isReady(completed:completedRequest,loading:loading)
    }
    private var visibleSnapshot:PaperDraftDeskSnapshot?{checking ? nil:snapshot}
    private var featuredMetrics:PaperDraftDeskMetrics?{
        guard let snapshot=visibleSnapshot else{return nil}
        if snapshot.hasProtectedMedia{return snapshot.mediaMetrics}
        return snapshot.recoveryMetrics ?? snapshot.savedMetrics ?? snapshot.mediaMetrics
    }
    private var tileStatus:String{
        if checking{return "Checking"}
        guard let snapshot=visibleSnapshot else{return "Unavailable"}
        if snapshot.hasProtectedMedia{return "Recovery copy"}
        if let offer=snapshot.activeRecovery{return offer.baseStatus == .alreadyCommitted ? "Already saved":"Editor recovery copy"}
        if let _=snapshot.saved{return snapshot.savedMatchesCommitted ? "Already saved":"Saved draft"}
        return snapshot.mediaMatchesCommitted ? "Already saved":"No draft"
    }
    private var tileAction:(PaperDraftDeskAction,String)?{
        guard let action=visibleSnapshot?.primaryAction else{return nil}
        switch action{
        case .reviewMedia:return (action,"Review interrupted media")
        case .reviewRecovery:return (action,"Review editor recovery")
        case .resumeSaved:return (action,"Resume draft")
        case .openCommittedSaved,.openCommittedMedia:return (action,"Open saved note")
        case .new:return (action,"New note")
        }
    }
    var body:some View{
        let request=currentLoadKey,renderedOwner=loadOwner
        return VStack(spacing:0){
            ZStack{
                PaperCopy(value:"My desk",size:17.2,bold:true,color:p.text).accessibilityAddTraits(.isHeader)
                HStack{
                    Button(action:close){
                        GrapseePaperIcon(name:"ChevronLeft",size:23,color:p.text).frame(width:44,height:44).contentShape(Rectangle())
                    }.accessibilityLabel("Back").accessibilityIdentifier("paper-draft-desk-back")
                    Spacer()
                    Button{requestRefresh(owner:renderedOwner,request:request)}label:{
                        GrapseePaperIcon(name:"RotateCw",size:21,color:p.text).frame(width:44,height:44).contentShape(Rectangle())
                    }.accessibilityLabel("Refresh draft widget").accessibilityIdentifier("paper-draft-desk-refresh")
                        .disabled(checking || opening).id(RenderIdentity(request:request,owner:renderedOwner,role:.refresh))
                }.padding(.horizontal,8)
            }.frame(minHeight:44)
            ScrollView{
                VStack(alignment:.leading,spacing:16){
                    VStack(alignment:.leading,spacing:6){
                        PaperCopy(value:"Widget desk",size:29,bold:true,color:p.text)
                        PaperCopy(value:"Tap a widget to open it. Use the action beneath for a quick update.",size:14,color:p.secondary)
                    }.frame(maxWidth:.infinity,alignment:.leading)
                    draftTile
                        .frame(maxWidth:.infinity).id(RenderIdentity(request:request,owner:renderedOwner,role:.tile))
                    PaperArtWidgetDesk(notebook:notebook,p:p,openNote:openNote,openFolder:openFolder,openReminders:openReminders,
                        openDraft:{if let actual=visibleSnapshot,let action=tileAction?.0{perform(action,expected:actual,owner:renderedOwner,request:request)}},
                        newNote:newNote,newCheck:newCheck,newDrawing:newDrawing,actualDraftWords:featuredMetrics?.words)
                    PaperCopy(value:"Configure",size:17,bold:true,color:p.text).accessibilityAddTraits(.isHeader)
                    previewPreference.id(RenderIdentity(request:request,owner:renderedOwner,role:.preview))
                    if checking{ProgressView("Checking saved drafts…").accessibilityIdentifier("paper-draft-desk-loading")}
                    if let feedback,!checking{
                        PaperCopy(value:feedback,size:13,color:p.destructive)
                            .accessibilityIdentifier("paper-draft-desk-feedback")
                            .fixedSize(horizontal:false,vertical:true)
                    }
                    if let snapshot=visibleSnapshot{
                        records(snapshot).id(RenderIdentity(request:request,owner:renderedOwner,role:.records))
                    }
                    PaperCopy(value:"This widget reads the private local notebook. No draft is published or automatically saved.",size:12,color:p.secondary)
                        .fixedSize(horizontal:false,vertical:true)
                }.padding(22).frame(maxWidth:540).frame(maxWidth:.infinity,alignment:.top)
            }.scrollIndicators(.hidden)
        }.background(p.background.ignoresSafeArea()).buttonStyle(.plain)
            .accessibilityElement(children:.contain).accessibilityIdentifier("paper-draft-desk")
            .onAppear{
                pageActive=true;observedRoot=context?.refreshID
                invalidateReadForRefresh(root:observedRoot)
            }
            .onChange(of:context?.refreshID){rootChanged($0)}
            // The closure owns the specific rendered request, not whichever
            // refresh happens to be current when an old task starts.
            .task(id:request){await load(request)}
            .onDisappear{
                pageActive=false;opening=false;activeRequest=nil;observedRoot=nil
                loadOwner=UUID();refreshID=UUID();snapshot=nil;completedRequest=nil;loading=true;feedback=nil
            }
    }
    private var draftTile:some View{
        let count=featuredMetrics.map{String($0.words)} ?? "—"
        let rose=Color(red:0x8c/255.0,green:0x35/255.0,blue:0x44/255.0)
        let ink=Color(red:0x26/255.0,green:0x20/255.0,blue:0x39/255.0)
        // A delayed tap belongs to the exact rendered durable owner,
        // not a replacement snapshot that happened to arrive meanwhile.
        let displayed=visibleSnapshot,displayedAction=tileAction,displayedOwner=loadOwner,request=currentLoadKey
        return Button{
            guard let expected=displayed,let action=displayedAction?.0 else{return}
            perform(action,expected:expected,owner:displayedOwner,request:request)
        }label:{
          VStack(spacing:6){
            ZStack(alignment:.topLeading){
                // Exact supplied blank Typewriter artwork, never the sample
                // 642-word example. Only real native text occupies live slots.
                Image("paper_widget_draft_typewriter").resizable().scaledToFit()
                    .frame(width:175,height:175).accessibilityHidden(true)
                if !textSize.isAccessibilitySize{
                    PaperCopy(value:"Draft",size:11.333,bold:true,color:rose)
                        .lineLimit(1).minimumScaleFactor(0.6).frame(width:91.98)
                        .position(x:75.577,y:36.878)
                    PaperCopy(value:count,size:23.667,bold:true,color:ink)
                        .lineLimit(1).minimumScaleFactor(0.55).frame(width:91.98)
                        .position(x:75.577,y:64.107)
                    PaperCopy(value:featuredMetrics==nil ? "": "words",size:10.667,bold:true,color:rose)
                        .lineLimit(1).minimumScaleFactor(0.6).frame(width:91.98)
                        .position(x:75.577,y:88.614)
                }
            }.frame(width:175,height:175).accessibilityHidden(true)
            if textSize.isAccessibilitySize,featuredMetrics != nil{
                PaperCopy(value:count+" words",size:17,bold:true,color:p.text)
            }
            PaperCopy(value:tileStatus,size:15,bold:true,color:p.text)
            if let (_,title)=displayedAction{
                PaperCopy(value:title,size:13,bold:true,color:p.action)
            }
          }.frame(minHeight:44).contentShape(Rectangle())
        }.disabled(displayedAction==nil || checking || opening || context==nil)
            .accessibilityLabel("Draft widget, "+tileStatus)
            .accessibilityValue(featuredMetrics == nil ? "No word count":count+" words")
            .accessibilityHint(displayedAction?.1 ?? "Refresh to check the draft")
            .accessibilityIdentifier("paper-draft-desk-tile")
    }
    private var previewPreference:some View{
        let displayedOwner=loadOwner,request=currentLoadKey
        return Button{
            guard pageActive,loadOwner==displayedOwner,activeRequest==request,currentLoadKey==request,!opening else{return}
            showPreview.toggle()
        }label:{
            HStack{
                VStack(alignment:.leading,spacing:3){
                    PaperCopy(value:"Show writing preview",size:14.8,bold:true,color:p.text)
                    PaperCopy(value:"Only inside this app",size:12,color:p.secondary)
                }
                Spacer()
                Toggle("Show writing preview",isOn:$showPreview).labelsHidden().tint(p.primaryFill)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }.frame(maxWidth:.infinity,minHeight:54).contentShape(Rectangle())
        }.accessibilityLabel("Show writing preview").accessibilityValue(showPreview ? "1":"0")
            .accessibilityAddTraits(showPreview ? .isSelected:[]).accessibilityIdentifier("paper-draft-desk-preview")
    }
    @ViewBuilder private func records(_ value:PaperDraftDeskSnapshot)->some View{
        let displayedOwner=loadOwner,request=currentLoadKey
        if let checkpoint=value.media,let metrics=value.mediaMetrics{
            VStack(alignment:.leading,spacing:9){
                recordInfo(checkpoint.draft,metrics:metrics,title:value.mediaMatchesCommitted ? "Interrupted copy already saved":"Interrupted media recovery",id:"paper-draft-desk-media")
                if value.mediaMatchesCommitted{
                    deskButton("Open saved note",id:"paper-draft-desk-open-media",enabled:true){perform(.openCommittedMedia,expected:value,owner:displayedOwner,request:request)}
                }else{
                    PaperCopy(value:"Review this recovery copy before resuming a separate saved draft. No unfinished attachment is claimed.",size:12.5,color:p.secondary)
                        .fixedSize(horizontal:false,vertical:true)
                    deskButton("Review interrupted media",id:"paper-draft-desk-review",enabled:true){perform(.reviewMedia,expected:value,owner:displayedOwner,request:request)}
                }
            }.padding(14).background(p.fill,in:RoundedRectangle(cornerRadius:14))
        }
        if let offer=value.activeRecovery,let metrics=value.recoveryMetrics{
            VStack(alignment:.leading,spacing:9){
                recordInfo(offer.record.draft,metrics:metrics,title:offer.baseStatus == .alreadyCommitted ? "Recovery copy already saved":"Editor recovery copy",id:"paper-draft-desk-active-recovery")
                PaperCopy(value:"An interrupted ordinary editing session, kept separately from explicit Save draft and media recovery.",size:12.5,color:p.secondary)
                    .fixedSize(horizontal:false,vertical:true)
                deskButton("Review editor recovery",id:"paper-draft-desk-review-active-recovery",enabled:true){
                    perform(.reviewRecovery,expected:value,owner:displayedOwner,request:request)
                }
            }.padding(14).background(p.fill,in:RoundedRectangle(cornerRadius:14))
        }
        if let draft=value.saved,let metrics=value.savedMetrics{
            VStack(alignment:.leading,spacing:9){
                recordInfo(draft,metrics:metrics,title:value.savedMatchesCommitted ? "Draft copy already saved":"Saved draft",id:"paper-draft-desk-saved")
                if value.savedMatchesCommitted{
                    deskButton("Open saved note",id:"paper-draft-desk-open-saved",enabled:true){perform(.openCommittedSaved,expected:value,owner:displayedOwner,request:request)}
                }else{
                    if !value.mayResumeSaved{
                        PaperCopy(value:"The saved draft is kept separately. Review interrupted media first.",size:12.5,color:p.secondary)
                            .fixedSize(horizontal:false,vertical:true)
                    }
                    deskButton("Resume draft",id:"paper-draft-desk-resume",enabled:value.mayResumeSaved){perform(.resumeSaved,expected:value,owner:displayedOwner,request:request)}
                }
            }.padding(14).background(p.fill,in:RoundedRectangle(cornerRadius:14))
        }
        if value.mayStartNew{
            PaperCopy(value:"No saved draft yet. Start writing, then explicitly Save draft to see it here.",size:14,color:p.secondary)
                .fixedSize(horizontal:false,vertical:true).accessibilityIdentifier("paper-draft-desk-empty")
            deskButton("New note",id:"paper-draft-desk-new",enabled:true){perform(.new,expected:value,owner:displayedOwner,request:request)}
        }
    }
    private func recordInfo(_ draft:EditorDraft,metrics:PaperDraftDeskMetrics,title:String,id:String)->some View{
        let name=draft.title.trimmingCharacters(in:.whitespacesAndNewlines)
        return VStack(alignment:.leading,spacing:6){
            PaperCopy(value:title,size:12.8,bold:true,color:p.action)
            PaperCopy(value:name.isEmpty ? "Untitled":name,size:18,bold:true,color:p.text)
                .fixedSize(horizontal:false,vertical:true)
                .accessibilityIdentifier(id+"-title")
            PaperCopy(value:PaperDraftDeskSnapshot.detailCounts(draft,metrics:metrics),size:13,color:p.secondary)
                .accessibilityIdentifier(id+"-counts")
            PaperCopy(value:String(metrics.characters)+" characters",size:12,color:p.secondary)
                .accessibilityIdentifier(id+"-characters")
            PaperCopy(value:"Changed "+draft.updatedAt.formatted(date:.abbreviated,time:.shortened),size:12,color:p.secondary)
            if showPreview,!metrics.preview.isEmpty{
                PaperCopy(value:metrics.preview,size:14,color:p.text).lineLimit(4)
                    .accessibilityIdentifier(id+"-preview")
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
            .accessibilityElement(children:.contain).accessibilityIdentifier(id)
    }
    private func deskButton(_ title:String,id:String,enabled:Bool,action:@escaping()->Void)->some View{
        Button(action:action){
            PaperCopy(value:title,size:15,bold:true,color:p.onPrimary)
                .padding(.horizontal,12).frame(maxWidth:.infinity,minHeight:49)
                .background(p.primaryFill.opacity(enabled ? 1:0.4),in:RoundedRectangle(cornerRadius:13))
                .contentShape(Rectangle())
        }.disabled(!enabled || opening || checking || context==nil).accessibilityIdentifier(id)
    }
    @MainActor private func invalidateReadForRefresh(root:UUID?){
        let next=PaperDraftDeskLoadKey(root:root,refresh:UUID())
        activeRequest=next;refreshID=next.refresh
        loadOwner=UUID();snapshot=nil;completedRequest=nil;loading=true;feedback=nil
    }
    @MainActor private func rootChanged(_ root:UUID?){
        guard pageActive else{return}
        observedRoot=root
        if opening{
            // The already-started open owns its own completion. Prevent any
            // further action/publication, but do not let a new request take
            // over its busy completion. It schedules the latest read below.
            activeRequest=nil;refreshID=UUID();snapshot=nil;completedRequest=nil;loading=true;feedback=nil
        }else{invalidateReadForRefresh(root:root)}
    }
    @MainActor private func requestRefresh(owner:UUID,request:PaperDraftDeskLoadKey){
        guard pageActive,!opening,!checking,loadOwner==owner,activeRequest==request,currentLoadKey==request else{return}
        invalidateReadForRefresh(root:observedRoot)
    }
    @MainActor private func load(_ request:PaperDraftDeskLoadKey)async{
        // SwiftUI cancellation does not promise that an obsolete task never
        // begins executing. It must not acquire a new load owner or clear a
        // newer valid snapshot before rejecting cancellation/request identity.
        // The active request lives in @State so an old closure cannot see an
        // obsolete captured @Environment root as though it were still live.
        // onAppear explicitly creates a fresh request, even if an initial
        // pre-appearance .task was delivered before pageActive became true.
        guard pageActive,let current=activeRequest,request.mayBegin(current:current,opening:opening,cancelled:Task.isCancelled) else{return}
        let token=UUID();loadOwner=token;snapshot=nil;completedRequest=nil;loading=true;feedback=nil
        let store=notebook
        let directory=store.url.deletingLastPathComponent()
        let worker=Task.detached(priority:.userInitiated){
            try readPaperDraftDesk(notebook:store,drafts:EditorDraftStore(url:directory.appendingPathComponent("editor-draft.json")),
                                  media:EditorMediaCheckpointStore(url:directory.appendingPathComponent("editor-handoff.json")),
                                  recovery:ActiveEditorRecoveryStore(url:directory.appendingPathComponent("editor-active-recovery.json")))
        }
        do{
            let value=try await withTaskCancellationHandler(operation:{try await worker.value},onCancel:{worker.cancel()})
            guard let current=activeRequest,request.mayPublish(current:current,token:token,owner:loadOwner,active:pageActive,cancelled:Task.isCancelled) else{return}
            snapshot=value;completedRequest=request;loading=false
        }catch{
            guard let current=activeRequest,request.mayPublish(current:current,token:token,owner:loadOwner,active:pageActive,cancelled:Task.isCancelled) else{return}
            snapshot=nil;completedRequest=request;loading=false;feedback="A local draft or recovery copy could not be read safely. Nothing was replaced. Refresh to check again."
        }
    }
    @MainActor private func perform(_ action:PaperDraftDeskAction,expected:PaperDraftDeskSnapshot,owner:UUID,request:PaperDraftDeskLoadKey){
        guard pageActive,loadOwner==owner,activeRequest==request,currentLoadKey==request,!opening,!checking,visibleSnapshot==expected,let context else{return}
        opening=true;feedback=nil
        Task{@MainActor in
            defer{
                if loadOwner==owner{
                    opening=false
                    // A root identity change during the explicit open may
                    // have caused that request's load task to skip while
                    // opening was true. Start a fresh read for the still
                    // visible desk, never leave an earlier ready snapshot.
                    if pageActive,activeRequest != request{invalidateReadForRefresh(root:observedRoot)}
                }
            }
            do{
                guard pageActive,loadOwner==owner,activeRequest==request,currentLoadKey==request,visibleSnapshot==expected else{return}
                try await context.open(action,expected,context.refreshID){
                    pageActive && loadOwner==owner && activeRequest==request && currentLoadKey==request && visibleSnapshot==expected
                }
            }catch{
                guard pageActive,loadOwner==owner,activeRequest==request,currentLoadKey==request else{return}
                // Never replace a different draft or let an older callback
                // hide a newer view. Re-read on an explicit refresh.
                snapshot=nil;feedback="The draft changed or is unavailable. Refresh before trying again."
            }
        }
    }
}

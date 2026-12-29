import SwiftUI
import PhotosUI
import CoreTransferable
import UniformTypeIdentifiers
import Speech
import AVFoundation
import CoreGraphics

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
private struct PaperFolderPickedPhoto:Transferable,Sendable {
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
    @State private var paperFolderChoice=PaperFolderDraftChoice()
    @State private var paperFolderCandidate=PaperFolderDraftChoice()
    @State private var paperCoverBrowser=false
    @State private var paperCoverSegment=0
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
    @FocusState private var paperOrganizerFocus:String?
    private enum CreateField: Hashable {case name, description}
    @FocusState private var createField: CreateField?
    @State private var category = 0
    @State private var paperSearchType:PaperSearchFileType?
    @StateObject private var paperSpeech=PaperOfflineSearchSpeech()
    @State private var selectedBrowseTagID:String?
    @State private var pendingFavoriteContext: String? = nil
    @State private var order = 0
    @State private var grid = false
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
                    Button("Done"){createField=nil}.accessibilityIdentifier("create-folder-done")
                }
            }else if paper && paperOrganizingDestination{
                ToolbarItemGroup(placement:.keyboard){
                    Spacer()
                    Button("Done"){paperOrganizerFocus=nil}.accessibilityIdentifier("paper-organizer-keyboard-done")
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
        .onDisappear{pageActive=false;paperPhotoToken=nil;paperSpeech.stop()}
        .onChange(of:paperScenePhase){phase in if phase == .background{paperSpeech.stop()}}
        .onChange(of:searchFocused){focused in if focused{paperSpeech.stop()}}
        .onChange(of: destination) { _ in
            category=0;order=0;grid=false;collectionFilterVisible=false;collectionFilterText=""
            searchFocused=false;collectionFilterFocused=false;createField=nil;paperOrganizerFocus=nil
        }
        .onChange(of: sheet) { _ in sheetError = "" }
        .sheet(isPresented:$paperTagPicker){paperTagPickerSheet}
        .sheet(isPresented:$paperRulePreview){paperCollectionPreviewSheet}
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
    private func paperHeader(_ title:String,back:@escaping()->Void,trailing:String?=nil,action:(()->Void)?=nil)->some View{
        ZStack{
            PaperCopy(value:title,size:17.2,bold:true,color:paperPalette.text).accessibilityAddTraits(.isHeader)
            HStack{
                Button(action:back){
                    GrapseePaperIcon(name:"ChevronLeft",size:22,color:paperPalette.text).frame(width:44,height:44).contentShape(Rectangle())
                }.accessibilityLabel("Back").accessibilityIdentifier("paper-page-back")
                Spacer()
                if let trailing,let action{
                    Button(action:action){
                        PaperCopy(value:trailing,size:15,bold:true,color:paperPalette.action).frame(minWidth:44,minHeight:44).contentShape(Rectangle())
                    }.accessibilityIdentifier(trailing=="Apply" ? "paper-folder-cover-apply":"paper-search-done")
                }
            }
        }.padding(.horizontal,14).frame(minHeight:44)
    }
    private func paperFolderPreview(_ choice:PaperFolderDraftChoice,width:CGFloat,height:CGFloat)->some View{
        PaperFolderArtwork(illustration:choice.illustration,color:choice.color,icon:choice.icon,legacyCover:choice.legacyCover,
                           custom:choice.custom,dark:dark).frame(width:width,height:height)
    }
    private var paperFolderDisplayName:String{
        let trimmed=name.trimmingCharacters(in:.whitespacesAndNewlines)
        return trimmed.isEmpty ? "New folder":trimmed
    }
    private var paperCreateFolderPage:some View{
        let p=paperPalette
        return GeometryReader{viewport in
            let compact=viewport.size.height<790 && !ampleText
            VStack(spacing:0){
                if paperCoverBrowser{
                    paperHeader("Folder covers",back:paperCloseCoverBrowser,trailing:"Apply",action:paperApplyCover).disabled(paperPhotoLoading)
                    ScrollView{paperCoverBrowserContent(compact:compact).disabled(paperPhotoLoading)}.scrollDismissesKeyboard(.interactively)
                }else{
                    paperHeader("Create folder",back:{createField=nil;onBack()}).disabled(folderSaving)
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
                                TextField("Folder name",text:$name).font(GrapseePaperTypography.font(14))
                                    .focused($createField,equals:.name).submitLabel(.done).onSubmit{createField=nil}
                                    .accessibilityIdentifier("create-folder-name").onChange(of:name){_ in folderFeedback=""}
                                if !name.isEmpty{
                                    Button{name=""}label:{GrapseePaperIcon(name:"CircleX",size:18,color:p.secondary).frame(width:44,height:44).contentShape(Rectangle())}
                                        .accessibilityLabel("Clear folder name").accessibilityIdentifier("paper-folder-clear-name")
                                }
                            }.padding(.leading,12).padding(.trailing,2).frame(minHeight:44).background(p.fill,in:RoundedRectangle(cornerRadius:14))
                            HStack{
                                PaperCopy(value:"Folder cover",size:18,bold:true,color:p.text)
                                Spacer()
                                Button(action:paperOpenCoverBrowser){
                                    HStack(spacing:7){
                                        PaperCopy(value:"View all",size:13,bold:true,color:p.action)
                                        GrapseePaperIcon(name:"ChevronRight",size:14,color:p.action)
                                    }.frame(minHeight:44).contentShape(Rectangle())
                                }.accessibilityIdentifier("paper-folder-covers-all")
                            }.padding(.top,compact ? 16:24)
                            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:6),count:ampleText ? 2:4),spacing:compact ? 5:8){
                                ForEach(0..<8){index in
                                    paperCoverChoice(index:index,selected:paperFolderChoice.custom==nil && paperFolderChoice.illustration==index,height:compact ? 60:69){
                                        createField=nil;paperFolderChoice.illustration=index;paperFolderChoice.custom=nil;paperFolderChoice.legacyCover = -1
                                    }
                                }
                            }.padding(.top,5).padding(.bottom,compact ? 10:17)
                            Rectangle().fill(p.divider).frame(height:0.7)
                            Button{createField=nil;paperLocationOpen=true}label:{
                                HStack(spacing:12){
                                    GrapseePaperIcon(name:"FolderTree",size:20,color:p.text)
                                    PaperCopy(value:"Location",size:15,color:p.text)
                                    Spacer()
                                    PaperCopy(value:book.folders.first{$0.id==paperParentID}?.name ?? "My folders",size:13,color:p.secondary).lineLimit(1)
                                    GrapseePaperIcon(name:"ChevronRight",size:15,color:p.muted)
                                }.frame(minHeight:compact ? 51:63).contentShape(Rectangle())
                            }.accessibilityIdentifier("paper-folder-location")
                            Rectangle().fill(p.divider).frame(height:0.7)
                            Toggle(isOn:$paperPinFolder){
                                HStack(spacing:12){
                                    GrapseePaperIcon(name:"Pin",size:20,color:p.text)
                                    PaperCopy(value:"Pin to top",size:15,color:p.text)
                                }
                            }.tint(p.primaryFill).frame(minHeight:compact ? 51:63).accessibilityIdentifier("paper-folder-pinned")
                        }.padding(.horizontal,22).padding(.bottom,8).frame(maxWidth:520).frame(maxWidth:.infinity)
                    }.scrollDismissesKeyboard(.interactively).scrollIndicators(.hidden)
                    if !folderFeedback.isEmpty{
                        Text(folderFeedback).font(.caption).foregroundStyle(p.destructive).padding(.horizontal,22)
                            .accessibilityIdentifier("folder-save-feedback")
                    }
                    Button(action:savePaperFolder){
                        HStack(spacing:10){
                            if folderSaving{ProgressView().tint(p.onPrimary)}
                            else{GrapseePaperIcon(name:"Plus",size:21,color:p.onPrimary)}
                            PaperCopy(value:folderSaving ? "Creating…":"Create folder",size:15.3,bold:true,color:p.onPrimary)
                        }.frame(maxWidth:.infinity,minHeight:49).background(p.primaryFill,in:RoundedRectangle(cornerRadius:15)).contentShape(Rectangle())
                    }.disabled(folderSaving).padding(.horizontal,22).padding(.bottom,8).accessibilityIdentifier("save-folder")
                }
            }.frame(maxWidth:520).frame(maxWidth:.infinity)
        }.background(p.background.ignoresSafeArea()).foregroundStyle(p.text).tint(p.action).buttonStyle(.plain)
            .accessibilityIdentifier(paperCoverBrowser ? "expanded-folder-covers":"expanded-create-folder")
            .sheet(isPresented:$paperLocationOpen){paperFolderLocationSheet}
            .onChange(of:paperPhotoSelection){selection in
                guard let selection,paperCoverBrowser else{return}
                let token=UUID();paperPhotoToken=token;paperPhotoLoading=true;paperPhotoError=nil
                Task{@MainActor in
                    defer{if paperPhotoToken==token{paperPhotoLoading=false;paperPhotoToken=nil;paperPhotoSelection=nil}}
                    do{
                        guard let picked=try await selection.loadTransferable(type:PaperFolderPickedPhoto.self) else{throw NotesError.invalidMetadata}
                        guard paperPhotoToken==token,paperCoverBrowser else{return}
                        paperFolderCandidate.custom=picked.cover;paperFolderCandidate.illustration=nil;paperFolderCandidate.legacyCover = -1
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
        createField=nil;paperFolderCandidate=paperFolderChoice;paperDescriptionCandidate=description
        paperCoverSegment=paperFolderChoice.custom != nil ? 2:paperFolderChoice.illustration==nil ? 1:0
        paperCoverBrowser=true;paperPhotoError=nil
    }
    private func paperCloseCoverBrowser(){
        guard !paperPhotoLoading else{return}
        createField=nil;paperCoverBrowser=false;paperPhotoSelection=nil;paperPhotoToken=nil;paperPhotoError=nil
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
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:10),count:ampleText ? 2:3),spacing:compact ? 9:13){
                    ForEach(0..<9){index in
                        paperCoverChoice(index:index,selected:paperFolderCandidate.custom==nil && paperFolderCandidate.illustration==index,height:compact ? 94:104){
                            paperFolderCandidate.illustration=index;paperFolderCandidate.custom=nil;paperFolderCandidate.legacyCover = -1
                        }
                    }
                }.padding(.top,9)
            }else if paperCoverSegment==1{
                PaperCopy(value:"Folder colour",size:18,bold:true,color:p.text).padding(.top,18)
                LazyVGrid(columns:[GridItem(.adaptive(minimum:44,maximum:ampleText ? 96:55),spacing:6)],spacing:8){
                    ForEach(palette.indices,id:\.self){index in
                        Button{
                            paperFolderCandidate.color=index;paperFolderCandidate.illustration=nil;paperFolderCandidate.custom=nil;paperFolderCandidate.legacyCover = -1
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
                            paperFolderCandidate.icon=index;paperFolderCandidate.illustration=nil;paperFolderCandidate.custom=nil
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
                                paperFolderCandidate.legacyCover=i;paperFolderCandidate.illustration=nil;paperFolderCandidate.custom=nil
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
                if let photo=paperFolderCandidate.custom{
                    NotesCoverArtwork(custom:photo,asset:"").frame(height:150).frame(maxWidth:.infinity).clipped().clipShape(RoundedRectangle(cornerRadius:12))
                }
                PhotosPicker(selection:$paperPhotoSelection,matching:.images){
                    HStack{
                        GrapseePaperIcon(name:"ImagePlus",size:21,color:p.action)
                        PaperCopy(value:"Choose a photo",size:15,bold:true,color:p.action)
                        Spacer();GrapseePaperIcon(name:"ChevronRight",size:15,color:p.action)
                    }.padding(.horizontal,12).frame(minHeight:52).background(p.fill,in:RoundedRectangle(cornerRadius:12)).contentShape(Rectangle())
                }.disabled(paperPhotoLoading).accessibilityIdentifier("paper-folder-photo-picker").padding(.top,12)
                if paperFolderCandidate.custom != nil{
                    Button{paperFolderCandidate.custom=nil;paperFolderCandidate.illustration=0;paperFolderCandidate.legacyCover = -1}label:{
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
    private func savePaperFolder(){
        guard !folderSaving,!paperPhotoLoading else{return}
        let clean=name.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !clean.isEmpty,clean.utf16.count<=120 else{folderFeedback="Enter a folder name of 1–120 characters.";createField = .name;return}
        guard !book.folders.contains(where:{$0.name.caseInsensitiveCompare(clean) == .orderedSame}) else{folderFeedback="Choose a unique folder name.";return}
        guard description.utf16.count<=160 else{folderFeedback="Use 160 characters or fewer in the description.";return}
        let selection=paperFolderChoice,desc=description,parent=paperParentID,pin=paperPinFolder
        folderSaving=true;folderFeedback="";createField=nil
        Task{@MainActor in
            defer{folderSaving=false}
            do{try await onCreatePaperFolder(clean,selection,desc,parent,pin);onBack()}
            catch{folderFeedback="The folder was not saved. Your choices are still here."}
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
        // Existing private attachments carry a filename and actual bytes.
        // The app's scanner uses Scanned document.pdf; imported ordinary
        // PDFs remain files. Drawings are recognized by the existing codec.
        static func attachmentType(_ attachment:NoteAttachment)->PaperSearchFileType{
            if isDrawingNoteAttachment(attachment){return .drawings}
            let name=attachment.name.lowercased(),ext=(name as NSString).pathExtension
            if ext=="pdf" && name.hasPrefix("scanned document"){return .scans}
            if let type=UTType(filenameExtension:ext){
                if type.conforms(to:.image){return .images}
                if type.conforms(to:.audio){return .recordings}
            }
            return .files
        }
        func matches(_ note:Note)->Bool{
            if self == .checklists{return note.kind == .checklist}
            return note.attachments.contains{Self.attachmentType($0)==self}
        }
    }
    private var paperSearchPage:some View{
        let p=paperPalette
        let q=query.trimmingCharacters(in:.whitespacesAndNewlines)
        let hasResults = !q.isEmpty || category != 0 || paperSearchType != nil
        return GeometryReader{viewport in
            let compact=viewport.size.height<790 && !ampleText
            VStack(spacing:0){
                paperHeader("Search",back:{paperSpeech.stop();searchFocused=false;onBack()},trailing:"Done",action:{
                    paperSpeech.stop();searchFocused=false
                    if !q.isEmpty{rememberThenOpen(q,onBack)}else{onBack()}
                })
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
                PaperNavigationRail(p:p,selected:"Notes",notes:{paperSpeech.stop();onRoot("Notes")},folders:{paperSpeech.stop();onRoot("Folders")},
                    tags:{paperSpeech.stop();onRoot("Tags")},more:{paperSpeech.stop();onRoot("More")},
                    newNote:{paperSpeech.stop();onNew(nil)},checklist:{paperSpeech.stop();onCreateChecklist()},scan:{paperSpeech.stop();onCreateScan()},draw:{paperSpeech.stop();onCreateDrawing()})
            }
        }.background(p.background.ignoresSafeArea()).foregroundStyle(p.text).tint(p.action).buttonStyle(.plain)
            .accessibilityIdentifier("expanded-search")
    }
    private func paperSearchBox(_ p:GrapseePaperPalette)->some View{
        HStack(spacing:12){
            GrapseePaperIcon(name:"Search",size:20,color:p.secondary)
            TextField("Search your notes",text:$query).font(GrapseePaperTypography.font(14))
                .focused($searchFocused).submitLabel(.search).onSubmit{paperSpeech.stop();submitSearch()}
                .accessibilityIdentifier("search-input")
            if query.isEmpty || paperSpeech.listening || paperSpeech.preparing{
                Button{
                    searchFocused=false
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
                        Button{category=index;paperSearchType=nil;searchFocused=false}label:{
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
        counts[.checklists]=active.filter{$0.kind == .checklist}.count
        for note in active{for attachment in note.attachments{counts[PaperSearchFileType.attachmentType(attachment),default:0]+=1}}
        return VStack(alignment:.leading,spacing:0){
            HStack{
                PaperCopy(value:"Recent searches",size:18,bold:true,color:p.text)
                Spacer()
                Button{run("Clearing search history…"){try await onClearSearch()}}label:{
                    PaperCopy(value:"Clear",size:13,bold:true,color:p.action).frame(minHeight:44)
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
                    Button{paperSearchType=kind;category=1;searchFocused=false}label:{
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
        }.accessibilityIdentifier("paper-search-discovery")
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
        }.padding(.top,compact ? 8:14).accessibilityIdentifier("paper-search-results")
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
        switch destination{case .collections,.tagForm,.collectionForm,.moveNote:return true;default:return false}
    }
    private var paperOrganizingDestination:Bool{
        switch destination{case .tags,.collections,.tagForm,.collectionForm,.collection,.favorites,.detail,.moveNote:return true;default:return false}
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
        default:EmptyView()
        }
    }
    private var paperClock:Date{
        #if DEBUG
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
            .buttonStyle(.plain).accessibilityIdentifier(pageIdentifier)
    }
    private func paperOrganizingRail(_ selected:String)->some View{
        PaperNavigationRail(p:paperPalette,selected:selected,notes:{onRoot("notes")},folders:{onRoot("folders")},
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
            Image(asset).resizable().scaledToFit().frame(width:107,height:88).accessibilityHidden(true)
        }.padding(.vertical,8)
    }
    private var paperTagLibrary:some View{
        let tags=book.tags.enumerated().sorted{a,b in
            a.element.pinned == b.element.pinned ? a.offset<b.offset:a.element.pinned
        }.map(\.element)
        return paperOrganized(header:{PaperBrand(title:"Grapsee Tags",p:paperPalette,dark:dark,search:{onNavigate(.search)})},content:{
            paperLibraryHero("My tags",subtitle:"\(tags.count) tags · \(book.collections.count) collections",asset:"paper_k2")
            paperPageHeading("Tags",icon:"Tag",actionIcon:"Plus",actionLabel:"Create tag",id:"paper-tags-create",action:{onNavigate(.tagForm(nil))}).padding(.top,22)
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:10),count:ampleText ? 1:2),spacing:8){
                ForEach(tags){tag in paperTagCard(tag)}
            }
            if tags.isEmpty{PaperCopy(value:"No tags yet",size:14,color:paperPalette.secondary).padding(.vertical,12)}
            paperPageHeading("Smart collections",icon:"Layers",actionIcon:"Plus",actionLabel:"Create collection",id:"paper-collection-create",action:{onNavigate(.collectionForm(nil))}).padding(.top,32)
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
    private func paperOrganizerField(_ placeholder:String,glyph:String,value:Binding<String>,id:String,clear:Bool)->some View{
        HStack(spacing:9){
            GrapseePaperIcon(name:glyph,size:18,color:paperPalette.secondary)
            TextField(placeholder,text:value).font(GrapseePaperTypography.font(14)).foregroundStyle(paperPalette.text)
                .focused($paperOrganizerFocus,equals:id)
                .submitLabel(id.contains("query") || id.contains("search") ? .search:.done)
                .onSubmit{paperOrganizerFocus=nil}
                .frame(minHeight:44).accessibilityIdentifier(id)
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
        default:break
        }
        paperFormReady=true
    }
    private func paperNameKey(_ name:String)->String{name.trimmingCharacters(in:.whitespacesAndNewlines).lowercased().precomposedStringWithCanonicalMapping}
    private var paperTagForm:some View{
        let existing=paperTagExpected
        let key=paperNameKey(paperTagName)
        let duplicate=book.tags.contains{$0.id != existing?.id && paperNameKey($0.name)==key}
        let valid = !key.isEmpty && paperTagName.trimmingCharacters(in:.whitespacesAndNewlines).utf16.count<=120 && !duplicate
        return paperOrganized(header:{paperHeader(existing==nil ? "Create tag":"Edit tag",back:onBack)},content:{
            VStack(spacing:16){
                Image("paper_k2").resizable().scaledToFit().frame(width:126,height:98).accessibilityHidden(true)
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
            Button{paperOrganizerFocus=nil;paperTagPickerQuery="";paperTagCandidate=paperTagSelected;paperTagPicker=true}label:{
                HStack(spacing:12){
                    GrapseePaperIcon(name:"FilePlus2",size:20,color:paperPalette.text)
                    PaperCopy(value:"Add to notes",size:14.8,color:paperPalette.text)
                    Spacer()
                    PaperCopy(value:paperTagSelected.isEmpty ? "Choose notes":"\(paperTagSelected.count) selected",size:13,color:paperPalette.secondary)
                    GrapseePaperIcon(name:"ChevronRight",size:16,color:paperPalette.secondary)
                }.frame(minHeight:44).contentShape(Rectangle())
            }.accessibilityIdentifier("paper-tag-assign").padding(.top,35)
            paperOrganizingRule()
            Toggle(isOn:$paperTagPinned){
                HStack(spacing:12){GrapseePaperIcon(name:"Pin",size:20,color:paperPalette.text);PaperCopy(value:"Pin tag",size:14.8,color:paperPalette.text)}
            }.tint(paperPalette.primaryFill).frame(minHeight:54).accessibilityIdentifier("paper-tag-pin").padding(.top,9)
        },footer:{
            paperPageButton(existing==nil ? "Create tag":"Save tag",icon:existing==nil ? "Plus":"Check",id:"paper-tag-save",enabled:valid){
                let name=paperTagName,color=paperTagColor,pinned=paperTagPinned,selected=paperTagSelected,original=paperTagOriginal
                run("Saving tag…",{try await onSavePaperTag(existing,name,color,pinned,selected,original)},onSuccess:onBack)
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
                        paperOrganizerFocus=nil;if let rule=paperRuleDefault(kind),paperCollectionRules.count<24{paperCollectionRules.append(rule)}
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
            paperPageButton(existing==nil ? "Create collection":"Save collection",icon:"",id:"paper-collection-save",enabled:valid){
                let rules:[PaperCollectionRule]? = existing?.paperRules==nil && existing != nil && !paperCollectionRulesChanged ? nil:paperCollectionRules
                let all=paperCollectionMatchAll
                run("Saving collection…",{try await onSavePaperCollection(existing,title,all,rules)},onSuccess:onBack)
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
        return Button{paperOrganizerFocus=nil;paperRulePreview=true}label:{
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
    private func paperOrdered(_ notes:[Note])->[Note]{
        switch order{
        case 1:return notes.sorted{a,b in
            let result=a.displayTitle.localizedCaseInsensitiveCompare(b.displayTitle)
            return result == .orderedSame ? a.id.uuidString<b.id.uuidString:result == .orderedAscending
        }
        case 2:return notes.sorted{$0.updatedAt==$1.updatedAt ? $0.id.uuidString<$1.id.uuidString:$0.updatedAt<$1.updatedAt}
        default:return notes.sorted{$0.updatedAt==$1.updatedAt ? $0.id.uuidString<$1.id.uuidString:$0.updatedAt>$1.updatedAt}
        }
    }
    private func paperSortBar()->some View{
        HStack(spacing:0){
            Menu{
                Button("Last edited"){order=0}.accessibilityIdentifier("paper-organize-sort-edited")
                Button("Title A–Z"){order=1}.accessibilityIdentifier("paper-organize-sort-title")
                Button("Oldest first"){order=2}.accessibilityIdentifier("paper-organize-sort-oldest")
            }label:{
                HStack(spacing:5){
                    GrapseePaperIcon(name:"ArrowDownWideNarrow",size:18,color:paperPalette.text)
                    PaperCopy(value:order==1 ? "Title A–Z":order==2 ? "Oldest first":"Last edited",size:13,bold:true,color:paperPalette.text)
                    GrapseePaperIcon(name:"ChevronDown",size:13,color:paperPalette.secondary)
                }.frame(minHeight:44).contentShape(Rectangle())
            }.accessibilityIdentifier("paper-organize-sort").accessibilityValue(order==1 ? "Title A–Z":order==2 ? "Oldest first":"Last edited")
            Spacer()
            paperIconButton("LayoutGrid",label:"Grid view",id:"paper-organize-grid",color:grid ? paperPalette.action:paperPalette.secondary){grid=true}
                .accessibilityAddTraits(grid ? .isSelected:[])
            paperIconButton("List",label:"List view",id:"paper-organize-list",color:grid ? paperPalette.secondary:paperPalette.action){grid=false}
                .accessibilityAddTraits(!grid ? .isSelected:[])
        }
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
    private func paperOrganizedNoteRow(_ note:Note,star:Bool=false)->some View{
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
                    paperIconButton("Star",label:note.favorite ? "Remove favourite":"Favourite",id:"paper-note-star-"+note.id.uuidString,color:note.favorite ? paperPalette.amber:paperPalette.secondary){
                        run{try await onMetadata(note,nil,!note.favorite,nil,nil)}
                    }.accessibilityAddTraits(note.favorite ? .isSelected:[])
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
            }.frame(minHeight:74)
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
    private func paperCollectionTaskRow(_ note:Note)->some View{
        let tasks=paperTaskLines(note)
        let done=tasks.filter(\.checked).count
        let first=tasks.first{!$0.checked}
        return VStack(alignment:.leading,spacing:4){
            HStack(alignment:.top,spacing:14){
                Button{onRead(note)}label:{
                    paperThumbnail(note,width:53,height:50)
                }.accessibilityLabel("Open "+note.displayTitle).accessibilityIdentifier("paper-collection-art-"+note.id.uuidString)
                VStack(alignment:.leading,spacing:3){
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
            }.padding(.vertical,4)
            paperOrganizingRule().padding(.leading,67)
        }.frame(minHeight:121)
    }
    private func paperCollectionDetail(_ id:String)->some View{
        let tag=id.hasPrefix("tag:") ? book.tags.first{$0.id==String(id.dropFirst(4))}:nil
        let collection=book.allCollections.first{$0.id==id}
        let all=paperMatchingCollection(id)
        let visible=paperOrdered(all.filter{paperContains($0.displayTitle+" "+searchableNoteText($0),collectionFilterText)})
        let tasks=all.reduce(0){$0+paperTaskLines($1).filter{!$0.checked}.count}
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
                    Image("paper_k2").resizable().scaledToFit().frame(width:100,height:84).accessibilityHidden(true)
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
                }.padding(.vertical,25)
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
                paperOrganizingRule().padding(.top,10).padding(.bottom,15)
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
                        if tag==nil && !paperTaskLines(note).isEmpty{paperCollectionTaskRow(note)}
                        else{paperOrganizedNoteRow(note)}
                    }
                }
            }
            if visible.isEmpty{PaperCopy(value:"No matching notes",size:15,color:paperPalette.secondary).padding(.vertical,22)}
        },footer:{paperOrganizingRail("Tags")})
    }
    private var paperFavoritesPage:some View{
        let live=paperOrdered(paperActiveNotes)
        let pinned=live.filter(\.pinned)
        let favorites=live.filter{$0.favorite && !$0.pinned}
        return paperOrganized(header:{paperHeader("Pinned & favourites",back:onBack)},content:{
            paperPageHeading("Pinned",icon:"Pin",actionIcon:"Plus",actionLabel:"Add pinned note",id:"paper-pinned-add",action:{onNewFavoriteContext("pinned")}).padding(.top,7)
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:23),count:ampleText ? 1:2),spacing:22){
                ForEach(pinned){paperBookCard($0)}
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
                ShareLink(item:note.displayTitle+"\n\n"+noteShareBody(note)){
                    GrapseePaperIcon(name:"Share",size:20,color:paperPalette.text).frame(width:44,height:44).contentShape(Rectangle())
                }.accessibilityLabel("Share note").accessibilityIdentifier("detail-share")
                Menu{
                    Button("Manage tags"){tagNote=note;chosenTags=Set(note.tags);sheet="noteTags"}
                    Button("Add attachment"){onPickAttachment(note.id)}
                    Button("Move note"){onNavigate(.moveNote(note.id))}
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
                paperReaderAction("Remind",icon:"Bell",id:"detail-remind"){
                    paperReminderUI?.panelVisibility(true);paperReminderOpen=true
                }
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
                PaperCopy(value:note.displayTitle,size:28,bold:true,color:paperPalette.text).accessibilityAddTraits(.isHeader).accessibilityIdentifier("detail-title-resting").padding(.top,9)
                PaperCopy(value:paperFullDate(note.updatedAt),size:12.8,color:paperPalette.secondary).padding(.top,7)
                paperReaderTagRow(note).padding(.top,15)
                paperOrganizingRule().padding(.top,4).padding(.bottom,19)
                paperNativeDocument(note).padding(.bottom,25)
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
        }else{
            paperOrganized(header:{paperHeader("Note",back:onBack)},content:{PaperCopy(value:"This note is no longer available.",size:15,color:paperPalette.secondary).padding(.vertical,24)},footer:{EmptyView()})
        }
    }
    private func paperNativeDocument(_ note:Note)->some View{
        let bodyColor=detailHasPaper ? (detailColors?.pen ?? paperPalette.text):paperPalette.text
        return LazyVStack(alignment:.leading,spacing:7){
            if note.richVersion==1{
                ForEach(expandedRichLines(note)){line in paperRichDocumentLine(note,line,color:bodyColor)}
            }else{
                ForEach(Array(note.body.components(separatedBy:"\n").enumerated()),id:\.offset){item in paperLegacyDocumentLine(note,item.offset,item.element,color:bodyColor)}
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
            .padding(detailHasPaper ? 12:0)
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
        Button{onViewAttachment(file)}label:{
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
        case .collections,.tagForm,.collectionForm,.moveNote: paperOrganizingPage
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
            simpleRow("Pinned & Favorite Notes","Your pinned and starred notes","star",u){onNavigate(.favorites)}
                .accessibilityIdentifier("more-favorites")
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
    private func illustration(_ index: Int, _ u: CGFloat,wide:Bool=false,custom:NoteCoverImage?=nil,paperIndex:Int?=nil) -> some View {
        NotesCoverArtwork(custom:custom,asset:prefix + "expand_thumb_" + String((0..<20).contains(index) ? index : 0),paperIndex:paperIndex)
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
                    illustration(noteArtIndex(note),u,wide:context != nil,custom:note.customCover,paperIndex:note.paperCoverIndex)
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
        searchFocused = false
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
                NotesCoverArtwork(custom:note.customCover,asset:prefix+"expand_thumb_"+String(noteArtIndex(note)),paperIndex:note.paperCoverIndex)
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
            Label("Delete Note",systemImage:"trash").font(.system(.title2,design:.serif)).foregroundColor(ink)
            if let note=pendingDeleteNote {
                Text(note.displayTitle).font(.headline)
            }
            Text("This permanently removes the note and its attached files from this notebook.").font(.subheadline).foregroundColor(muted)
            if !sheetError.isEmpty {Text(sheetError).font(.footnote).foregroundColor(.red)}
            if pageMutationBusy{ProgressView(mutationLabel).accessibilityIdentifier("expanded-mutation-progress")}
            HStack(spacing:12) {
                sheetAction("Cancel",icon:"xmark",primary:false){pendingDeleteNote=nil;sheet=nil}.frame(maxWidth:.infinity).accessibilityIdentifier("detail-delete-cancel")
                Button("Delete",role:.destructive) {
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
                ShareLink(item:note.displayTitle+"\n\n"+noteShareBody(note)) {symbol("square.and.arrow.up",u,28).frame(width:61*u,height:61*u).background(Circle().fill(fill))}.buttonStyle(.plain).accessibilityLabel("Share note").accessibilityIdentifier("detail-share")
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
                    NotesCoverArtwork(custom:note.customCover,asset:prefix+"expand_thumb_"+String(note.artworkIndex ?? 0),paperIndex:note.paperCoverIndex)
                        .frame(height:180*u).frame(maxWidth:.infinity).clipped().clipShape(RoundedRectangle(cornerRadius:18*u))
                        .overlay(RoundedRectangle(cornerRadius:18*u).strokeBorder(gold.opacity(0.35),lineWidth:0.8))
                        .accessibilityLabel("Selected note cover").accessibilityIdentifier("detail-note-cover")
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
private struct ExpandedNativeRichText:UIViewRepresentable {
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

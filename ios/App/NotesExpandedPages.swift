import SwiftUI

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
struct ExpandedNotesPage: View {
    let book: NotesBook
    let destination: ExpandedDestination
    @State private var query = ""
    let onBack: () -> Void
    let onNavigate: (ExpandedDestination) -> Void
    let onRoot: (String) -> Void
    let onOpen: (Note) -> Void
    let onNew: (String?) -> Void
    let onNewFavoriteContext: (String) -> Void
    let onCreateFolder: (String,Int,Int,String,Int) async throws -> Void
    let onCreateTag: (String,Int) async throws -> Void
    let onEditTag: (NoteTag,String,Int) async throws -> Void
    let onDeleteTag: (NoteTag) async throws -> Void
    let onCreateCollection: (String,[String],Bool,Bool,String) async throws -> Void
    let onEditCollection: (NoteCollection,String,[String],Bool,Bool,String) async throws -> Void
    let onSaveNoteTags: (Note,[String]) async throws -> Void
    let onDeleteCollection: (NoteCollection) async throws -> Void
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
    @State private var sheetSaving=false
    @State private var pageMutationBusy=false
    @State private var mutationLabel="Updating…"
    @State private var pageActive=true
    @FocusState private var searchFocused: Bool
    private enum CreateField: Hashable {case name, description}
    @FocusState private var createField: CreateField?
    @State private var category = 0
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
    private var tagsPage: Bool { switch destination {case .tags,.collection: return true; default:return false} }
    private var pageIdentifier: String {
        switch destination {
        case .createFolder: return "expanded-create-folder"
        case .search: return "expanded-search"
        case .tags: return "expanded-tags"
        case .collection: return "expanded-collection"
        case .favorites: return "expanded-favorites"
        case .detail: return "expanded-detail"
        case .more: return "expanded-more"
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
        }
    }
    var body: some View {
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
        .toolbar {
            if create {
                ToolbarItemGroup(placement:.keyboard) {
                    Spacer()
                    Button("Done"){createField=nil}.accessibilityIdentifier("create-folder-done")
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
            }else if pageMutationBusy && sheet==nil{
                VStack{
                    ProgressView(mutationLabel).padding(12).background(fill,in:Capsule())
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

        .onAppear{pageActive=true}
        .onDisappear{pageActive=false}
        .onChange(of: destination) { _ in
            category=0;order=0;grid=false;collectionFilterVisible=false;collectionFilterText=""
            searchFocused=false;collectionFilterFocused=false;createField=nil
        }
        .onChange(of: sheet) { _ in sheetError = "" }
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
    private func illustration(_ index: Int, _ u: CGFloat,wide:Bool=false,custom:NoteCoverImage?=nil) -> some View {
        NotesCoverArtwork(custom:custom,asset:prefix + "expand_thumb_" + String((0..<20).contains(index) ? index : 0))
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
                    illustration(noteArtIndex(note),u,wide:context != nil,custom:note.customCover)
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
                NotesCoverArtwork(custom:note.customCover,asset:prefix+"expand_thumb_"+String(noteArtIndex(note)))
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
                if c != nil { chip("Edit Collection","pencil",u) {if let c=c {prepareCollection(c);sheet="editCollection"}} }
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
                            shouldPopAfterDelete=true
                            sheet=nil
                        })
                    }
                }.frame(maxWidth:.infinity).padding(12).background(plate(18)).accessibilityIdentifier("detail-delete-confirm")
            }.buttonStyle(.plain)
        }.padding(24).foregroundStyle(ink).disabled(pageMutationBusy).interactiveDismissDisabled(pageMutationBusy).presentationDetents([.medium]).modifier(ExpandedSheetSurface(color:dark ? rgb(0x17222c) : rgb(0xf8efe2)))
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
                if note.customCover != nil || note.artworkIndex != nil {
                    NotesCoverArtwork(custom:note.customCover,asset:prefix+"expand_thumb_"+String(note.artworkIndex ?? 0))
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
                                    Button {prepareCollection(collection);sheet="editCollection"} label:{Label(collection.name,systemImage:"pencil").frame(maxWidth:.infinity,alignment:.leading)}.buttonStyle(.plain)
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
        }.padding(24).foregroundStyle(ink).disabled(sheetSaving || pageMutationBusy).interactiveDismissDisabled(sheetSaving || pageMutationBusy).presentationDetents([.medium,.large]).modifier(ExpandedSheetSurface(color: dark ? rgb(0x17222c) : rgb(0xf8efe2)))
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

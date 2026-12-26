import SwiftUI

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
    @Binding var query: String
    let onBack: () -> Void
    let onNavigate: (ExpandedDestination) -> Void
    let onRoot: (String) -> Void
    let onOpen: (Note) -> Void
    let onNew: (String?) -> Void
    let onNewFavoriteContext: (String) -> Void
    let onCreateFolder: (String,Int,Int,String,Int) throws -> Void
    let onCreateTag: (String,Int) throws -> Void
    let onEditTag: (String,String,Int) throws -> Void
    let onDeleteTag: (String) throws -> Void
    let onCreateCollection: (String,[String],Bool,Bool,String) throws -> Void
    let onEditCollection: (String,String,[String],Bool,Bool,String) throws -> Void
    let onDeleteCollection: (String) throws -> Void
    let onToggleChecklist: (UUID,Int) throws -> Void
    let onRemoveAttachment: (UUID,String) throws -> Void
    let onMetadata: (UUID,Bool?,Bool?,Bool?,[String]?) throws -> Void
    let onRememberSearch: (String) throws -> Void
    let onClearSearch: () throws -> Void
    let onPickAttachment: (UUID) -> Void
    let onViewAttachment: (NoteAttachment) -> Void
    let onOpenFolder: (String) -> Void

    @Environment(\.colorScheme) private var scheme
    @State private var name = ""
    @State private var description = ""
    @State private var color = 0
    @State private var icon = 0
    @State private var cover = 0
    @FocusState private var searchFocused: Bool
    private enum CreateField: Hashable {case name, description}
    @FocusState private var createField: CreateField?
    @State private var category = 0
    @State private var pendingFavoriteContext: String? = nil
    @State private var order = 0
    @State private var grid = false
    @State private var sheet: String? = nil
    @State private var draftName = ""
    @State private var chosenTags: Set<String> = []
    @State private var tagNote: UUID? = nil
    @State private var error = ""
    @State private var showError = false
    @State private var showHelp = false
    @State private var draftTagID: String? = nil
    @State private var draftTagColor=0
    @State private var draftCollectionID: String? = nil
    @State private var matchAll = false
    @State private var requireAttachment = false
    @State private var collectionDescriptionText = ""
    @State private var pendingDeleteTag: String? = nil
    @State private var pendingDeleteCollection: String? = nil
    @State private var pendingAttachment: String? = nil
    @State private var pendingAttachmentNote: UUID? = nil
    @State private var showAttachmentDelete = false
    @State private var showDeleteTag = false
    @State private var showDeleteCollection = false
    @State private var sheetError = ""
    private let tagPalette = [0x778344,0x849ba7,0xb77e61,0xd0a863,0xa594ad,0x95aeb1,0x8d9c81,0xd1a0a1]
    private let palette = [0x7a854b,0xb8bca4,0x89a4a7,0xc9977b,0xd4aa62,0xb2a2bd,0xd1a0a1]
    private let icons = ["folder","book","leaf","laptopcomputer","square.3.layers.3d","leaf.arrow.circlepath","lightbulb","star","mountain.2","photo","graduationcap","briefcase","heart","ellipsis"]
    private var dark: Bool { scheme == .dark }
    private var prefix: String { dark ? "dark_" : "light_" }
    private var ink: Color { dark ? rgb(0xffe9c7) : rgb(0x292b1c) }
    private var muted: Color { dark ? rgb(0xd2c5ae) : rgb(0x565445) }
    private var gold: Color { dark ? rgb(0xe7b962) : rgb(0xa98946) }
    private var fill: Color { dark ? rgb(0x1b242c).opacity(0.9) : rgb(0xfff8ec).opacity(0.85) }
    private func rgb(_ v: Int) -> Color { Color(red: Double((v >> 16)&255)/255, green: Double((v >> 8)&255)/255, blue: Double(v&255)/255) }
    private var create: Bool { if case .createFolder = destination { return true }; return false }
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
        case .more: return "expanded_tags_scene"
        }
    }
    var body: some View {
        GeometryReader { geo in
            let unit = min(geo.size.width, 520) / 934
            ZStack(alignment: .bottom) {
                (dark ? rgb(0x101c29) : rgb(0xf8efe2)).ignoresSafeArea()
                scenery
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
                    if favoritesPage { HStack {Spacer();Button {addFavoriteNote()} label:{ExpandedFinish(asset:prefix+"folder_finishes",rect:CGRect(x:614,y:142,width:132,height:132)).frame(width:118*unit,height:118*unit)}.buttonStyle(.plain).accessibilityLabel("New note").accessibilityIdentifier("favorite-add")}.padding(.trailing,65*unit).padding(.bottom,12*unit) }
                    if create { saveFolder(unit).padding(.horizontal,94*unit).padding(.bottom,9*unit) } else { rail(unit).padding(.horizontal,56*unit).padding(.bottom,12*unit) }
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
        .alert("Create Folder", isPresented: $showHelp) { Button("OK",role:.cancel) {} } message: { Text("Name your folder and choose its color, icon and artwork. A description is optional.") }
        .alert("Unable to save", isPresented: $showError) { Button("OK", role: .cancel) {} } message: { Text(error) }
        .sheet(isPresented: Binding(get: { sheet != nil }, set: { if !$0 { sheet = nil } }),onDismiss: {
            if let context=pendingFavoriteContext {pendingFavoriteContext=nil;onNewFavoriteContext(context)}
        }) {
            if sheet=="favoriteContext" { favoriteContextSheet } else { editSheet }
        }
        .alert("Remove attachment?",isPresented:$showAttachmentDelete){Button("Remove",role:.destructive){if let id=pendingAttachmentNote,let file=pendingAttachment{run{try onRemoveAttachment(id,file)}}};Button("Cancel",role:.cancel){}} message:{Text("The attached copy will be removed from this note.")}
        .onChange(of: scene) { _ in category = 0; order = 0; grid = false }
        .onChange(of: sheet) { _ in sheetError = "" }
    }
    private var scenery: some View {
        Canvas { context,size in
            let art = context.resolve(Image(prefix + scene))
            let fit = min(size.width / 934, size.height / 1684)
            let source: [CGFloat] = [0, 570, 1260, 1684]
            let dest: [CGFloat] = [0, 570 * fit, size.height - 424 * fit, size.height]
            for index in 0..<3 {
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
        Text(value).font(.system(size: max(10,size*u), weight: bold ? .semibold : .regular, design: serif ? .serif : .default))
    }
    private func plate(_ radius: CGFloat, _ selected: Bool = false) -> some View {
        RoundedRectangle(cornerRadius: radius).fill(selected ? (dark ? rgb(0x594626) : rgb(0x697844)) : fill)
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(gold.opacity(selected ? 1 : 0.38), lineWidth: selected ? 1.5 : 0.8))
            .shadow(color: (dark ? .black : rgb(0xb5a58c)).opacity(0.14), radius: 3, y: 2)
    }
    private func symbol(_ name: String, _ u: CGFloat, _ size: CGFloat = 31) -> some View {
        Image(systemName:name).font(.system(size:max(12,size*u), weight:.medium))
    }
    private func circle(_ symbolName: String, _ u: CGFloat, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { symbol(symbolName,u,29).frame(width: 64*u,height:64*u).background(Circle().fill(fill)).overlay(Circle().stroke(gold.opacity(0.55),lineWidth:0.8)) }
            .buttonStyle(.plain).accessibilityLabel(label)
    }
    private func header(_ title: String, _ subtitle: String, _ u: CGFloat, leading: String? = nil, trailing: String? = nil, action: (() -> Void)? = nil) -> some View {
        VStack(alignment:.leading,spacing: 7*u) {
            HStack {
                circle("arrow.left",u,"Back",action:onBack).accessibilityIdentifier("expanded-back")
                Image(prefix + "leaf").resizable().scaledToFit().frame(width:49*u,height:63*u).accessibilityHidden(true)
                text("Grapsee Notes",30,u,serif:true)
                Spacer()
                if let trailing = trailing, let action = action { circle(trailing,u,trailing=="magnifyingglass" ? "Search" : trailing=="pencil" ? "Edit note" : trailing=="questionmark.circle" ? "Create folder help" : "Search sort",action:action).accessibilityIdentifier(trailing=="pencil" ? "detail-edit" : "expanded-options") }
                if tagsPage || favoritesPage {
                    circle("bell",u,"Notifications, unavailable"){}.disabled(true).accessibilityHint("Not available in this version").accessibilityIdentifier("expanded-notifications")
                }
            }
            HStack(spacing:10*u) {
                if let leading = leading { symbol(leading,u,39).foregroundColor(gold) }
                text(title,title.count > 22 ? 46 : (create ? 62 : 55),u,serif:true,bold:true).lineLimit(2).minimumScaleFactor(0.84).fixedSize(horizontal:false,vertical:true).accessibilityAddTraits(.isHeader).accessibilityIdentifier(pageIdentifier)
            }.frame(maxWidth:(pageIdentifier == "expanded-detail" || pageIdentifier == "expanded-collection") ? 570*u : .infinity,alignment:.leading).padding(.leading,create ? 85*u : 0)
            if !subtitle.isEmpty { text(subtitle,23,u).foregroundColor(muted).frame(maxWidth:pageIdentifier=="expanded-collection" ? 530*u : .infinity,alignment:.leading).padding(.leading,create ? 85*u : 0) }
            HStack(spacing:0){Rectangle().fill(gold).frame(width:38*u,height:max(1,2*u)); Image(systemName:"diamond.fill").font(.system(size:7*u)).foregroundColor(gold); Rectangle().fill(gold.opacity(0.65)).frame(width:55*u,height:max(1,2*u))}.padding(.top,4*u).padding(.leading,create ? 85*u : 0)
        }
    }
    private func section(_ label: String, _ glyph: String, _ u: CGFloat, trailing: String? = nil, action: (() -> Void)? = nil) -> some View {
        HStack(spacing:12*u) {
            symbol(glyph,u,31).foregroundColor(gold)
            text(label,31,u,serif:true,bold:true)
            Spacer()
            if let trailing = trailing, let action = action { Button(action:action) { text(trailing,22,u).foregroundColor(muted) }.buttonStyle(.plain).accessibilityIdentifier(label.hasPrefix("Smart Collections") ? "add-collection" : label.hasPrefix("Attachments") ? "detail-add-attachment" : label.hasPrefix("My Tags") ? "manage-tags" : label=="Recent Searches" ? "search-clear-history" : "section-action") }
        }
    }
    private func chip(_ label: String, _ glyph: String, _ u: CGFloat, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action:action) {
            HStack(spacing:7*u) { if !glyph.isEmpty { symbol(glyph,u,24) }; text(label,23,u).lineLimit(1).minimumScaleFactor(0.75) }
                .padding(.horizontal,12*u).frame(maxWidth:.infinity).frame(minHeight:65*u).foregroundColor(active ? (dark ? rgb(0xffe0a1) : .white) : ink)
                .background { ExpandedFinish(asset:prefix+"folder_finishes",rect:active ? CGRect(x:200,y:142,width:216,height:76) : CGRect(x:420,y:142,width:190,height:74)) }
        }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
    }
    private func rail(_ u: CGFloat) -> some View {
        HStack(spacing:0) {
            railButton("Notes","house",u,!tagsPage && !morePage)
            railButton("Folders","folder",u,false)
            railButton("Tags","tag",u,tagsPage)
            railButton("More","square.grid.2x2",u,morePage)
        }.padding(.horizontal,22*u).padding(.vertical,11*u).frame(height:138*u).background { ExpandedFinish(asset:prefix+"folder_finishes",rect:CGRect(x:0,y:0,width:820,height:138)) }
    }
    private func railButton(_ title:String,_ glyph:String,_ u:CGFloat,_ selected:Bool) -> some View {
        Button { onRoot(title) } label: {
            VStack(spacing:8*u) { symbol(selected && title=="Notes" ? "house.fill" : selected && title=="Tags" ? "tag.fill" : glyph,u,39); text(title,23,u) }
                .frame(maxWidth:.infinity).frame(height:106*u)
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
            simpleRow("Tags & Smart Collections","Organise your notes by tag or rule","tag",u){onRoot("tags")}
                .accessibilityIdentifier("more-tags")
            simpleRow("Archive","Your archived notes","archivebox",u){onNavigate(.collection("archived"))}
                .accessibilityIdentifier("more-archive")
            simpleRow("Folders","Browse your folders","folder",u){onRoot("folders")}
                .accessibilityIdentifier("more-folders")
            simpleRow("New Note","Create a note","square.and.pencil",u){onNew(nil)}
                .accessibilityIdentifier("more-new-note")
        }
    }
    private func run(_ work: () throws -> Void) {
        do { try work() } catch { self.error = error.localizedDescription; if sheet != nil {sheetError=error.localizedDescription} else {showError=true} }
    }
    private func illustration(_ index: Int, _ u: CGFloat) -> some View {
        Image(prefix + "expand_thumb_" + String(index % 8)).resizable().scaledToFill()
            .frame(width: 176*u,height: 104*u).clipShape(RoundedRectangle(cornerRadius: 18*u)).accessibilityHidden(true)
    }
    private func noteCard(_ note:Note,_ u:CGFloat,_ index:Int,context:String?=nil) -> some View {
        let pinControl=context=="pinned" || (context==nil && note.pinned)
        return HStack(spacing:14*u) {
            Button { if case .search=destination,!query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {run {try onRememberSearch(query)}}; onNavigate(.detail(note.id)) } label: {
                HStack(spacing:14*u) {
                    illustration(index,u)
                    VStack(alignment:.leading,spacing:5*u) {
                        text(note.displayTitle,29,u,serif:true,bold:true).lineLimit(1)
                        text(note.body,21,u).foregroundColor(muted).lineLimit(2)
                        if !note.tags.isEmpty { HStack(spacing:5*u){ForEach(book.tags.filter{note.tags.contains($0.id)}.prefix(3)){tag in text(tag.name,18,u).lineLimit(1).padding(.horizontal,8*u).background(Capsule().fill(gold.opacity(0.15)))}} }
                        HStack(spacing:6*u){symbol("doc.text",u,19);Text(note.updatedAt,style:.date).font(.system(size:max(10,19*u)))}.foregroundColor(muted)
                    }.frame(maxWidth:.infinity,alignment:.leading)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("expanded-note-"+note.id.uuidString)
            VStack(spacing:12*u) {
                Button { run { if pinControl { try onMetadata(note.id,!note.pinned,nil,nil,nil) } else { try onMetadata(note.id,nil,!note.favorite,nil,nil) } } } label: {symbol(pinControl ? (note.pinned ? "pin.fill" : "pin") : note.favorite ? "star.fill" : "star",u,28).foregroundColor(gold)}.accessibilityLabel(pinControl ? (note.pinned ? "Unpin" : "Pin") : note.favorite ? "Remove favorite" : "Favorite")
                Menu {
                    Button(note.favorite ? "Remove favorite" : "Favorite") { run { try onMetadata(note.id,nil,!note.favorite,nil,nil) } }
                    Button(note.pinned ? "Unpin" : "Pin") {run{try onMetadata(note.id,!note.pinned,nil,nil,nil)}}
                    Button(note.archived ? "Restore" : "Archive") { run { try onMetadata(note.id,nil,nil,!note.archived,nil) } }
                    Button("Edit") { onOpen(note) }
                    Button("Tags") { tagNote=note.id; chosenTags=Set(note.tags); sheet="noteTags" }
                } label: { symbol("ellipsis",u,27) }
            }.buttonStyle(.plain)
        }.padding(13*u).background(plate(23*u))
    }
    private func createFolder(_ u: CGFloat) -> some View {
        VStack(alignment:.leading,spacing:13*u) {
            header("Create Folder","Set up a new folder to organize your notes.",u,trailing:"questionmark.circle"){showHelp=true}
            ZStack {
                if color==0 && icon==0 && cover==0 {
                    Image(prefix+"expand_create_hero").resizable().scaledToFit().frame(width:360*u,height:195*u)
                } else {
                    Circle().stroke(gold.opacity(0.35),lineWidth:1).frame(width:222*u,height:195*u)
                    Image(systemName:"folder.fill").resizable().scaledToFit().foregroundColor(rgb(palette[color])).frame(width:184*u,height:136*u)
                    if cover>=0 {Image(prefix+"expand_cover_"+String(cover)).resizable().scaledToFill().frame(width:132*u,height:81*u).clipShape(RoundedRectangle(cornerRadius:12*u)).offset(y:15*u)}
                    if icon != 0 || cover < 0 {symbol(icons[icon],u,51).foregroundColor(.white).shadow(color:.black.opacity(0.5),radius:2).offset(y:14*u)}
                }
            }.frame(maxWidth:.infinity).accessibilityHidden(true)
            section("Folder Name *","folder",u)
            TextField("e.g. Reading, Projects, Ideas…",text:$name).focused($createField,equals:.name).submitLabel(.done).onSubmit {createField=nil}.font(.system(size: max(12,25*u))).padding(.horizontal,19*u).frame(height:64*u).background(plate(14*u)).accessibilityIdentifier("create-folder-name")
            section("Folder Colour","paintpalette",u)
            HStack(spacing:14*u) {
                ForEach(palette.indices,id:\.self) { i in
                    Button { createField=nil; color=i } label: {
                        RoundedRectangle(cornerRadius:18*u).fill(rgb(palette[i])).frame(maxWidth:.infinity).frame(height:71*u)
                            .overlay { if i == color { Image(systemName:"checkmark").foregroundColor(.white) } }
                            .overlay(RoundedRectangle(cornerRadius:18*u).stroke(color == i ? gold : .clear,lineWidth:2))
                    }.buttonStyle(.plain).accessibilityLabel("Folder color "+String(i+1)).accessibilityIdentifier("folder-color-"+String(i))
                }
            }
            section("Folder Icon","square.3.layers.3d",u)
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:10*u),count:7),spacing:12*u) {
                ForEach(icons.indices,id:\.self) { i in
                    Button { createField=nil; icon=i } label: {symbol(icons[i],u,32).frame(maxWidth:.infinity).frame(height:66*u).background(plate(15*u,i==icon))}
                        .buttonStyle(.plain).accessibilityLabel(icons[i]).accessibilityIdentifier("folder-icon-"+String(i))
                }
            }
            section("Description (Optional)","doc.text",u)
            TextEditor(text:$description).focused($createField,equals:.description).font(.system(size:max(12,23*u))).scrollContentBackground(.hidden).frame(height:82*u).padding(8*u).background(plate(15*u)).accessibilityIdentifier("create-folder-description")
            HStack {
                if createField != nil {Button("Done"){createField=nil}.font(.system(size:max(12,24*u),weight:.semibold)).buttonStyle(.plain).foregroundColor(gold).accessibilityIdentifier("create-folder-keyboard-done")}
                Spacer(); text(String(description.utf16.count)+"/160",18,u).foregroundColor(muted)
            }.padding(.top,-11*u)
            section("Cover Artwork (Optional)","photo",u)
            HStack(spacing:9*u) {
                ForEach(-1..<4,id:\.self) { i in
                    Button { createField=nil; cover=i } label: {
                        ZStack(alignment:.topTrailing) {
                            if i < 0 { VStack(spacing:6*u) {symbol("photo",u);text("None",20,u)}.frame(maxWidth:.infinity).frame(height:117*u).background(plate(13*u)) }
                            else {
                                Color.clear.overlay {Image(prefix+"expand_cover_"+String(i)).resizable().scaledToFill()}.clipped().frame(height:117*u).clipShape(RoundedRectangle(cornerRadius:13*u))
                            }
                            if cover==i { Image(systemName:"checkmark.circle.fill").foregroundColor(gold).padding(4) }
                        }.frame(width:155*u,height:117*u).contentShape(Rectangle()).overlay(RoundedRectangle(cornerRadius:13*u).stroke(cover==i ? gold : .clear,lineWidth:2))
                    }.buttonStyle(.plain).accessibilityLabel(i == -1 ? "No cover" : "Cover "+String(i+1)).accessibilityIdentifier("folder-cover-"+String(i))
                }
            }

        }
    }
    private func saveFolder(_ u:CGFloat) -> some View {
        Button {
            createField=nil
            run { try onCreateFolder(name,color,icon,description,cover); onBack() }
        } label: {
            HStack {
                symbol("leaf",u,25).foregroundColor(gold)
                Spacer()
                symbol("folder.badge.plus",u)
                text("Save Folder",33,u,serif:true,bold:true)
                Spacer()
                symbol("leaf",u,25).foregroundColor(gold)
            }.padding(.horizontal,37*u).frame(maxWidth:.infinity).frame(height:95*u)
            .foregroundColor(dark ? rgb(0xffe9c7) : .white)
            .background { ExpandedFinish(asset:prefix+"folder_finishes",rect:CGRect(x:200,y:142,width:216,height:76)) }
        }.buttonStyle(.plain).disabled(name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || description.utf16.count>160).accessibilityIdentifier("save-folder")
    }
    private func submitSearch() {
        searchFocused = false
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { run { try onRememberSearch(trimmed) } }
    }
    private func searchPage(_ u: CGFloat) -> some View {
        let q = query.trimmingCharacters(in:.whitespacesAndNewlines)
        let notes = book.visible(q)
        let folders = book.folders.filter { !$0.name.isEmpty && (q.isEmpty ? category==2 : $0.name.localizedCaseInsensitiveContains(q)) }
        let tags = book.tags.filter { q.isEmpty ? category==3 : $0.name.localizedCaseInsensitiveContains(q) }
        let collections = book.allCollections.filter { q.isEmpty ? category==4 : $0.name.localizedCaseInsensitiveContains(q) }
        let count = (category==0 || category==1 ? notes.count : 0) + (category==0 || category==2 ? folders.count : 0) + (category==0 || category==3 ? tags.count : 0) + (category==0 || category==4 ? collections.count : 0)
        return VStack(alignment:.leading,spacing:24*u) {
            header("Search","Find notes, folders, tags and more.",u,trailing:order==0 ? "slider.horizontal.3" : "arrow.up.arrow.down") { order=(order+1)%2 }
            HStack {
                symbol("magnifyingglass",u,35)
                TextField("Search your notes…",text:$query).font(.system(size:max(12,27*u))).focused($searchFocused).submitLabel(.search).onSubmit { submitSearch() }.accessibilityIdentifier("search-input")
                if !query.isEmpty { Button {query=""} label:{symbol("xmark.circle.fill",u)}.buttonStyle(.plain) }
                Button { submitSearch() } label:{symbol("viewfinder",u,38)}.buttonStyle(.plain).accessibilityIdentifier("search-submit").accessibilityLabel("Submit search")
            }.padding(.horizontal,24*u).frame(height:92*u).background(plate(48*u))
            HStack(spacing:8*u) { ForEach(0..<5) { i in
                chip(["All","Notes","Folders","Tags","Collections"][i],["","doc.text","folder","tag","square.3.layers.3d"][i],u,active:category==i) {category=i}
                    .frame(width:CGFloat([117,153,170,139,205][i])*u).accessibilityIdentifier("search-filter-"+["all","notes","folders","tags","collections"][i])
            }}
            section("Recent Searches","clock",u,trailing:"Clear") {run {try onClearSearch()}}
            if book.recentSearches.isEmpty { text("No recent searches",22,u).foregroundColor(muted) }
            ScrollView(.horizontal,showsIndicators:false) {
                HStack { ForEach(book.recentSearches,id:\.self) { recent in chip(recent,"magnifyingglass",u) {query=recent} } }
            }
            section("Results ("+String(count)+")","doc.text",u)
            if count == 0 { text("No matching results.",24,u).foregroundColor(muted) }
            if category==0 || category==1 { ForEach(Array((order==0 ? notes : Array(notes.reversed())).enumerated()),id:\.element.id) { item in noteCard(item.element,u,item.offset) } }
            if category==0 || category==2 { ForEach(folders) { folder in simpleRow(folder.name,"Folder","folder",u) {if !q.isEmpty {run {try onRememberSearch(q)}};onOpenFolder(folder.id)}.accessibilityIdentifier("search-folder-"+folder.id) } }
            if category==0 || category==3 { ForEach(tags) { tag in simpleRow(tag.name,"Tag","tag",u) {if !q.isEmpty {run {try onRememberSearch(q)}};onNavigate(.collection("tag:"+tag.id))} } }
            if category==0 || category==4 { ForEach(collections) { item in simpleRow(item.name,"Collection","square.3.layers.3d",u) {if !q.isEmpty {run {try onRememberSearch(q)}};onNavigate(item.id=="favorites" ? .favorites : .collection(item.id))} } }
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
            header("Tags & Smart Collections","Organize with tags and automatic collections.",u,leading:"tag",trailing:"magnifyingglass") {onNavigate(.search)}
            section("My Tags ("+String(book.tags.count)+")","tag",u,trailing:"Manage") {sheetError="";sheet="manageTags"}
            LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:4),spacing:12*u) {
                ForEach(Array(book.tags.enumerated()),id:\.element.id) { item in tagPill(item.element,item.offset,u) }
                chip("Add Tag","plus",u) {draftName="";draftTagID=nil;draftTagColor=0;sheetError="";sheet="tag"}.accessibilityIdentifier("add-tag")
            }
            section("Smart Collections","square.3.layers.3d",u,trailing:"Manage") {resetCollection();sheet="collection"}
            ForEach(["today","favorites","recent","archived"],id:\.self) { id in collectionRow(id,u) }
            ForEach(book.collections) { c in collectionRow(c.id,u) }
        }
    }
    private func tagPill(_ tag:NoteTag,_ index:Int,_ u:CGFloat)->some View {
        return Button {onNavigate(.collection("tag:"+tag.id))} label: {
            HStack(spacing:7*u){symbol("tag",u,24); text(tag.name,24,u).lineLimit(1).minimumScaleFactor(0.65)}
                .frame(maxWidth:.infinity).frame(height:65*u)
                .foregroundColor(dark ? rgb(0xffedd4) : ink)
                .background(Capsule().fill(rgb(tagPalette[min(max(tag.color,0),tagPalette.count-1)]).opacity(dark ? 0.6 : 0.35)))
                .overlay(Capsule().stroke(gold.opacity(0.25),lineWidth:0.8))
        }.buttonStyle(.plain)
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
                illustration(["today":7,"favorites":6,"recent":3,"archived":2][id] ?? 4,u)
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
    private func collection(_ id:String,_ u:CGFloat) -> some View {
        let notes=collectionNotes(id)
        let c=book.collections.first {$0.id==id}
        return VStack(alignment:.leading,spacing:22*u) {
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
            }.padding(19*u).background(plate(20*u))
            HStack { chip("Add Note","plus",u,active:true) {onNew(nil)}.accessibilityIdentifier("collection-add-note"); chip(category==1 ? "Pinned":"Filter","line.3.horizontal.decrease",u,active:category==1){category=category==0 ? 1:0}.accessibilityIdentifier("collection-filter");chip(order==1 ? "A–Z":"Sort","arrow.up.arrow.down",u){order=(order+1)%2}.accessibilityIdentifier("collection-sort") }
            HStack {section("Notes in this Collection","doc.text",u); Button {grid.toggle()} label:{symbol(grid ? "list.bullet" : "square.grid.2x2",u)}.buttonStyle(.plain).accessibilityIdentifier("collection-grid") }
            let filtered=notes.filter {category==0 || $0.pinned}
            let sorted=order==0 ? filtered : filtered.sorted {$0.displayTitle.localizedCaseInsensitiveCompare($1.displayTitle) == .orderedAscending}
            if grid {
                LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())]) {
                    ForEach(sorted) { n in simpleRow(n.displayTitle,"Note","doc.text",u){onNavigate(.detail(n.id))} }
                }
            } else { ForEach(Array(sorted.enumerated()),id:\.element.id) { item in noteCard(item.element,u,item.offset) } }
            if filtered.isEmpty {text("No notes match this collection yet.",23,u).foregroundColor(muted)}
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
        // The initial highlighted Pinned tab shows both reference sections;
        // explicitly choosing All requires an actual destination choice.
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
            Button("Cancel"){pendingFavoriteContext=nil;sheet=nil}.frame(maxWidth:.infinity)
        }.padding(24).foregroundStyle(ink).presentationDetents([.medium])
            .modifier(ExpandedSheetSurface(color:dark ? rgb(0x17222c) : rgb(0xf8efe2)))
    }
    private func favoriteContextChoice(_ label:String,_ glyph:String,_ context:String,_ id:String)->some View {
        Button {pendingFavoriteContext=context;sheet=nil} label:{
            HStack(spacing:12) {Image(systemName:glyph).foregroundColor(gold);Text(label);Spacer();Image(systemName:"chevron.right").foregroundColor(gold)}
                .padding(14).background(plate(15))
        }.buttonStyle(.plain).accessibilityIdentifier(id)
    }
    private func favorites(_ u:CGFloat) -> some View {
        let pinned=book.notes.filter {$0.pinned && !$0.archived}
        let favorite=book.notes.filter {$0.favorite && !$0.archived}
        return VStack(alignment:.leading,spacing:20*u) {
            header("Pinned & Favorite Notes","Your most important and loved notes, in one place.",u,leading:"star",trailing:"magnifyingglass"){onNavigate(.search)}
            HStack {chip("Pinned","pin",u,active:category==0 || category==1){category=1}.accessibilityIdentifier("favorites-filter-pinned");chip("Favorites","star",u,active:category==2){category=2}.accessibilityIdentifier("favorites-filter-favorites");chip("All","square.grid.2x2",u,active:category==3){category=3}.accessibilityIdentifier("favorites-filter-all");chip("Sort","arrow.up.arrow.down",u){order=(order+1)%2}}
            if category != 2 {
                countHeading("Pinned Notes","pin.fill",pinned.count,u)
                ForEach(Array((order==0 ? pinned : Array(pinned.reversed())).enumerated()),id:\.element.id){item in noteCard(item.element,u,item.offset,context:"pinned")}
                if pinned.isEmpty {text("No pinned notes",24,u).foregroundColor(muted)}
            }
            if category != 1 {
                countHeading("Favorite Notes","star",favorite.count,u)
                ForEach(Array((order==0 ? favorite : Array(favorite.reversed())).enumerated()),id:\.element.id){item in noteCard(item.element,u,item.offset,context:"favorites")}
                if favorite.isEmpty {text("No favorite notes",24,u).foregroundColor(muted)}
            }
        }
    }
    private func detailHeader(_ note:Note,_ u:CGFloat)->some View {
        VStack(alignment:.leading,spacing:9*u) {
            HStack(spacing:10*u) {
                circle("arrow.left",u,"Back",action:onBack).accessibilityIdentifier("expanded-back")
                Image(prefix+"leaf").resizable().scaledToFit().frame(width:49*u,height:63*u).accessibilityHidden(true)
                text("Grapsee Notes",29,u,serif:true)
                Spacer(minLength:0)
                circle("pencil",u,"Edit note"){onOpen(note)}.accessibilityIdentifier("detail-edit")
                ShareLink(item:note.displayTitle+"\n\n"+note.body) {symbol("square.and.arrow.up",u,28).frame(width:61*u,height:61*u).background(Circle().fill(fill))}.buttonStyle(.plain).accessibilityLabel("Share note").accessibilityIdentifier("detail-share")
                circle(note.favorite ? "star.fill" : "star",u,note.favorite ? "Remove favorite" : "Favorite"){run{try onMetadata(note.id,nil,!note.favorite,nil,nil)}}.foregroundColor(gold).accessibilityIdentifier("detail-favorite").accessibilityAddTraits(note.favorite ? .isSelected : [])
                Menu {
                    Button(note.pinned ? "Unpin":"Pin"){run{try onMetadata(note.id,!note.pinned,nil,nil,nil)}}.accessibilityIdentifier("detail-pin")
                    Button(note.archived ? "Restore note" : "Archive note"){run{try onMetadata(note.id,nil,nil,!note.archived,nil)}}
                    Button("Manage tags"){tagNote=note.id;chosenTags=Set(note.tags);sheet="noteTags"}
                } label:{symbol("ellipsis",u,29).frame(width:64*u,height:64*u).background(Circle().fill(fill))}.buttonStyle(.plain).accessibilityIdentifier("detail-more").accessibilityLabel("More options")
            }
            text(note.displayTitle,49,u,serif:true,bold:true).fixedSize(horizontal:false,vertical:true)
                .frame(maxWidth:575*u,alignment:.leading).accessibilityAddTraits(.isHeader).accessibilityIdentifier("expanded-detail")
        }
    }
    @ViewBuilder private func detail(_ id:UUID,_ u:CGFloat) -> some View {
        if let note=book.notes.first(where: {$0.id==id}) {
            VStack(alignment:.leading,spacing:22*u) {
                detailHeader(note,u)
                HStack(spacing:8*u) {
                    ForEach(book.tags.filter{note.tags.contains($0.id)}) { tag in chip(tag.name,"",u){onNavigate(.collection("tag:"+tag.id))}.frame(maxWidth:150*u) }
                    Spacer(minLength:0)
                    chip("Tags","tag",u){tagNote=note.id;chosenTags=Set(note.tags);sheet="noteTags"}.frame(maxWidth:125*u).accessibilityIdentifier("detail-tags")
                }
                HStack {
                    Text(note.updatedAt,style:.date).font(.system(size:max(10,21*u)))
                    Spacer()
                    text(String(note.body.split(whereSeparator:{ $0.isWhitespace }).count)+" words",22,u)
                }.foregroundColor(muted)
                Rectangle().fill(gold.opacity(0.5)).frame(width:90*u,height:1)
                VStack(alignment:.leading,spacing:13*u) {
                    ForEach(Array(note.body.components(separatedBy:"\n").enumerated()),id:\.offset) { line in markdownLine(line.element,u,note.id,line.offset) }
                }.padding(22*u).background(plate(18*u))
                section("Attachments ("+String(note.attachments.count)+")","paperclip",u,trailing:"Add") {onPickAttachment(note.id)}
                LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible()),GridItem(.flexible())],spacing:13*u) {
                    ForEach(note.attachments) { attachment in
                        Button {onViewAttachment(attachment)} label:{ VStack(alignment:.leading,spacing:9*u){symbol(attachment.name.lowercased().hasSuffix(".pdf") ? "doc.richtext" : attachment.name.lowercased().hasSuffix(".csv") ? "tablecells" : "doc.text",u,38).foregroundColor(gold);text(attachment.name,21,u).lineLimit(2);text(ByteCountFormatter.string(fromByteCount:Int64(attachment.byteCount),countStyle:.file),19,u).foregroundColor(muted)}.frame(maxWidth:.infinity,alignment:.leading).padding(13*u).background(plate(15*u))}.buttonStyle(.plain).contextMenu { Button("Remove attachment",role:.destructive){pendingAttachment=attachment.id;pendingAttachmentNote=note.id;showAttachmentDelete=true}.accessibilityIdentifier("attachment-remove-"+attachment.id) }
                    }
                }
                if note.attachments.isEmpty {text("No attachments",23,u).foregroundColor(muted)}
            }
        } else { header("Note not found","This note may have been removed.",u) }
    }
    @ViewBuilder private func markdownLine(_ value:String,_ u:CGFloat,_ noteID:UUID,_ lineIndex:Int) -> some View {
        if value.hasPrefix("#") {
            HStack(alignment:.center,spacing:13*u) {
                symbol("leaf",u,38).foregroundColor(gold)
                text(value.trimmingCharacters(in:CharacterSet(charactersIn:"# ")),34,u,serif:true,bold:true)
            }
        } else if value.hasPrefix("- [ ]") || value.hasPrefix("- [x]") || value.hasPrefix("- [X]") {
            HStack(alignment:.top,spacing:10*u) {
                Button {run {try onToggleChecklist(noteID,lineIndex)}} label:{symbol(value.hasPrefix("- [ ]") ? "square" : "checkmark.square.fill",u,27).foregroundColor(gold)}.buttonStyle(.plain).accessibilityLabel(value.hasPrefix("- [ ]") ? "Mark complete" : "Mark incomplete").accessibilityIdentifier("detail-check-"+String(lineIndex))
                text(String(value.dropFirst(5)).trimmingCharacters(in:.whitespaces),27,u)
            }
        } else if value.hasPrefix(">") {
            HStack(alignment:.top,spacing:11*u){symbol("leaf",u,33).foregroundColor(gold);text(String(value.dropFirst()).trimmingCharacters(in:.whitespaces),26,u,serif:true).italic()}
                .padding(14*u).frame(maxWidth:.infinity,alignment:.leading).background(plate(16*u))
        } else if value.hasPrefix("- ") {
            HStack(alignment:.top,spacing:10*u) {text("•",27,u).foregroundColor(gold);text(String(value.dropFirst(2)),25,u)}
        } else {
            text(value,25,u).textSelection(.enabled)
        }
    }
    private func resetCollection() {
        draftCollectionID=nil;draftName="";chosenTags=[];matchAll=false;requireAttachment=false;collectionDescriptionText="";sheetError=""
    }
    private func prepareCollection(_ value:NoteCollection) {
        draftCollectionID=value.id;draftName=value.name;chosenTags=Set(value.tagIDs);matchAll=value.matchAll;requireAttachment=value.requireAttachment;collectionDescriptionText=value.description;sheetError=""
    }
    @ViewBuilder private var editSheet: some View {
        VStack(alignment:.leading,spacing:16) {
            Text(sheet=="manageTags" ? "Manage Tags" : sheet=="tag" ? (draftTagID==nil ? "Add Tag" : "Edit Tag") : sheet=="noteTags" ? "Note Tags" : sheet=="editCollection" ? "Edit Collection" : "Create Collection").font(.system(.title2,design:.serif))
            if sheet=="manageTags" {
                ScrollView {
                    ForEach(book.tags) {tag in
                        HStack {
                            Button {draftTagID=tag.id;draftName=tag.name;draftTagColor=tag.color;sheetError="";sheet="tag"} label:{Label(tag.name,systemImage:"pencil").frame(maxWidth:.infinity,alignment:.leading)}.buttonStyle(.plain).accessibilityIdentifier("tag-edit-"+tag.name)
                            Button(role:.destructive){pendingDeleteTag=tag.id;showDeleteTag=true}label:{Image(systemName:"trash")}.accessibilityIdentifier("tag-delete-"+tag.name)
                        }.padding(.vertical,8)
                    }
                }
                Button("Add Tag"){draftName="";draftTagID=nil;draftTagColor=0;sheet="tag"}
                Button("Done"){sheet=nil}
            } else {
                if sheet != "noteTags" { TextField("Name",text:$draftName).textFieldStyle(.roundedBorder).accessibilityIdentifier(sheet=="tag" ? "tag-name" : "collection-name") }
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
                                    Button(role:.destructive){pendingDeleteCollection=collection.id;showDeleteCollection=true}label:{Image(systemName:"trash")}
                                }.padding(.vertical,8)
                            }
                        }
                    }
                }
                if sheet=="editCollection" {
                    Button("Delete Collection",role:.destructive){pendingDeleteCollection=draftCollectionID;showDeleteCollection=true}.accessibilityIdentifier("collection-delete")
                }
                HStack {
                    Button("Cancel"){sheet=nil}
                    Spacer()
                    Button("Save") {
                        sheetError=""
                        run {
                            if sheet=="tag" {
                                if let id=draftTagID {try onEditTag(id,draftName,draftTagColor)} else {try onCreateTag(draftName,draftTagColor)}
                            } else if sheet=="noteTags", let id=tagNote {try onMetadata(id,nil,nil,nil,Array(chosenTags).sorted())}
                            else if sheet=="editCollection", let id=draftCollectionID {try onEditCollection(id,draftName,Array(chosenTags).sorted(),matchAll,requireAttachment,collectionDescriptionText)}
                            else {try onCreateCollection(draftName,Array(chosenTags).sorted(),matchAll,requireAttachment,collectionDescriptionText)}
                            sheet=nil
                        }
                    }.disabled(sheet != "noteTags" && draftName.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty).accessibilityIdentifier(sheet=="tag" ? "save-tag" : sheet=="noteTags" ? "save-note-tags" : "save-collection")
                }
            }
            if !sheetError.isEmpty {Text(sheetError).foregroundColor(.red).font(.footnote)}
        }.padding(24).foregroundStyle(ink).presentationDetents([.medium,.large]).modifier(ExpandedSheetSurface(color: dark ? rgb(0x17222c) : rgb(0xf8efe2)))
        .alert("Delete tag?",isPresented:$showDeleteTag){Button("Delete",role:.destructive){if let id=pendingDeleteTag{run{try onDeleteTag(id)}}};Button("Cancel",role:.cancel){}} message:{Text("This removes the tag from notes and collection rules. Your notes are preserved.")}
        .alert("Delete collection?",isPresented:$showDeleteCollection){Button("Delete",role:.destructive){if let id=pendingDeleteCollection{run{try onDeleteCollection(id);sheet=nil;if case .collection(let active)=destination,active==id{onBack()}}}};Button("Cancel",role:.cancel){}} message:{Text("This removes the collection, not the notes it contains.")}
    }
}

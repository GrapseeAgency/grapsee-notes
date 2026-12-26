import SwiftUI

// The artwork is purely decorative. All titles, data, forms and actions below
// are native SwiftUI and are calculated from the local notebook.
struct ExpandedNotesPage: View {
    let book: NotesBook
    let destination: ExpandedDestination
    let onBack: () -> Void
    let onNavigate: (ExpandedDestination) -> Void
    let onRoot: (String) -> Void
    let onOpen: (Note) -> Void
    let onNew: (String?) -> Void
    let onCreateFolder: (String,Int,Int,String,Int) throws -> Void
    let onCreateTag: (String) throws -> Void
    let onCreateCollection: (String,[String]) throws -> Void
    let onEditCollection: (String,String,[String]) throws -> Void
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
    @State private var cover = -1
    @SceneStorage("grapsee-expanded-search") private var query = ""
    @FocusState private var searchFocused: Bool
    @State private var category = 0
    @State private var order = 0
    @State private var grid = false
    @State private var sheet: String? = nil
    @State private var draftName = ""
    @State private var chosenTags: Set<String> = []
    @State private var tagNote: UUID? = nil
    @State private var error = ""
    @State private var showError = false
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
    private var tagsPage: Bool { switch destination {case .tags,.collection: return true; default:return false} }
    private var pageIdentifier: String {
        switch destination {
        case .createFolder: return "expanded-create-folder"
        case .search: return "expanded-search"
        case .tags: return "expanded-tags"
        case .collection: return "expanded-collection"
        case .favorites: return "expanded-favorites"
        case .detail: return "expanded-detail"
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
                        .padding(.bottom, 205*unit)
                        .frame(maxWidth: 520)
                    }.scrollIndicators(.hidden)
                    if !create { rail(unit).padding(.horizontal, 56*unit).padding(.bottom, 12*unit) }
                }
            }
            .foregroundStyle(ink)
        }
        .alert("Unable to save", isPresented: $showError) { Button("OK", role: .cancel) {} } message: { Text(error) }
        .sheet(isPresented: Binding(get: { sheet != nil }, set: { if !$0 { sheet = nil } })) { editSheet }
        .onChange(of: scene) { _ in category = 0; order = 0; grid = false }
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
        Button(action: action) { symbol(symbolName,u).frame(width: 75*u,height:75*u).background(Circle().fill(fill)).overlay(Circle().stroke(gold.opacity(0.55),lineWidth:0.8)) }
            .buttonStyle(.plain).accessibilityLabel(label)
    }
    private func header(_ title: String, _ subtitle: String, _ u: CGFloat, leading: String? = nil, trailing: String? = nil, action: (() -> Void)? = nil) -> some View {
        VStack(alignment:.leading,spacing: 7*u) {
            HStack {
                circle("arrow.left",u,"Back",action:onBack).accessibilityIdentifier("expanded-back")
                Image(prefix + "leaf").resizable().scaledToFit().frame(width:50*u,height:63*u).accessibilityHidden(true)
                text("Grapsee Notes",31,u,serif:true)
                Spacer()
                if let trailing = trailing, let action = action { circle(trailing,u,trailing=="pencil" ? "Edit note" : "Page options",action:action).accessibilityIdentifier(trailing=="pencil" ? "detail-edit" : "expanded-options") }
            }
            HStack(spacing:14*u) {
                if let leading = leading { symbol(leading,u,52).foregroundColor(gold) }
                text(title,title.count > 22 ? 49 : 65,u,serif:true,bold:true).fixedSize(horizontal:false,vertical:true).accessibilityAddTraits(.isHeader).accessibilityIdentifier(pageIdentifier)
            }
            if !subtitle.isEmpty { text(subtitle,24,u).foregroundColor(muted) }
            Rectangle().fill(gold).frame(width:100*u,height:max(1,4*u)).padding(.top,6*u)
        }
    }
    private func section(_ label: String, _ glyph: String, _ u: CGFloat, trailing: String? = nil, action: (() -> Void)? = nil) -> some View {
        HStack(spacing:12*u) {
            symbol(glyph,u,34).foregroundColor(gold)
            text(label,34,u,serif:true,bold:true)
            Spacer()
            if let trailing = trailing, let action = action { Button(action:action) { text(trailing,22,u).foregroundColor(muted) }.buttonStyle(.plain).accessibilityIdentifier(label.hasPrefix("Smart Collections") ? "add-collection" : label.hasPrefix("Attachments") ? "detail-add-attachment" : label.hasPrefix("My Tags") ? "manage-tags" : "section-action") }
        }
    }
    private func chip(_ label: String, _ glyph: String, _ u: CGFloat, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action:action) {
            HStack(spacing:7*u) { if !glyph.isEmpty { symbol(glyph,u,25) }; text(label,24,u).lineLimit(1) }
                .padding(.horizontal,23*u).frame(minHeight:65*u).foregroundColor(active ? (dark ? rgb(0xffe0a1) : .white) : ink)
                .background(plate(32*u,active))
        }.buttonStyle(.plain)
    }
    private func rail(_ u: CGFloat) -> some View {
        HStack(spacing:0) {
            railButton("Notes","house",u,!tagsPage)
            railButton("Folders","folder",u,false)
            railButton("Tags","tag",u,tagsPage)
            railButton("More","square.grid.2x2",u,false)
        }.padding(12*u).frame(height:135*u).background(plate(72*u))
    }
    private func railButton(_ title:String,_ glyph:String,_ u:CGFloat,_ selected:Bool) -> some View {
        Button { onRoot(title) } label: {
            VStack(spacing:8*u) { symbol(glyph,u,39); text(title,23,u) }
                .frame(maxWidth:.infinity).frame(height:106*u)
                .foregroundColor(selected ? (dark ? rgb(0xffdfa5) : .white) : ink)
                .background { if selected { plate(60*u,true) } }
        }.buttonStyle(.plain).accessibilityIdentifier("tab-"+title.lowercased())
    }
    private func run(_ work: () throws -> Void) {
        do { try work() } catch { self.error = error.localizedDescription; showError = true }
    }
    private func illustration(_ index: Int, _ u: CGFloat) -> some View {
        Image(prefix + "expand_thumb_" + String(index % 8)).resizable().scaledToFill()
            .frame(width: 145*u,height: 99*u).clipShape(RoundedRectangle(cornerRadius: 18*u)).accessibilityHidden(true)
    }
    private func noteCard(_ note:Note,_ u:CGFloat,_ index:Int) -> some View {
        HStack(spacing:14*u) {
            Button { if case .search=destination,!query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {run {try onRememberSearch(query)}}; onNavigate(.detail(note.id)) } label: {
                HStack(spacing:14*u) {
                    illustration(index,u)
                    VStack(alignment:.leading,spacing:5*u) {
                        text(note.displayTitle,29,u,serif:true,bold:true).lineLimit(1)
                        text(note.body,21,u).foregroundColor(muted).lineLimit(2)
                        Text(note.updatedAt,style:.date).font(.system(size:max(10,19*u))).foregroundColor(muted)
                    }.frame(maxWidth:.infinity,alignment:.leading)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("expanded-note-"+note.id.uuidString)
            VStack(spacing:12*u) {
                Button { run { try onMetadata(note.id,!note.pinned,nil,nil,nil) } } label: {symbol(note.pinned ? "pin.fill" : "pin",u,28).foregroundColor(gold)}.accessibilityLabel(note.pinned ? "Unpin" : "Pin")
                Menu {
                    Button(note.favorite ? "Remove favorite" : "Favorite") { run { try onMetadata(note.id,nil,!note.favorite,nil,nil) } }
                    Button(note.archived ? "Restore" : "Archive") { run { try onMetadata(note.id,nil,nil,!note.archived,nil) } }
                    Button("Edit") { onOpen(note) }
                    Button("Tags") { tagNote=note.id; chosenTags=Set(note.tags); sheet="noteTags" }
                } label: { symbol("ellipsis",u,27) }
            }.buttonStyle(.plain)
        }.padding(13*u).background(plate(23*u))
    }
    private func createFolder(_ u: CGFloat) -> some View {
        VStack(alignment:.leading,spacing:23*u) {
            header("Create Folder","Set up a new folder to organize your notes.",u)
            ZStack {
                Circle().stroke(gold.opacity(0.35),lineWidth:1).frame(width:235*u,height:235*u)
                Image(prefix+"expand_create_hero").resizable().scaledToFit().frame(width:255*u,height:190*u)
                symbol(icons[icon],u,60).foregroundColor(rgb(palette[color])).offset(y:20*u)
            }.frame(maxWidth:.infinity).accessibilityHidden(true)
            section("Folder Name *","folder",u)
            TextField("e.g. Reading, Projects, Ideas…",text:$name).font(.system(size: max(12,25*u))).padding(17*u).background(plate(14*u)).accessibilityIdentifier("create-folder-name")
            section("Folder Colour","paintpalette",u)
            HStack(spacing:14*u) {
                ForEach(palette.indices,id:\.self) { i in
                    Button { color=i } label: {
                        RoundedRectangle(cornerRadius:18*u).fill(rgb(palette[i])).frame(maxWidth:.infinity).frame(height:71*u)
                            .overlay { if i == color { Image(systemName:"checkmark").foregroundColor(.white) } }
                            .overlay(RoundedRectangle(cornerRadius:18*u).stroke(color == i ? gold : .clear,lineWidth:2))
                    }.buttonStyle(.plain).accessibilityLabel("Folder color "+String(i+1))
                }
            }
            section("Folder Icon","square.3.layers.3d",u)
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:10*u),count:7),spacing:12*u) {
                ForEach(icons.indices,id:\.self) { i in
                    Button { icon=i } label: {symbol(icons[i],u,32).frame(maxWidth:.infinity).frame(height:66*u).background(plate(15*u,i==icon))}
                        .buttonStyle(.plain).accessibilityLabel(icons[i])
                }
            }
            section("Description (Optional)","doc.text",u)
            TextEditor(text:$description).font(.system(size:max(12,23*u))).scrollContentBackground(.hidden).frame(height:95*u).padding(10*u).background(plate(15*u)).accessibilityIdentifier("create-folder-description")
            HStack { Spacer(); text(String(description.count)+"/160",18,u).foregroundColor(muted) }
            section("Cover Artwork (Optional)","photo",u)
            HStack(spacing:9*u) {
                ForEach(-1..<4,id:\.self) { i in
                    Button { cover=i } label: {
                        ZStack(alignment:.topTrailing) {
                            if i < 0 { VStack {symbol("photo",u);text("None",20,u)}.frame(maxWidth:.infinity).frame(height:117*u).background(plate(13*u)) }
                            else { Image(prefix+"expand_cover_"+String(i)).resizable().scaledToFill().frame(height:117*u).clipped().cornerRadius(13*u) }
                            if cover==i { Image(systemName:"checkmark.circle.fill").foregroundColor(gold).padding(4) }
                        }.overlay(RoundedRectangle(cornerRadius:13*u).stroke(cover==i ? gold : .clear,lineWidth:2))
                    }.buttonStyle(.plain).accessibilityLabel(i == -1 ? "No cover" : "Cover "+String(i+1))
                }
            }
            Button {
                run { try onCreateFolder(name,color,icon,description,cover); onBack() }
            } label: { HStack {symbol("folder.badge.plus",u);text("Save Folder",34,u,serif:true,bold:true)}.frame(maxWidth:.infinity).frame(height:95*u).foregroundColor(.white).background(plate(49*u,true)) }
                .buttonStyle(.plain).disabled(name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || description.utf16.count>160).accessibilityIdentifier("save-folder")
        }
    }
    private func submitSearch() {
        searchFocused = false
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { run { try onRememberSearch(trimmed) } }
    }
    private func searchPage(_ u: CGFloat) -> some View {
        let q = query.trimmingCharacters(in:.whitespacesAndNewlines)
        let notes = book.visible(q)
        let folders = book.folders.filter { !$0.name.isEmpty && !q.isEmpty && $0.name.localizedCaseInsensitiveContains(q) }
        let tags = book.tags.filter { !q.isEmpty && $0.name.localizedCaseInsensitiveContains(q) }
        let collections = book.allCollections.filter { !q.isEmpty && $0.name.localizedCaseInsensitiveContains(q) }
        let count = (category==0 || category==1 ? notes.count : 0) + (category==0 || category==2 ? folders.count : 0) + (category==0 || category==3 ? tags.count : 0) + (category==0 || category==4 ? collections.count : 0)
        return VStack(alignment:.leading,spacing:25*u) {
            header("Search","Find notes, folders, tags and more.",u,trailing:"slider.horizontal.3") { order=(order+1)%2 }
            HStack {
                symbol("magnifyingglass",u,44)
                TextField("Search your notes…",text:$query).font(.system(size:max(12,27*u))).focused($searchFocused).submitLabel(.search).onSubmit { submitSearch() }.accessibilityIdentifier("search-input")
                if !query.isEmpty { Button {query=""} label:{symbol("xmark.circle.fill",u)}.buttonStyle(.plain) }
                Button { submitSearch() } label:{symbol("arrow.right",u)}.buttonStyle(.plain).accessibilityIdentifier("search-submit").accessibilityLabel("Submit search")
            }.padding(20*u).background(plate(40*u))
            ScrollView(.horizontal,showsIndicators:false) {
                HStack(spacing:9*u) { ForEach(0..<5) { i in
                    chip(["All","Notes","Folders","Tags","Collections"][i],["","doc.text","folder","tag","square.3.layers.3d"][i],u,active:category==i) {category=i}
                }}
            }
            section("Recent Searches","clock",u,trailing:"Clear") {run {try onClearSearch()}}
            if book.recentSearches.isEmpty { text("No recent searches",22,u).foregroundColor(muted) }
            ScrollView(.horizontal,showsIndicators:false) {
                HStack { ForEach(book.recentSearches,id:\.self) { recent in chip(recent,"magnifyingglass",u) {query=recent} } }
            }
            section("Results ("+String(count)+")","doc.text",u)
            if count == 0 { text("No matching results.",24,u).foregroundColor(muted) }
            if category==0 || category==1 { ForEach(Array((order==0 ? notes : Array(notes.reversed())).enumerated()),id:\.element.id) { item in noteCard(item.element,u,item.offset) } }
            if category==0 || category==2 { ForEach(folders) { folder in simpleRow(folder.name,"Folder","folder",u) {run {try onRememberSearch(q)};onOpenFolder(folder.id)} } }
            if category==0 || category==3 { ForEach(tags) { tag in simpleRow(tag.name,"Tag","tag",u) {run {try onRememberSearch(q)};onNavigate(.collection("tag:"+tag.id))} } }
            if category==0 || category==4 { ForEach(collections) { item in simpleRow(item.name,"Collection","square.3.layers.3d",u) {run {try onRememberSearch(q)};onNavigate(item.id=="favorites" ? .favorites : .collection(item.id))} } }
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
            section("My Tags ("+String(book.tags.count)+")","tag",u,trailing:"Manage") {draftName="";sheet="tag"}
            LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:4),spacing:12*u) {
                ForEach(book.tags) { tag in chip(tag.name,"tag",u) {onNavigate(.collection("tag:"+tag.id))} }
                chip("Add Tag","plus",u) {draftName="";sheet="tag"}.accessibilityIdentifier("add-tag")
            }
            section("Smart Collections","square.3.layers.3d",u,trailing:"Manage") {draftName="";chosenTags=[];sheet="collection"}
            ForEach(["today","favorites","recent","archived"],id:\.self) { id in collectionRow(id,u) }
            ForEach(book.collections) { c in collectionRow(c.id,u) }
        }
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
                illustration(["today","favorites","recent","archived"].firstIndex(of:id) ?? 0,u)
                VStack(alignment:.leading,spacing:8*u) {
                    text(collectionName(id),33,u,serif:true,bold:true)
                    text(String(collectionNotes(id).count)+" notes",23,u).foregroundColor(muted)
                }
                Spacer();symbol("chevron.right",u,28)
            }.padding(12*u).background(plate(20*u))
        }.buttonStyle(.plain).accessibilityIdentifier("collection-"+id)
    }
    private func collection(_ id:String,_ u:CGFloat) -> some View {
        let notes=collectionNotes(id)
        let c=book.collections.first {$0.id==id}
        return VStack(alignment:.leading,spacing:22*u) {
            header(collectionName(id),"A focused collection for your notes and materials.",u,leading:"square.3.layers.3d",trailing:"magnifyingglass") {onNavigate(.search)}
            HStack {
                HStack {symbol("doc.text",u);text(String(notes.count)+" Notes",24,u)}.padding(16*u).background(plate(24*u))
                if c != nil { chip("Edit Collection","pencil",u) {draftName=c?.name ?? "";chosenTags=Set(c?.tagIDs ?? []);sheet="editCollection"} }
            }
            HStack {
                VStack(alignment:.leading) {text("Collection Type",21,u);text("Smart Collection",25,u,bold:true)}
                Spacer()
                VStack(alignment:.leading) {text("Matching Rules",21,u);text(c == nil ? collectionName(id) : String(c?.tagIDs.count ?? 0)+" tags",24,u)}
            }.padding(22*u).background(plate(20*u))
            HStack { chip("Add Note","plus",u,active:true) {onNew(nil)}; chip("Filter","line.3.horizontal.decrease",u,active:category==1){category=category==0 ? 1:0};chip("Sort","arrow.up.arrow.down",u){order=(order+1)%2} }
            HStack {section("Notes in this Collection","doc.text",u); Button {grid.toggle()} label:{symbol(grid ? "list.bullet" : "square.grid.2x2",u)}.buttonStyle(.plain) }
            let filtered=notes.filter {category==0 || $0.pinned}
            let sorted=order==0 ? filtered : filtered.sorted {$0.displayTitle.localizedCaseInsensitiveCompare($1.displayTitle)==.orderedAscending}
            if grid {
                LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())]) {
                    ForEach(sorted) { n in simpleRow(n.displayTitle,"Note","doc.text",u){onNavigate(.detail(n.id))} }
                }
            } else { ForEach(Array(sorted.enumerated()),id:\.element.id) { item in noteCard(item.element,u,item.offset) } }
            if notes.isEmpty {text("No notes match this collection yet.",23,u).foregroundColor(muted)}
        }
    }
    private func favorites(_ u:CGFloat) -> some View {
        let pinned=book.notes.filter {$0.pinned && !$0.archived}
        let favorite=book.notes.filter {$0.favorite && !$0.archived}
        return VStack(alignment:.leading,spacing:20*u) {
            header("Pinned & Favorite Notes","Your most important and loved notes, in one place.",u,leading:"star",trailing:"magnifyingglass"){onNavigate(.search)}
            HStack {chip("Pinned","pin",u,active:category==1){category=1};chip("Favorites","star",u,active:category==2){category=2};chip("All","square.grid.2x2",u,active:category==0){category=0};chip("Sort","arrow.up.arrow.down",u){order=(order+1)%2}}
            if category != 2 {
                section("Pinned Notes ("+String(pinned.count)+")","pin.fill",u)
                ForEach(Array((order==0 ? pinned : Array(pinned.reversed())).enumerated()),id:\.element.id){item in noteCard(item.element,u,item.offset)}
                if pinned.isEmpty {text("No pinned notes",24,u).foregroundColor(muted)}
            }
            if category != 1 {
                section("Favorite Notes ("+String(favorite.count)+")","star",u)
                ForEach(Array((order==0 ? favorite : Array(favorite.reversed())).enumerated()),id:\.element.id){item in noteCard(item.element,u,item.offset)}
                if favorite.isEmpty {text("No favorite notes",24,u).foregroundColor(muted)}
            }
            HStack {Spacer();circle("plus",u,"New note"){onNew(nil)}}
        }
    }
    @ViewBuilder private func detail(_ id:UUID,_ u:CGFloat) -> some View {
        if let note=book.notes.first(where: {$0.id==id}) {
            VStack(alignment:.leading,spacing:22*u) {
                header(note.displayTitle,"",u,trailing:"pencil"){onOpen(note)}
                HStack {
                    ForEach(book.tags.filter{note.tags.contains($0.id)}) { tag in chip(tag.name,"tag",u){onNavigate(.collection("tag:"+tag.id))} }
                }
                HStack {
                    Text(note.updatedAt,style:.date).font(.system(size:max(10,21*u)))
                    Spacer()
                    text(String(note.body.split(whereSeparator:{ $0.isWhitespace }).count)+" words",22,u)
                }.foregroundColor(muted)
                HStack {
                    chip(note.pinned ? "Pinned":"Pin","pin",u,active:note.pinned){run{try onMetadata(note.id,!note.pinned,nil,nil,nil)}}.accessibilityIdentifier("detail-pin")
                    chip(note.favorite ? "Favorite":"Favorite","star",u,active:note.favorite){run{try onMetadata(note.id,nil,!note.favorite,nil,nil)}}.accessibilityIdentifier("detail-favorite")
                    chip("Tags","tag",u){tagNote=note.id;chosenTags=Set(note.tags);sheet="noteTags"}.accessibilityIdentifier("detail-tags")
                }
                VStack(alignment:.leading,spacing:18*u) {
                    ForEach(Array(note.body.components(separatedBy:"\n").enumerated()),id:\.offset) { line in markdownLine(line.element,u) }
                }.padding(22*u).background(plate(18*u))
                section("Attachments ("+String(note.attachments.count)+")","paperclip",u,trailing:"Add") {onPickAttachment(note.id)}
                LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible()),GridItem(.flexible())],spacing:13*u) {
                    ForEach(note.attachments) { attachment in
                        Button {onViewAttachment(attachment)} label:{ VStack(alignment:.leading,spacing:9*u){symbol("doc",u,40).foregroundColor(gold);text(attachment.name,21,u).lineLimit(2)}.frame(maxWidth:.infinity,alignment:.leading).padding(13*u).background(plate(15*u))}.buttonStyle(.plain)
                    }
                }
                if note.attachments.isEmpty {text("No attachments",23,u).foregroundColor(muted)}
            }
        } else { header("Note not found","This note may have been removed.",u) }
    }
    @ViewBuilder private func markdownLine(_ value:String,_ u:CGFloat) -> some View {
        if value.hasPrefix("#") {
            text(value.trimmingCharacters(in:CharacterSet(charactersIn:"# ")),34,u,serif:true,bold:true)
        } else if value.hasPrefix("- [ ]") || value.hasPrefix("- [x]") || value.hasPrefix("- [X]") {
            HStack(alignment:.top,spacing:10*u) {
                symbol(value.hasPrefix("- [ ]") ? "square" : "checkmark.square.fill",u,27).foregroundColor(gold)
                text(String(value.dropFirst(5)).trimmingCharacters(in:.whitespaces),27,u)
            }
        } else if value.hasPrefix("- ") {
            HStack(alignment:.top,spacing:10*u) {text("•",27,u);text(String(value.dropFirst(2)),27,u)}
        } else {
            text(value,28,u,serif:true).textSelection(.enabled)
        }
    }
    private var editSheet: some View {
        VStack(alignment:.leading,spacing:16) {
            Text(sheet=="tag" ? "Add Tag" : sheet=="noteTags" ? "Note Tags" : sheet=="editCollection" ? "Edit Collection" : "Create Collection").font(.system(.title2,design:.serif))
            if sheet != "noteTags" { TextField("Name",text:$draftName).textFieldStyle(.roundedBorder).accessibilityIdentifier(sheet=="tag" ? "tag-name" : "collection-name") }
            if sheet != "tag" {
                ScrollView {
                    ForEach(book.tags) { tag in
                        Button {if chosenTags.contains(tag.id){chosenTags.remove(tag.id)}else{chosenTags.insert(tag.id)}} label:{ HStack {Text(tag.name); Spacer(); Image(systemName:chosenTags.contains(tag.id) ? "checkmark.square.fill" : "square")}}.buttonStyle(.plain).padding(.vertical,8).accessibilityIdentifier((sheet=="noteTags" ? "note-tag-" : "collection-tag-")+tag.name)
                    }
                }
            }
            HStack {
                Button("Cancel"){sheet=nil}
                Spacer()
                Button("Save") {
                    run {
                        if sheet=="tag" {try onCreateTag(draftName)}
                        else if sheet=="noteTags", let id=tagNote {try onMetadata(id,nil,nil,nil,Array(chosenTags).sorted())}
                        else if sheet=="editCollection", case .collection(let id)=destination {try onEditCollection(id,draftName,Array(chosenTags).sorted())}
                        else {try onCreateCollection(draftName,Array(chosenTags).sorted())}
                        sheet=nil
                    }
                }.disabled(sheet != "noteTags" && draftName.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty).accessibilityIdentifier(sheet=="tag" ? "save-tag" : sheet=="noteTags" ? "save-note-tags" : "save-collection")
            }
        }.padding(24).foregroundStyle(ink).presentationDetents([.medium,.large]).presentationBackground(dark ? rgb(0x17222c) : rgb(0xf8efe2))
    }
}

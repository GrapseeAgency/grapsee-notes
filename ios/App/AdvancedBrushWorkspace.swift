import Foundation
import SwiftUI
import UIKit
import ImageIO
import UniformTypeIdentifiers

private enum BrushOriginFilter: String, CaseIterable, Identifiable {
    case all, builtIn, imported, custom
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all:return "All"
        case .builtIn:return "Built-in"
        case .imported:return "Imported"
        case .custom:return "Custom"
        }
    }
}
private enum BrushSort: String, CaseIterable {
    case catalog, name, recent, favourites
    var title: String {
        switch self {
        case .catalog:return "Catalogue"
        case .name:return "Name A–Z"
        case .recent:return "Recent"
        case .favourites:return "Favourites first"
        }
    }
}
private enum BrushEditorTab: String, CaseIterable, Identifiable {
    case shape, grain, dynamics, pressure, tilt, spacing, smoothing, opacity, texture
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var icon: String {
        switch self {
        case .shape:return "paintbrush.pointed.fill"
        case .grain:return "circle.dotted"
        case .dynamics:return "waveform.path"
        case .pressure:return "speedometer"
        case .tilt:return "angle"
        case .spacing:return "ellipsis"
        case .smoothing:return "waveform.path.ecg"
        case .opacity:return "square.on.square"
        case .texture:return "waveform"
        }
    }
}
private enum BrushLibraryTab: String, CaseIterable {
    case settings, dynamics, texture
    var title: String { rawValue.capitalized }
    var icon: String {
        switch self {case .settings:return "slider.horizontal.3";case .dynamics:return "paintbrush";case .texture:return "square.grid.2x2"}
    }
}
private enum BrushOverlay: String, Identifiable {
    case newBrush, saveBrush, collections, transfer, about, filter, more, deleteBrush
    var id:String{rawValue}
    var title:String{
        switch self{
        case .newBrush:return "Create brush"
        case .saveBrush:return "Save brush preset"
        case .collections:return "Brush sets"
        case .transfer:return "Import / Export"
        case .about:return "About brush"
        case .filter:return "Filter brushes"
        case .more:return "Brush actions"
        case .deleteBrush:return "Remove brush?"
        }
    }
}

@MainActor
struct AdvancedBrushWorkspace: View {
    @Binding var engine: DrawingEngine
    @Environment(\.advancedLayoutVisibility) private var layout
    let page: AdvancedDrawingPage
    let metrics: AdvancedMetrics
    let onPageChange: (AdvancedDrawingPage) -> Void
    let onClose: () -> Void
    let onSave: () -> Void

    @State private var category = "All Brushes"
    @State private var origin: BrushOriginFilter = .all
    @State private var sort: BrushSort = .catalog
    @State private var query = ""
    @State private var grid = false
    @FocusState private var searchFocused: Bool
    @State private var editorTab: BrushEditorTab = .shape
    @State private var libraryTab: BrushLibraryTab = .settings
    @State private var previewMode = "stroke"
    @State private var overlay: BrushOverlay?
    @State private var nameInput = ""
    @State private var setName = ""
    @State private var selectedIds: Set<String> = []
    @State private var collectionFilter: Set<String>?
    @State private var busy = false
    @State private var message = ""
    @State private var importing = false
    @State private var sourceImport: (tip:Bool,alpha:Bool)?
    @State private var exporting = false
    @State private var exportFile: AdvancedDataFile?
    @State private var exportName = "Drawing Brushes.json"
    @State private var previewExpanded = true
    @State private var propertiesExpanded = true
    @State private var advancedExpanded = true
    @State private var centerExpanded = true

    private var state: AdvancedBrushState { engine.advancedBrushState }
    private var profiles: [AdvancedBrushProfile] { state.allProfiles }
    private var selected: AdvancedBrushProfile? { state.selectedProfile }
    private var live: AdvancedBrushProfile? { state.selectedProfile }
    private var draft: AdvancedBrushSettings { state.selectedProfile.settings }
    private var categories: [String] {
        ["All Brushes","Favorites","Recent"] + AdvancedBrushCatalog.categories
    }
    private var visibleProfiles: [AdvancedBrushProfile] {
        var values = profiles
        switch category {
        case "Favorites": values = values.filter{state.favorites.contains($0.id)}
        case "Recent": values = state.recent.compactMap{id in profiles.first{$0.id==id}}
        case "All Brushes": break
        case "Custom": values = values.filter{$0.origin=="custom"}
        default:values=values.filter{$0.category==category}
        }
        if let collectionFilter { values=values.filter{collectionFilter.contains($0.id)} }
        if origin != .all {
            let kind=origin == .builtIn ? "built-in":origin.rawValue
            values=values.filter{$0.origin==kind}
        }
        let term=query.trimmingCharacters(in:.whitespacesAndNewlines)
        if !term.isEmpty {
            values=values.filter{($0.name+" "+$0.subtitle+" "+$0.category).localizedCaseInsensitiveContains(term)}
        }
        switch sort {
        case .catalog:break
        case .name:values.sort{$0.name.localizedStandardCompare($1.name) == .orderedAscending}
        case .recent:
            let ranked=Dictionary(uniqueKeysWithValues:state.recent.enumerated().map{($0.element,$0.offset)})
            values.sort{(ranked[$0.id] ?? Int.max)<(ranked[$1.id] ?? Int.max)}
        case .favourites:
            values.sort{(state.favorites.contains($0.id) ? 0:1)<(state.favorites.contains($1.id) ? 0:1)}
        }
        return values
    }

    var body: some View {
        ZStack {
            if page == .brushEditor { editorPage }
            else { libraryPage }
            if !message.isEmpty {
                VStack { Spacer()
                    Text(message).font(.system(size:metrics.font(17),design:.serif))
                        .padding(11).modifier(AdvancedPlate(radius:13)).padding(7)
                        .accessibilityIdentifier("advanced-brush-feedback")
                }.allowsHitTesting(false)
            }
            if let overlay { overlayView(overlay) }
            if busy {
                Color.black.opacity(0.28).ignoresSafeArea()
                ProgressView("Preparing brush file…").padding(20).modifier(AdvancedPlate(radius:16))
                    .accessibilityIdentifier("advanced-brush-busy")
            }
        }.fileImporter(isPresented:$importing,allowedContentTypes:sourceImport == nil ? [.json,.data]:[.image],allowsMultipleSelection:false,onCompletion:finishImport)
            .fileExporter(isPresented:$exporting,document:exportFile,contentType:.json,defaultFilename:exportName){result in
                switch result {
                case .success: toast("Brush set exported");exportFile=nil
                case .failure(let error):
                    if (error as NSError).code != NSUserCancelledError {toast("The brush file could not be exported")}
                }
            }
    }

    // Reference 01: 264 / 374 / 601 / 374 px panels at 1672 px.
    private var libraryPage: some View {
        VStack(spacing:metrics.gap) {
            AdvancedHeader(title:"Brush & Pencil Library",metrics:metrics,onClose:onClose) { libraryHeaderActions }
            HStack(spacing:metrics.gap) {
                if layout.left{categoryPanel(editor:false).frame(width:metrics.x(264));brushListPanel(editor:false).frame(width:metrics.x(374))}
                libraryPreviewColumn.frame(maxWidth:.infinity)
                if layout.right{librarySettings.frame(width:metrics.x(374))}
            }.padding(.horizontal,metrics.edge).frame(maxHeight:.infinity)
            if layout.bottom{libraryFooter}
        }.padding(.bottom,metrics.edge)
    }

    private var libraryHeaderActions: some View {
        HStack(spacing:max(3,metrics.x(13))) {
            HStack(spacing:6) {
                Button { searchFocused=true } label:{
                    Image(systemName:"magnifyingglass").foregroundStyle(AdvancedTheme.glyph)
                }.keyboardShortcut("k",modifiers:.command).accessibilityLabel("Focus brush search")
                TextField("Search brushes, pencils, styles…",text:$query)
                    .font(.system(size:metrics.font(17,floor:11),design:.serif))
                    .focused($searchFocused).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .accessibilityIdentifier("advanced-brush-search")
                if metrics.width>=1100 {Text("⌘ K").font(.caption2).padding(3).modifier(AdvancedPlate(radius:4,subtle:true))}
            }.padding(.horizontal,8).frame(width:max(126,metrics.x(392)),height:metrics.hit(42))
                .modifier(AdvancedPlate(radius:15,subtle:true))
            AdvancedIconButton(symbol:"line.3.horizontal.decrease",label:"Filter brushes",id:"advanced-brush-filter",
                               metrics:metrics){overlay = .filter}
            AdvancedIconButton(symbol:"heart",label:"Favourites",id:"advanced-brush-header-favourites",
                               metrics:metrics,selected:category=="Favorites"){category=category=="Favorites" ? "All Brushes":"Favorites";origin = .all;collectionFilter=nil}
            AdvancedIconButton(symbol:"icloud.and.arrow.down",label:"Import local brush file",id:"advanced-brush-import",
                               metrics:metrics){beginImport()}
            AdvancedIconButton(symbol:"ellipsis",label:"Brush actions",id:"advanced-brush-more",metrics:metrics){overlay = .more}
        }
    }

    private func categoryPanel(editor:Bool)->some View {
        AdvancedPanel(metrics:metrics,id:editor ? "advanced-editor-categories":"advanced-library-categories",padding:7) {
            VStack(spacing:3) {
                if editor {
                    AdvancedTitle(title:"Brush Library",symbol:"square.3.layers.3d",metrics:metrics) {
                        AdvancedIconButton(symbol:"plus",label:"Create brush",id:"advanced-editor-create",metrics:metrics){newBrush()}
                    }
                    AdvancedRule()
                }
                ScrollView(.vertical,showsIndicators:true) {
                    VStack(spacing:1) {
                        ForEach(categories,id:\.self) { item in
                            categoryRow(item,editor:editor)
                            if item=="Recent" { AdvancedRule().padding(.vertical,4) }
                        }
                    }
                }
                if !editor {
                    AdvancedChip(title:"Create Brush",symbol:"plus",metrics:metrics,id:"advanced-brush-create"){newBrush()}
                }
            }
        }
    }

    private func categoryCount(_ item:String)->Int {
        switch item {
        case "All Brushes":return profiles.count
        case "Favorites":return profiles.filter{state.favorites.contains($0.id)}.count
        case "Recent":return profiles.filter{state.recent.contains($0.id)}.count
        case "Custom":return profiles.filter{$0.origin=="custom"}.count
        default:return profiles.filter{$0.category==item}.count
        }
    }
    private func categoryIcon(_ item:String)->String {
        switch item {
        case "All Brushes":return "square.grid.2x2"
        case "Favorites":return "heart"
        case "Recent":return "clock"
        case "Pencils & Graphite":return "pencil"
        case "Pens & Ink":return "pencil.tip"
        case "Calligraphy":return "textformat"
        case "Painting","Oils & Acrylic":return "paintbrush.pointed"
        case "Watercolour":return "drop"
        case "Charcoal & Chalk","Pastel","Textured":return "pencil.and.outline"
        case "Effects":return "sparkles"
        case "Spray & Particles":return "circle.dotted"
        case "Nature":return "leaf"
        case "Pattern & Stamp":return "square.grid.3x3"
        case "Custom":return "person.crop.circle"
        default:return "paintbrush"
        }
    }
    private func categoryRow(_ item:String,editor:Bool)->some View {
        let active=category==item
        return Button {
            category=item;origin = .all;collectionFilter=nil
        } label:{
            HStack(spacing:max(5,metrics.x(11))) {
                Image(systemName:categoryIcon(item)).font(.system(size:metrics.font(22,floor:14)))
                    .foregroundStyle(AdvancedTheme.glyph)
                Text(item).font(.system(size:metrics.font(17,floor:11),design:.serif))
                    .lineLimit(1).minimumScaleFactor(0.55)
                Spacer(minLength:2)
                if !editor {Text(String(categoryCount(item))).font(.system(size:metrics.font(15,floor:10),design:.serif))}
            }.padding(.horizontal,7).frame(maxWidth:.infinity,minHeight:metrics.hit(39))
                .background {
                    if active {Color.clear.modifier(AdvancedPlate(selected:true,radius:11,glow:true))}
                }.contentShape(Rectangle())
        }.accessibilityIdentifier("advanced-brush-category-"+slug(item))
            .accessibilityLabel(item + ", " + String(categoryCount(item)) + " brushes")
            .accessibilityAddTraits(active ? .isSelected:[])
    }

    private func brushListPanel(editor:Bool)->some View {
        AdvancedPanel(metrics:metrics,id:editor ? "advanced-editor-brush-list":"advanced-library-brush-list",padding:6) {
            VStack(spacing:metrics.gap) {
                if !editor {
                    HStack(spacing:3) {
                        ForEach(BrushOriginFilter.allCases){item in
                            AdvancedChip(title:item.title,metrics:metrics,selected:origin==item,
                                         id:"advanced-brush-origin-"+item.rawValue,minimum:34){origin=item}
                        }
                    }
                    HStack(spacing:4) {
                        AdvancedMenu(title:"Sort",values:BrushSort.allCases,selected:sort,label:{$0.title},onPick:{sort=$0},metrics:metrics,id:"advanced-brush-sort")
                        AdvancedIconButton(symbol:"square.grid.2x2",label:"Grid view",id:"advanced-brush-grid",metrics:metrics,selected:grid){grid=true}
                        AdvancedIconButton(symbol:"list.bullet",label:"List view",id:"advanced-brush-list",metrics:metrics,selected:!grid){grid=false}
                    }
                }
                if visibleProfiles.isEmpty {
                    Text("No brushes match this filter.").font(.system(size:metrics.font(18),design:.serif)).foregroundStyle(AdvancedTheme.secondary)
                        .frame(maxWidth:.infinity,maxHeight:.infinity)
                } else {
                    ScrollView(.vertical,showsIndicators:true) {
                        if grid && !editor {
                            LazyVGrid(columns:[GridItem(.flexible(),spacing:4),GridItem(.flexible(),spacing:4)],spacing:5) {
                                ForEach(visibleProfiles,id:\.id){brushCard($0,editor:editor,compactCard:true)}
                            }
                        } else {
                            LazyVStack(spacing:4) {
                                ForEach(visibleProfiles,id:\.id){brushCard($0,editor:editor,compactCard:false)}
                            }
                        }
                    }.accessibilityIdentifier("advanced-brush-list-scroll")
                }
            }
        }
    }

    private func brushCard(_ profile:AdvancedBrushProfile,editor:Bool,compactCard:Bool)->some View {
        let chosen=state.selectedId==profile.id
        let favourite=state.favorites.contains(profile.id)
        let previewProfile=chosen ? state.selectedProfile:profile
        return HStack(spacing:3) {
            Button { select(profile.id) } label: {
                if editor || compactCard {
                    VStack(alignment:.leading,spacing:1) {
                        Text(profile.name).font(.system(size:metrics.font(17,floor:11),design:.serif)).lineLimit(1).minimumScaleFactor(0.65)
                        AdvancedBrushSample(profile:previewProfile,mode:"stroke",colour:"#F9EED5",pixelWidth:180,pixelHeight:54)
                            .frame(height:max(24,metrics.x(49)))
                    }.frame(maxWidth:.infinity,alignment:.leading)
                }else{
                    HStack(spacing:max(5,metrics.x(12))) {
                        AdvancedBrushSample(profile:previewProfile,mode:"stroke",colour:"#F9EED5",pixelWidth:180,pixelHeight:56)
                            .frame(width:metrics.x(142),height:max(25,metrics.x(56)))
                        VStack(alignment:.leading,spacing:3) {
                            Text(profile.name).font(.system(size:metrics.font(18,floor:12),weight:.medium,design:.serif)).lineLimit(1).minimumScaleFactor(0.63)
                            Text(profile.subtitle).font(.system(size:metrics.font(15,floor:10),design:.serif)).foregroundStyle(AdvancedTheme.secondary)
                                .lineLimit(1).minimumScaleFactor(0.64)
                        }.frame(maxWidth:.infinity,alignment:.leading)
                    }
                }
            }.frame(minHeight:max(38,metrics.x(editor ? 66:75))).contentShape(Rectangle())
                .accessibilityIdentifier("advanced-brush-profile-"+profile.id)
                .accessibilityAddTraits(chosen ? .isSelected:[])
            Button {
                engine.toggleAdvancedBrushFavorite(profile.id)
            } label:{
                Image(systemName:favourite ? "heart.fill":"heart").font(.system(size:metrics.font(22,floor:15)))
                    .foregroundStyle(AdvancedTheme.glyph).frame(width:max(25,metrics.x(35)),height:metrics.hit(42))
            }.accessibilityIdentifier("advanced-brush-favourite-"+profile.id)
                .accessibilityLabel(favourite ? "Remove \(profile.name) from favourites":"Favourite \(profile.name)")
        }.padding(.horizontal,max(4,metrics.x(7))).padding(.vertical,1)
            .modifier(AdvancedPlate(selected:chosen,radius:max(8,metrics.x(17)),subtle:true,glow:chosen))
    }

    private var libraryPreviewColumn: some View {
        VStack(spacing:metrics.gap) {
            AdvancedPanel(metrics:metrics,id:"advanced-library-preview",padding:11) {
                VStack(alignment:.leading,spacing:6) {
                    selectedBrushHeading
                    if let live { AdvancedBrushSample(profile:live,mode:"library",colour:"#F4ECDD",pixelWidth:660,pixelHeight:440)
                        .frame(maxWidth:.infinity,maxHeight:.infinity).accessibilityIdentifier("advanced-library-stroke-preview") }
                    else {Text("Choose a brush to preview its real stroke.").foregroundStyle(AdvancedTheme.secondary)}
                }.background(AdvancedPaper().allowsHitTesting(false))
            }
            AdvancedPanel(metrics:metrics,id:"advanced-brush-variations",padding:8) {
                VStack(alignment:.leading,spacing:3) {
                    Text("Quick Variations").font(.system(size:metrics.font(18),weight:.medium,design:.serif))
                    ScrollView(.horizontal,showsIndicators:false) {
                        HStack(spacing:5) {
                            if let live {
                                ForEach(0..<5,id:\.self){index in variationTile(live,index:index)}
                            }
                        }
                    }
                }
            }.frame(height:max(74,metrics.x(113)))
        }
    }

    private var selectedBrushHeading: some View {
        HStack(alignment:.top) {
            if let live {
                VStack(alignment:.leading,spacing:3) {
                    Text(live.name).font(.system(size:metrics.font(27,floor:17),weight:.semibold,design:.serif))
                    Text(live.subtitle).font(.system(size:metrics.font(17,floor:11),design:.serif)).foregroundStyle(AdvancedTheme.secondary)
                    if engine.document.advancedBrushState==nil {Text("Preview").font(.caption).foregroundStyle(AdvancedTheme.glyph)}
                }.lineLimit(1).minimumScaleFactor(0.65)
                Spacer(minLength:2)
                AdvancedIconButton(symbol:state.favorites.contains(live.id) ? "heart.fill":"heart",label:"Toggle selected favourite",
                                   id:"advanced-brush-preview-favourite",metrics:metrics){engine.toggleAdvancedBrushFavorite(live.id)}
                AdvancedIconButton(symbol:"ellipsis",label:"More brush actions",id:"advanced-brush-preview-more",metrics:metrics){overlay = .more}
            } else {Text("Brush Preview").font(.headline)}
        }
    }

    private func variationTile(_ brush:AdvancedBrushProfile,index:Int)->some View {
        var varied=brush
        let titles=["Current","Soft","Firm","Fine","Grain"]
        switch index {
        case 1: varied.settings.hardness=max(0,brush.settings.hardness*0.55);varied.settings.opacity=max(0.05,brush.settings.opacity*0.8)
        case 2: varied.settings.hardness=min(1,brush.settings.hardness+0.26)
        case 3: varied.settings.size=max(0.5,brush.settings.size*0.62);varied.settings.spacing=max(0.04,brush.settings.spacing*0.6)
        case 4: varied.settings.textureEnabled=true;varied.settings.grainStrength=min(1,max(0.5,brush.settings.grainStrength+0.25))
        default:break
        }
        let setting=varied.settings
        return Button { update(setting) } label:{
            VStack(spacing:2) {
                AdvancedBrushSample(profile:varied,mode:"stroke",colour:"#F4ECDD",pixelWidth:120,pixelHeight:46)
                Text(titles[index]).font(.system(size:metrics.font(12,floor:9),design:.serif)).lineLimit(1)
            }.padding(3).frame(width:max(53,metrics.x(90)),height:max(42,metrics.x(69)))
                .modifier(AdvancedPlate(selected:index==0,radius:8,subtle:true))
        }.accessibilityIdentifier("advanced-brush-variation-"+String(index)).accessibilityLabel("Apply "+titles[index]+" variation")
    }

    private var librarySettings: some View {
        AdvancedPanel(metrics:metrics,id:"advanced-library-settings",padding:10) {
            VStack(spacing:6) {
                HStack(spacing:3) {
                    ForEach(BrushLibraryTab.allCases,id:\.self){tab in
                        AdvancedChip(title:tab.title,symbol:tab.icon,metrics:metrics,selected:libraryTab==tab,
                                     id:"advanced-brush-settings-tab-"+tab.rawValue,minimum:42){libraryTab=tab}
                    }
                }
                ScrollView(.vertical,showsIndicators:true) {
                    VStack(alignment:.leading,spacing:metrics.gap) {
                        AdvancedTitle(title:libraryTab == .settings ? "Brush Settings":libraryTab.title,metrics:metrics){EmptyView()}
                        switch libraryTab {
                        case .settings:
                            coreBrushSettings(stacked:true)
                            AdvancedRule()
                            Text("Shape").font(.system(size:metrics.font(20),weight:.semibold,design:.serif))
                            tipChoices
                    bitmapSource(true)
                            valueSlider("Spacing",\.spacing,range:0.04...1,step:0.01,id:"spacing",stacked:true)
                            valueSlider("Hardness",\.hardness,id:"hardness",stacked:true)
                            valueSlider("Angle",\.angle,range:-180...180,step:1,id:"angle",scale:1,suffix:"°",stacked:true)
                        case .dynamics:dynamicsRows(stacked:true)
                        case .texture:textureRows(stacked:true)
                        }
                    }
                }
            }
        }
    }

    private var libraryFooter: some View {
        HStack(spacing:metrics.gap) {
            Button(action:onClose) {
                HStack(spacing:metrics.x(14)) {
                    Image(systemName:"arrow.left").font(.system(size:metrics.font(24,floor:15))).foregroundStyle(AdvancedTheme.glyph)
                    Text("Back to Drawing Studio").font(.system(size:metrics.font(19,floor:12),design:.serif)).lineLimit(1).minimumScaleFactor(0.6)
                }.frame(minHeight:metrics.hit(48))
            }.accessibilityIdentifier("advanced-brush-back")
            Spacer(minLength:3)
            HStack(spacing:4) {
                AdvancedChip(title:"Brush Library",symbol:"paintbrush.pointed",metrics:metrics,selected:true,id:"advanced-brush-nav-library"){onPageChange(.brushLibrary)}
                AdvancedChip(title:"Brush Editor",symbol:"slider.horizontal.3",metrics:metrics,id:"advanced-brush-nav-editor"){onPageChange(.brushEditor)}
                AdvancedChip(title:"Brush Sets",symbol:"square.3.layers.3d",metrics:metrics,id:"advanced-brush-nav-sets"){overlay = .collections}
                AdvancedChip(title:"Import / Export",symbol:"square.and.arrow.up",metrics:metrics,id:"advanced-brush-nav-transfer"){overlay = .transfer}
            }.frame(width:max(330,metrics.x(850))).padding(3).modifier(AdvancedPlate(radius:20,subtle:true))
            Spacer(minLength:3)
        }.padding(.horizontal,metrics.x(30)).frame(height:max(48,metrics.x(77)))
            .modifier(AdvancedPlate(radius:metrics.x(35),subtle:true))
            .padding(.horizontal,metrics.edge)
    }

    // Reference 02: 442 / 714 / 463 px panels with real independent scroll.
    private var editorPage: some View {
        VStack(spacing:metrics.gap) {
            AdvancedHeader(title:"Advanced Brush Editor",symbol:"paintbrush",metrics:metrics,onClose:onClose){
                editorHeaderActions
            }
            HStack(spacing:metrics.gap) {
                if layout.left{editorSidebar.frame(width:metrics.x(442))}
                editorMiddle.frame(maxWidth:.infinity)
                if layout.right{editorRight.frame(width:metrics.x(463))}
            }.padding(.horizontal,metrics.edge).frame(maxHeight:.infinity)
            if layout.bottom{editorFooter}
        }.padding(.bottom,metrics.edge)
    }

    private var editorHeaderActions: some View {
        HStack(spacing:metrics.gap) {
            AdvancedIconButton(symbol:"arrow.uturn.backward",label:"Undo brush edit",id:"advanced-brush-undo-edit",metrics:metrics,disabled:!engine.canUndoAdvancedBrushEdit){
                if !engine.undoAdvancedBrushEdit(){toast("No brush edit to undo")}
            }
            AdvancedIconButton(symbol:"arrow.uturn.forward",label:"Redo brush edit",id:"advanced-brush-redo-edit",metrics:metrics,disabled:!engine.canRedoAdvancedBrushEdit){
                if !engine.redoAdvancedBrushEdit(){toast("No brush edit to redo")}
            }
            AdvancedIconButton(symbol:"ellipsis",label:"Brush actions",id:"advanced-editor-more",metrics:metrics){overlay = .more}
            AdvancedChip(title:"Save Preset",symbol:"checkmark",metrics:metrics,selected:true,id:"advanced-editor-save-preset"){
                nameInput=selected?.name ?? "";overlay = .saveBrush
            }.frame(width:max(100,metrics.x(158)))
        }
    }

    private var editorSidebar: some View {
        AdvancedPanel(metrics:metrics,id:"advanced-editor-sidebar",padding:7) {
            VStack(spacing:4) {
                AdvancedTitle(title:"Brush Library",symbol:"square.3.layers.3d",metrics:metrics) {
                    AdvancedIconButton(symbol:"plus",label:"Create Brush",id:"advanced-editor-sidebar-create",metrics:metrics){newBrush()}
                }
                AdvancedRule()
                HStack(spacing:4) {
                    ScrollView(.vertical,showsIndicators:false) {
                        VStack(spacing:2) {
                            ForEach(categories,id:\.self){categoryRow($0,editor:true)}
                        }
                    }.frame(width:metrics.x(174))
                    Rectangle().fill(AdvancedTheme.border.opacity(0.55)).frame(width:0.6)
                    ScrollView(.vertical,showsIndicators:true) {
                        LazyVStack(spacing:4) {ForEach(visibleProfiles,id:\.id){brushCard($0,editor:true,compactCard:false)}}
                    }
                }
            }
        }
    }

    private var editorMiddle: some View {
        VStack(spacing:metrics.gap) {
            AdvancedPanel(metrics:metrics,id:"advanced-editor-main-preview",padding:10) {
                VStack(alignment:.leading,spacing:5) {
                    HStack {
                        VStack(alignment:.leading,spacing:1) {
                            Text("Edit Brush").font(.system(size:metrics.font(18),design:.serif)).foregroundStyle(AdvancedTheme.glyph)
                            Button {nameInput=selected?.name ?? "";overlay = .saveBrush} label:{
                                HStack(spacing:6) {
                                    Text(selected?.name ?? "Choose Brush").font(.system(size:metrics.font(30,floor:18),weight:.semibold,design:.serif)).lineLimit(1)
                                    Image(systemName:"pencil.line").foregroundStyle(AdvancedTheme.glyph)
                                }
                            }.accessibilityIdentifier("advanced-brush-rename")
                        }
                        Spacer(minLength:3)
                        Text(originName(selected?.origin ?? "built-in")).font(.system(size:metrics.font(16,floor:10),design:.serif))
                            .padding(6).modifier(AdvancedPlate(radius:13,subtle:true))
                        Text("Raster").font(.system(size:metrics.font(16,floor:10),design:.serif)).padding(6).modifier(AdvancedPlate(radius:13,subtle:true))
                    }
                    if let live {
                        AdvancedBrushSample(profile:live,mode:"stroke",colour:"#F8E7AE",pixelWidth:680,pixelHeight:245)
                            .frame(maxWidth:.infinity,maxHeight:.infinity).background(AdvancedPaper()).accessibilityIdentifier("advanced-editor-stroke-preview")
                    }
                }
            }.frame(height:max(132,metrics.x(302)))
            editorTabs
            AdvancedPanel(metrics:metrics,id:"advanced-editor-parameters",padding:10) {
                VStack(spacing:4) {
                    foldHeading(editorTab.title,symbol:nil,expanded:$centerExpanded,id:"advanced-editor-parameter-fold")
                    if centerExpanded {
                        AdvancedRule()
                        ScrollView(.vertical,showsIndicators:true) {
                            VStack(alignment:.leading,spacing:metrics.gap) { editorParameterRows }
                        }
                    }
                }
            }.frame(maxHeight:.infinity)
        }
    }

    private var editorTabs: some View {
        ScrollView(.horizontal,showsIndicators:false) {
            HStack(spacing:2) {
                ForEach(BrushEditorTab.allCases){tab in
                    Button{editorTab=tab;centerExpanded=true} label:{
                        VStack(spacing:3){
                            Image(systemName:tab.icon).font(.system(size:metrics.font(26,floor:17))).foregroundStyle(AdvancedTheme.glyph)
                            Text(tab.title).font(.system(size:metrics.font(15,floor:10),design:.serif)).lineLimit(1).minimumScaleFactor(0.65)
                        }.frame(width:max(45,metrics.x(72)),height:max(42,metrics.x(65)))
                            .background {
                                if editorTab==tab{Color.clear.modifier(AdvancedPlate(selected:true,radius:7,glow:true))}
                            }.contentShape(Rectangle())
                    }.accessibilityIdentifier("advanced-brush-editor-tab-"+tab.rawValue)
                        .accessibilityAddTraits(editorTab==tab ? .isSelected:[])
                    if tab != BrushEditorTab.allCases.last {
                        Rectangle().fill(AdvancedTheme.border.opacity(0.6)).frame(width:0.6,height:metrics.x(52))
                    }
                }
            }.padding(3)
        }.modifier(AdvancedPlate(radius:metrics.x(16),subtle:true)).accessibilityIdentifier("advanced-editor-tabs")
    }

    @ViewBuilder private var editorParameterRows: some View {
        switch editorTab {
        case .shape:
            shapeRows
        case .grain:
            valueSlider("Grain Strength",\.grainStrength,id:"grain-strength")
            valueSlider("Hardness",\.hardness,id:"grain-hardness")
            valueSlider("Roundness",\.roundness,range:0.05...1,id:"grain-roundness")
            textureRows(stacked:false)
        case .dynamics:dynamicsRows(stacked:false)
        case .pressure:pressureRows
        case .tilt:tiltRows
        case .spacing:
            valueSlider("Spacing",\.spacing,range:0.04...1,step:0.01,id:"editor-spacing")
            valueSlider("Scatter",\.scatter,id:"spacing-scatter")
            valueSlider("Jitter",\.jitter,id:"spacing-jitter")
        case .smoothing:
            valueSlider("Smoothing",\.smoothing,id:"editor-smoothing")
        case .opacity:
            valueSlider("Opacity",\.opacity,id:"editor-opacity")
            valueSlider("Flow",\.flow,id:"editor-flow")
            valueSlider("Pressure opacity",\.pressureOpacity,id:"editor-pressure-opacity")
            valueSlider("Speed opacity",\.speedOpacity,id:"editor-speed-opacity")
        case .texture:textureRows(stacked:false)
        }
    }

    private var shapeRows: some View {
        VStack(spacing:metrics.gap) {
            HStack {
                VStack(alignment:.leading,spacing:4) {
                    Text("Shape Source").font(.system(size:metrics.font(16),design:.serif))
                    AdvancedMenu(title:"",values:tipKinds,selected:draft.shape,label:{pretty($0)},onPick:{var s=draft;s.shape=$0;s.tipSource=nil;update(s)},metrics:metrics,id:"advanced-brush-shape-source")
                    tipChoices
                }.frame(maxWidth:.infinity)
                Rectangle().fill(AdvancedTheme.border.opacity(0.6)).frame(width:0.6,height:metrics.x(68))
                VStack {
                    AdvancedToggle(title:"Rotate with Stroke",value:boolBinding(\.rotateWithStroke),metrics:metrics,id:"advanced-brush-rotate-stroke")
                    HStack {
                        Text("Flip").font(.system(size:metrics.font(17),design:.serif))
                        Spacer()
                        AdvancedIconButton(symbol:"arrow.left.and.right",label:"Flip tip horizontally",id:"advanced-brush-flip-x",metrics:metrics,selected:draft.flipX){change(\.flipX,!draft.flipX)}
                        AdvancedIconButton(symbol:"arrow.up.and.down",label:"Flip tip vertically",id:"advanced-brush-flip-y",metrics:metrics,selected:draft.flipY){change(\.flipY,!draft.flipY)}
                    }
                }.frame(maxWidth:.infinity)
            }
            valueSlider("Size",\.size,range:0.5...512,step:0.5,id:"editor-size",scale:1,suffix:" px")
            valueSlider("Roundness",\.roundness,range:0.05...1,id:"editor-roundness")
            valueSlider("Hardness",\.hardness,id:"editor-hardness")
            valueSlider("Angle",\.angle,range:-180...180,step:1,id:"editor-angle",scale:1,suffix:"°")
        }
    }

    private var editorRight: some View {
        ScrollView(.vertical,showsIndicators:true) {
            VStack(spacing:metrics.gap) {
                AdvancedPanel(metrics:metrics,id:"advanced-editor-brush-preview",padding:10) {
                    VStack(spacing:5) {
                        foldHeading("Brush Preview",symbol:"eye",expanded:$previewExpanded,id:"advanced-editor-preview-fold")
                        if previewExpanded {
                            AdvancedRule()
                            HStack(spacing:2) {
                                ForEach(["stroke","pressure","tilt","speed"],id:\.self){mode in
                                    AdvancedChip(title:mode.capitalized,metrics:metrics,selected:previewMode==mode,id:"advanced-preview-mode-"+mode,minimum:36){previewMode=mode}
                                }
                            }
                            if let live{AdvancedBrushSample(profile:live,mode:previewMode,colour:"#F4E6AF",pixelWidth:430,pixelHeight:100)
                                .frame(height:max(45,metrics.x(80))).background(AdvancedPaper()).accessibilityIdentifier("advanced-editor-dynamics-preview")}
                        }
                    }
                }
                AdvancedPanel(metrics:metrics,id:"advanced-editor-properties",padding:10) {
                    VStack(spacing:5) {
                        foldHeading("Properties",symbol:"gearshape",expanded:$propertiesExpanded,id:"advanced-editor-properties-fold")
                        if propertiesExpanded {
                            AdvancedRule()
                            valueSlider("Spacing",\.spacing,range:0.04...1,step:0.01,id:"property-spacing")
                            valueSlider("Smoothing",\.smoothing,id:"property-smoothing")
                            valueSlider("Opacity",\.opacity,id:"property-opacity")
                            valueSlider("Flow",\.flow,id:"property-flow")
                            valueSlider("Scatter",\.scatter,id:"property-scatter")
                            valueSlider("Jitter",\.jitter,id:"property-jitter")
                        }
                    }
                }
                AdvancedPanel(metrics:metrics,id:"advanced-editor-texture-properties",padding:10) {
                    VStack(spacing:4) {
                        foldHeading("Advanced",symbol:"gearshape",expanded:$advancedExpanded,id:"advanced-editor-advanced-fold")
                        if advancedExpanded {AdvancedRule();textureRows(stacked:false)}
                    }
                }
            }
        }
    }

    private func foldHeading(_ title:String,symbol:String?,expanded:Binding<Bool>,id:String)->some View {
        Button {expanded.wrappedValue.toggle()} label:{
            HStack(spacing:7) {
                if let symbol{Image(systemName:symbol).foregroundStyle(AdvancedTheme.glyph).font(.system(size:metrics.font(22,floor:15)))}
                Text(title).font(.system(size:metrics.font(21,floor:14),weight:.semibold,design:.serif)).lineLimit(1)
                Spacer()
                Image(systemName:expanded.wrappedValue ? "chevron.up":"chevron.down").foregroundStyle(AdvancedTheme.glyph)
            }.frame(minHeight:metrics.hit(40)).contentShape(Rectangle())
        }.accessibilityIdentifier(id)
    }

    private var editorFooter: some View {
        HStack(spacing:metrics.gap) {
            AdvancedChip(title:"Brush Settings",symbol:"slider.horizontal.3",metrics:metrics,selected:true,id:"advanced-editor-settings"){centerExpanded=true}
                .frame(width:max(110,metrics.x(210)))
            AdvancedChip(title:"About Brush",symbol:"info.circle",metrics:metrics,id:"advanced-editor-about"){overlay = .about}
                .frame(width:max(96,metrics.x(182)))
            Spacer(minLength:6)
            AdvancedChip(title:"Reset to Default",symbol:"arrow.counterclockwise",metrics:metrics,id:"advanced-editor-reset"){
                if engine.resetAdvancedBrush(){toast("Selected brush settings reset")}else{toast("The brush settings could not be reset")}
            }.frame(width:max(120,metrics.x(206)))
            AdvancedChip(title:"Save as New Preset",symbol:"plus",metrics:metrics,selected:true,id:"advanced-editor-save-new"){
                nameInput="";overlay = .newBrush
            }.frame(width:max(140,metrics.x(240)))
        }.padding(.horizontal,max(8,metrics.x(17))).frame(height:max(48,metrics.x(75)))
            .modifier(AdvancedPlate(radius:metrics.x(32),subtle:true)).padding(.horizontal,metrics.edge)
    }

    // Every slider uses the engine's canonical draft. Editing never changes
    // a saved object; the brush engine snapshots the actual tip at draw time.
    private func valueSlider(_ title:String,_ field:WritableKeyPath<AdvancedBrushSettings,Double>,
                             range:ClosedRange<Double>=0...1,step:Double=0.01,id:String,
                             scale:Double=100,suffix:String="%",stacked:Bool=false)->some View {
        let binding=Binding(get:{draft[keyPath:field]},set:{value in change(field,value)})
        return AdvancedValueSlider(title:title,value:binding,bounds:range,step:step,metrics:metrics,
                                   id:"advanced-brush-"+id,displayScale:scale,suffix:suffix,stacked:stacked)
    }
    private func boolBinding(_ key:WritableKeyPath<AdvancedBrushSettings,Bool>)->Binding<Bool>{
        Binding(get:{draft[keyPath:key]},set:{change(key,$0)})
    }
    private func change<T>(_ key:WritableKeyPath<AdvancedBrushSettings,T>,_ value:T) {
        var settings=draft
        settings[keyPath:key]=value
        update(settings)
    }
    private func update(_ settings:AdvancedBrushSettings) {
        if !engine.updateAdvancedBrushSettings(settings){toast("That brush setting is outside the supported range")}
    }
    private func coreBrushSettings(stacked:Bool)->some View {
        VStack(spacing:metrics.gap) {
            valueSlider("Size",\.size,range:0.5...512,step:0.5,id:"size",scale:1,suffix:" px",stacked:stacked)
            valueSlider("Opacity",\.opacity,id:"opacity",stacked:stacked)
            valueSlider("Flow",\.flow,id:"flow",stacked:stacked)
            valueSlider("Smoothing",\.smoothing,id:"smoothing",stacked:stacked)
        }
    }
    private func dynamicsRows(stacked:Bool)->some View {
        VStack(alignment:.leading,spacing:metrics.gap) {
            valueSlider("Scatter",\.scatter,id:"dynamics-scatter",stacked:stacked)
            valueSlider("Jitter",\.jitter,id:"dynamics-jitter",stacked:stacked)
            valueSlider("Speed Size",\.speedSize,id:"speed-size",stacked:stacked)
            valueSlider("Speed Opacity",\.speedOpacity,id:"speed-opacity",stacked:stacked)
            valueSlider("Speed Curve",\.speedCurve,range:0.25...4,step:0.05,id:"speed-curve",scale:1,suffix:"×",stacked:stacked)
            pressureRows
            tiltRows
        }
    }
    private var pressureRows: some View {
        VStack(alignment:.leading,spacing:6) {
            Text("Pressure response curve").font(.system(size:metrics.font(19),weight:.semibold,design:.serif))
            PressureCurveView(values:draft.pressureCurve).frame(height:max(70,metrics.x(120)))
                .accessibilityIdentifier("advanced-brush-pressure-curve")
            ForEach(0..<4,id:\.self){index in pressurePointSlider(index)}
            valueSlider("Pressure Size",\.pressureSize,id:"pressure-size")
            valueSlider("Pressure Opacity",\.pressureOpacity,id:"pressure-opacity")
        }
    }
    private func pressurePointSlider(_ index:Int)->some View {
        let binding=Binding<Double>(get:{
            let values=draft.pressureCurve
            return values.indices.contains(index) ? values[index] : Double(index)/3
        },set:{next in
            var settings=draft,values=settings.pressureCurve
            guard values.count==4 else{return}
            let lower=index==0 ? 0:values[index-1],upper=index==3 ? 1:values[index+1]
            values[index]=min(upper,max(lower,next));settings.pressureCurve=values;update(settings)
        })
        return AdvancedValueSlider(title:"Point \(index+1)",value:binding,bounds:0...1,step:0.01,
                                   metrics:metrics,id:"advanced-brush-pressure-point-\(index)",displayScale:100)
    }
    private var tiltRows: some View {
        VStack(alignment:.leading,spacing:6) {
            valueSlider("Tilt Size",\.tiltSize,id:"tilt-size")
            valueSlider("Tilt Opacity",\.tiltOpacity,id:"tilt-opacity")
            valueSlider("Tilt Angle",\.tiltAngle,range:0...180,step:1,id:"tilt-angle",scale:1,suffix:"°")
        }
    }
    private var tipKinds:[String]{AdvancedBrushCatalog.shapes}
    private var textureKinds:[String]{AdvancedBrushCatalog.textures}
    private var textureBlends:[String]{AdvancedBrushCatalog.textureBlends}
    private var tipChoices:some View{
        ScrollView(.horizontal,showsIndicators:false){
            HStack(spacing:4){
                ForEach(tipKinds,id:\.self){kind in
                    Button{var s=draft;s.shape=kind;s.tipSource=nil;update(s)} label:{
                        tipPreview(kind).frame(width:max(23,metrics.x(32)),height:max(23,metrics.x(32)))
                            .frame(width:max(34,metrics.x(47)),height:max(34,metrics.x(47)))
                            .modifier(AdvancedPlate(selected:draft.shape==kind,radius:8,subtle:true))
                    }.accessibilityIdentifier("advanced-brush-tip-"+kind).accessibilityLabel(pretty(kind))
                        .accessibilityAddTraits(draft.shape==kind ? .isSelected:[])
                }
            }
        }
    }
    private func tipPreview(_ kind:String)->some View{
        var brush=state.selectedProfile
        brush.settings.shape=kind
        brush.settings.size=48
        return AdvancedBrushSample(profile:brush,mode:"tip",colour:"#F6EAD5",pixelWidth:76,pixelHeight:76)
    }
    private func textureRows(stacked:Bool)->some View {
        VStack(alignment:.leading,spacing:6) {
            bitmapSource(false)
            AdvancedToggle(title:"Texture Overlay",value:boolBinding(\.textureEnabled),metrics:metrics,id:"advanced-brush-texture-enabled")
            AdvancedMenu(title:"Texture",values:textureKinds,selected:draft.textureKind,label:{pretty($0)},onPick:{var s=draft;s.textureKind=$0;s.textureSource=nil;update(s)},metrics:metrics,id:"advanced-brush-texture-kind")
            valueSlider("Texture Scale",\.textureScale,range:0.2...4,step:0.02,id:"texture-scale",stacked:stacked)
            AdvancedMenu(title:"Texture Blend",values:textureBlends,selected:draft.textureBlend,label:{pretty($0)},onPick:{change(\.textureBlend,$0)},metrics:metrics,id:"advanced-brush-texture-blend")
            valueSlider("Grain Strength",\.grainStrength,id:"texture-grain",stacked:stacked)
        }
    }

    // Native, local brush file and collection transactions.
    private func overlayView(_ item:BrushOverlay)->some View {
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea().onTapGesture{overlay=nil}
            VStack(alignment:.leading,spacing:7) {
                HStack {
                    Text(item.title).font(.system(size:22,weight:.semibold,design:.serif))
                    Spacer()
                    AdvancedIconButton(symbol:"xmark",label:"Close",id:"advanced-brush-overlay-close",metrics:metrics){overlay=nil}
                }
                AdvancedRule()
                ScrollView { VStack(alignment:.leading,spacing:8){overlayContent(item)} }
            }.padding(15).frame(width:min(510,metrics.width*0.70),height:min(420,metrics.height*0.78))
                .modifier(AdvancedPlate(radius:21))
                .accessibilityIdentifier("advanced-brush-overlay-"+item.rawValue)
                .accessibilityAddTraits(.isModal)
        }
    }
    @ViewBuilder private func overlayContent(_ item:BrushOverlay)->some View {
        switch item {
        case .newBrush,.saveBrush:
            TextField("Preset name",text:$nameInput).textFieldStyle(.roundedBorder).foregroundStyle(AdvancedTheme.ink)
                .accessibilityIdentifier("advanced-brush-name")
            let asNew=item == .newBrush || selected?.origin != "custom"
            AdvancedChip(title:asNew ? "Save as New Brush":"Update Brush Preset",symbol:"checkmark",metrics:metrics,selected:true,id:"advanced-brush-save-confirm"){
                saveBrush(asNew:asNew)
            }
            if item == .saveBrush && !asNew{
                AdvancedChip(title:"Save a separate copy",symbol:"plus",metrics:metrics,id:"advanced-brush-save-copy"){saveBrush(asNew:true)}
            }
        case .collections:collectionContent
        case .transfer:transferContent
        case .about:
            if let selected{
                Text(selected.name).font(.title2)
                Text(selected.subtitle).foregroundStyle(AdvancedTheme.secondary)
                Text("Source: "+originName(selected.origin))
                Text("Brush family: "+selected.category)
                Text("This offline brush is rendered from its saved tip, pressure, flow, spacing and texture settings. Its stroke preview is generated by the real renderer, not a document illustration.").font(.caption)
            }
        case .filter:
            ForEach(BrushOriginFilter.allCases){filter in
                AdvancedChip(title:filter.title,metrics:metrics,selected:origin==filter,id:"advanced-brush-filter-"+filter.rawValue){origin=filter;overlay=nil}
            }
            AdvancedMenu(title:"Sort",values:BrushSort.allCases,selected:sort,label:{$0.title},onPick:{sort=$0},metrics:metrics,id:"advanced-brush-overlay-sort")
        case .more:
            AdvancedChip(title:"Use selected brush on canvas",symbol:"checkmark",metrics:metrics,id:"advanced-brush-use-selected"){if let selected{select(selected.id);overlay=nil;onClose()}}
            AdvancedChip(title:"Open Brush Editor",symbol:"slider.horizontal.3",metrics:metrics,id:"advanced-brush-more-editor"){overlay=nil;onPageChange(.brushEditor)}
            AdvancedChip(title:"Brush Library",symbol:"paintbrush",metrics:metrics,id:"advanced-brush-more-library"){overlay=nil;onPageChange(.brushLibrary)}
            AdvancedChip(title:"Save preset",symbol:"checkmark",metrics:metrics,id:"advanced-brush-more-save"){nameInput=selected?.name ?? "";overlay = .saveBrush}
            AdvancedChip(title:"Brush sets",symbol:"square.3.layers.3d",metrics:metrics,id:"advanced-brush-more-sets"){overlay = .collections}
            AdvancedChip(title:"Import / Export",symbol:"square.and.arrow.up",metrics:metrics,id:"advanced-brush-more-transfer"){overlay = .transfer}
            AdvancedChip(title:"Save drawing",symbol:"square.and.arrow.down",metrics:metrics,id:"advanced-brush-save-drawing"){overlay=nil;onSave()}
            if selected?.origin != "built-in" {
                AdvancedChip(title:"Delete selected custom brush",symbol:"trash",metrics:metrics,id:"advanced-brush-delete"){
                    overlay = .deleteBrush
                }
            }
        case .deleteBrush:
            Text("Remove the selected custom or imported brush from this drawing? Saved artwork keeps its original stroke settings.")
            AdvancedChip(title:"Remove brush",symbol:"trash",metrics:metrics,id:"advanced-brush-delete-confirm"){
                guard let selected else{return}
                if engine.deleteAdvancedBrush(selected.id){overlay=nil;toast("Brush removed; save drawing to keep changes")}
                else{toast("Brush could not be removed")}
            }
            AdvancedChip(title:"Cancel",metrics:metrics,id:"advanced-brush-delete-cancel"){overlay=nil}
        }
    }
    private var collectionContent: some View {
        VStack(alignment:.leading,spacing:7) {
            Text("Saved sets: \(state.collections.count)").font(.headline)
            if collectionFilter != nil {AdvancedChip(title:"Show all brushes",symbol:"xmark",metrics:metrics,id:"advanced-brush-set-clear"){collectionFilter=nil;overlay=nil}}
            ForEach(state.collections,id:\.id){set in
                HStack {
                    Button{collectionFilter=Set(set.brushIds);category="All Brushes";origin = .all;overlay=nil}label:{
                        Label(set.name+" · \(set.brushIds.count)",systemImage:"square.3.layers.3d")
                    }.accessibilityIdentifier("advanced-brush-set-"+set.id)
                    Spacer()
                    Button{exportPack(Set(set.brushIds))}label:{Image(systemName:"square.and.arrow.up").frame(width:42,height:42)}
                        .accessibilityIdentifier("advanced-brush-set-export-"+set.id)
                    Button{if engine.removeAdvancedBrushCollection(set.id){toast("Set removed")}else{toast("Set could not be removed")}}label:{
                        Image(systemName:"trash").frame(width:42,height:42)
                    }.accessibilityIdentifier("advanced-brush-set-delete-"+set.id)
                }
            }
            TextField("New set name",text:$setName).textFieldStyle(.roundedBorder).accessibilityIdentifier("advanced-brush-set-name")
            brushSelectionList
            AdvancedChip(title:"Create brush set",symbol:"plus",metrics:metrics,selected:!selectedIds.isEmpty,id:"advanced-brush-set-create"){
                if engine.createAdvancedBrushCollection(setName,brushIds:Array(selectedIds).sorted()){
                    setName="";selectedIds=[];toast("Brush set saved")
                }else{toast("Choose brushes and a valid set name")}
            }
        }
    }
    private var transferContent: some View {
        VStack(alignment:.leading,spacing:8) {
            Text("Import or export actual brush preset files. No account or network is required.").font(.caption).foregroundStyle(AdvancedTheme.secondary)
            AdvancedChip(title:"Import local brush pack",symbol:"square.and.arrow.down",metrics:metrics,id:"advanced-brush-pack-import"){beginImport()}
            brushSelectionList
            AdvancedChip(title:"Export selected brushes",symbol:"square.and.arrow.up",metrics:metrics,selected:!selectedIds.isEmpty,id:"advanced-brush-pack-export"){
                exportPack(selectedIds)
            }
            AdvancedChip(title:"Export active brush",symbol:"paintbrush.pointed",metrics:metrics,id:"advanced-brush-active-export"){
                if let selected{exportPack([selected.id])}
            }
        }
    }
    private var brushSelectionList:some View {
        VStack(alignment:.leading,spacing:4) {
            Text("\(selectedIds.count) selected").font(.caption)
            ForEach(profiles,id:\.id){brush in
                Button {
                    if !selectedIds.insert(brush.id).inserted{selectedIds.remove(brush.id)}
                }label:{
                    HStack {
                        Image(systemName:selectedIds.contains(brush.id) ? "checkmark.square.fill":"square")
                        Text(brush.name).lineLimit(1)
                        Spacer()
                    }.frame(minHeight:36)
                }.accessibilityIdentifier("advanced-brush-pack-select-"+brush.id)
            }
        }
    }
    private func select(_ id:String) {
        if !engine.selectAdvancedBrush(id){toast("This brush is no longer available")}
    }
    private func newBrush(){nameInput="";overlay = .newBrush}
    private func saveBrush(asNew:Bool) {
        let name=nameInput.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !name.isEmpty else{toast("Enter a brush name");return}
        if engine.saveAdvancedBrush(name,asNew:asNew){overlay=nil;toast("Preset added. Save drawing to keep it.");onPageChange(.brushEditor)}
        else{toast("The brush preset could not be saved")}
    }
    /// ImageIO downsamples + applies EXIF orientation before allocating the 96 px mask.
    /// The original user's photo and URL are never embedded in a brush or retained.
    private func bitmapSource(_ tip:Bool)->some View {
        let target=tip ? "tip":"texture",source=tip ? draft.tipSource : draft.textureSource,hasSource=source != nil
        return HStack {
            if let source,let image=Self.previewSource(source){
                Image(decorative:image,scale:1).resizable().interpolation(.none).aspectRatio(contentMode:.fit)
                    .frame(width:36,height:36).background(Color.black).clipShape(RoundedRectangle(cornerRadius:5))
                    .accessibilityLabel("Actual sampled "+target+" mask")
            }
            Menu {
                Button("Dark ink on light paper"){sourceImport=(tip,false);importing=true}
                Button("Use image transparency"){sourceImport=(tip,true);importing=true}
            } label: {Label(hasSource ? "Replace image":"Import image",systemImage:"photo.badge.plus")
                .font(.caption).frame(minHeight:38).padding(.horizontal,5).modifier(AdvancedPlate(radius:8))}
            .accessibilityIdentifier("advanced-brush-import-"+target)
            if hasSource {AdvancedIconButton(symbol:"arrow.counterclockwise",label:"Restore built-in "+target,id:"advanced-brush-reset-"+target,metrics:metrics){
                if tip {change(\.tipSource,nil)} else {change(\.textureSource,nil)}
            }}
        }
    }
    private static func previewSource(_ sample:AdvancedBrushSource)->CGImage? {
        guard let provider=CGDataProvider(data:sample.coverageBytes as CFData) else{return nil}
        return CGImage(width:sample.width,height:sample.height,bitsPerComponent:8,bitsPerPixel:8,
                       bytesPerRow:sample.width,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.none.rawValue),
                       provider:provider,decode:nil,shouldInterpolate:false,intent:.defaultIntent)
    }
    private func finishImport(_ result:Result<[URL],Error>) {
        guard let purpose=sourceImport else{importPack(result);return};sourceImport=nil
        guard case .success(let urls)=result,let url=urls.first else{return}
        let doc=engine.document.id,brush=state.selectedProfile.id;busy=true
        Task {@MainActor in defer{busy=false};do {
            let source=try await Task.detached(priority:.userInitiated){try Self.brushSource(url,alpha:purpose.alpha)}.value
            guard engine.document.id==doc,state.selectedProfile.id==brush else{toast("Active drawing or brush changed; import again.");return}
            var settings=draft
            if purpose.tip {settings.tipSource=source}
            else {settings.textureSource=source;settings.textureEnabled=true;if settings.grainStrength==0{settings.grainStrength=0.65}}
            guard engine.updateAdvancedBrushSettings(settings) else{toast("Brush source could not be applied.");return}
            toast("Image source applied. Save this brush as a preset to reuse it.")
        } catch{toast(error.localizedDescription)}}
    }
    nonisolated private static func brushSource(_ url:URL,alpha:Bool)throws->AdvancedBrushSource {
        let scoped=url.startAccessingSecurityScopedResource();defer{if scoped{url.stopAccessingSecurityScopedResource()}}
        let fd=try FileHandle(forReadingFrom:url);defer{try? fd.close()};let limit=20*1024*1024
        var data=Data()
        while data.count<=limit,let bytes=try fd.read(upToCount:min(65536,limit+1-data.count)),!bytes.isEmpty {data.append(bytes)}
        guard (1...limit).contains(data.count) else{throw CocoaError(.fileReadTooLarge)}
        guard let source=CGImageSourceCreateWithData(data as CFData,[kCGImageSourceShouldCache:false] as CFDictionary),
              let image=CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:96,kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceShouldCacheImmediately:true] as CFDictionary)
        else{throw CocoaError(.fileReadCorruptFile)}
        let w=image.width,h=image.height;guard (1...96).contains(w),(1...96).contains(h) else{throw CocoaError(.fileReadCorruptFile)}
        var rgba=[UInt8](repeating:0,count:w*h*4)
        let ok=rgba.withUnsafeMutableBytes { raw -> Bool in
            guard let space=CGColorSpace(name:CGColorSpace.sRGB),let context=CGContext(data:raw.baseAddress,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:space,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else{return false}
            context.draw(image,in:CGRect(x:0,y:0,width:w,height:h));return true
        }
        guard ok else{throw CocoaError(.fileReadCorruptFile)}
        var pixels=[UInt32]();pixels.reserveCapacity(w*h)
        for i in stride(from:0,to:rgba.count,by:4) {
            let a=UInt32(rgba[i+3])
            func channel(_ index:Int)->UInt32 {a==0 ? 0 : min(255,(UInt32(rgba[i+index])*255+a/2)/a)}
            pixels.append((a<<24) | (channel(0)<<16) | (channel(1)<<8) | channel(2))
        }
        return try AdvancedBrushSource.fromPixels(pixels,width:w,height:h,useAlpha:alpha)
    }

    private func beginImport(){sourceImport=nil;overlay=nil;importing=true}
    private func importPack(_ result:Result<[URL],Error>) {
        guard case .success(let urls)=result,let url=urls.first else{return}
        let documentId=engine.document.id
        busy=true
        Task{@MainActor in
            defer{busy=false}
            do{
                let bytes=try await Task.detached(priority:.userInitiated){
                    let accessed=url.startAccessingSecurityScopedResource()
                    defer{if accessed{url.stopAccessingSecurityScopedResource()}}
                    let attrs=try url.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey])
                    guard attrs.isRegularFile==true,let size=attrs.fileSize,size>0,size<=2*1024*1024 else{throw CocoaError(.fileReadTooLarge)}
                    let data=try Data(contentsOf:url)
                    guard data.count<=2*1024*1024 else{throw CocoaError(.fileReadTooLarge)}
                    return data
                }.value
                guard engine.document.id==documentId else{toast("The drawing changed before import completed");return}
                if engine.importAdvancedBrushes(bytes){origin = .imported;category="All Brushes";collectionFilter=nil;toast("Brush pack imported. Save drawing to keep it.")}
                else{toast("This brush pack is unsupported or invalid")}
            }catch{toast("Choose a valid local brush pack under 2 MB")}
        }
    }
    private func exportPack(_ ids:Set<String>){
        guard !ids.isEmpty else{toast("Select at least one brush");return}
        do{
            let bytes=try engine.exportAdvancedBrushes(Array(ids).sorted())
            exportFile=AdvancedDataFile(bytes);exportName="Drawing Brushes.json";overlay=nil;exporting=true
        }catch{toast("The brush file could not be created")}
    }
    private func originName(_ origin:String)->String{origin=="built-in" ? "Built-in":origin.capitalized}
    private func pretty(_ value:String)->String{value.replacingOccurrences(of:"-",with:" ").capitalized}
    private func slug(_ value:String)->String{value.lowercased().replacingOccurrences(of:" & ",with:"-").replacingOccurrences(of:" ",with:"-")}
    private func toast(_ text:String){
        message=text
        Task{@MainActor in try? await Task.sleep(nanoseconds:2_500_000_000);if message==text{message=""}}
    }
}

private struct AdvancedPaper: View {
    var body:some View{
        ZStack{
            AdvancedTheme.paper
            Image("drawing_canvas_paper").resizable().scaledToFill().opacity(0.34)
        }.clipped().clipShape(RoundedRectangle(cornerRadius:9))
            .overlay(RoundedRectangle(cornerRadius:9).strokeBorder(AdvancedTheme.border.opacity(0.68),lineWidth:0.6))
            .accessibilityHidden(true)
    }
}

// Actual matching stroke renderer. Small thumbnails are bounded; view-task
// cancellation prevents stale previews replacing a newer selection.
private struct AdvancedBrushSample: View {
    let profile: AdvancedBrushProfile
    let mode: String
    let colour: String
    let pixelWidth: Int
    let pixelHeight: Int
    @State private var preview: UIImage?
    private static let cache = NSCache<NSString,UIImage>()
    private var key: String {
        let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys]
        let bytes=try? encoder.encode(profile.settings)
        return profile.id+"|"+(bytes?.base64EncodedString() ?? "")+"|"+mode+"|"+colour+"|\(pixelWidth)x\(pixelHeight)"
    }
    var body: some View {
        Group {
            if let preview { Image(uiImage:preview).resizable().scaledToFit().accessibilityHidden(true) }
            else { Color.clear.accessibilityHidden(true) }
        }.task(id:key) {
            let cacheKey=key as NSString,source=profile,previewMode=mode,previewColour=colour,w=pixelWidth,h=pixelHeight
            if let found=Self.cache.object(forKey:cacheKey){preview=found;return}
            preview=nil
            let bytes=await Task.detached(priority:.utility){
                DrawingStudioRenderer.advancedBrushPreview(profile:source,width:w,height:h,mode:previewMode,color:previewColour)?.pngData()
            }.value
            guard !Task.isCancelled else{return}
            if let bytes,let image=UIImage(data:bytes){
                Self.cache.countLimit=160;Self.cache.totalCostLimit=32*1024*1024
                Self.cache.setObject(image,forKey:cacheKey,cost:bytes.count)
                preview=image
            }else{preview=nil}
        }
    }
}
private struct PressureCurveView:View{
    let values:[Double]
    var body:some View{
        Canvas{ctx,size in
            let rect=CGRect(origin:.zero,size:size).insetBy(dx:7,dy:7)
            var guides=Path()
            for n in 0...4{
                let t=CGFloat(n)/4
                guides.move(to:CGPoint(x:rect.minX+t*rect.width,y:rect.minY));guides.addLine(to:CGPoint(x:rect.minX+t*rect.width,y:rect.maxY))
                guides.move(to:CGPoint(x:rect.minX,y:rect.minY+t*rect.height));guides.addLine(to:CGPoint(x:rect.maxX,y:rect.minY+t*rect.height))
            }
            ctx.stroke(guides,with:.color(AdvancedTheme.border.opacity(0.38)),lineWidth:0.5)
            var path=Path()
            for (i,v) in values.enumerated(){
                let p=CGPoint(x:rect.minX+CGFloat(i)/CGFloat(max(1,values.count-1))*rect.width,y:rect.maxY-CGFloat(v)*rect.height)
                if i==0{path.move(to:p)}else{path.addLine(to:p)}
                ctx.fill(Path(ellipseIn:CGRect(x:p.x-4,y:p.y-4,width:8,height:8)),with:.color(AdvancedTheme.glyph))
            }
            ctx.stroke(path,with:.color(AdvancedTheme.olive),lineWidth:2.3)
        }.modifier(AdvancedPlate(radius:7,subtle:true))
    }
}

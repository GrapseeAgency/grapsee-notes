import SwiftUI
import UIKit
import UniformTypeIdentifiers

// Decorative material only. The native controls below own every action and hit target.
private struct EditorChrome: View {
    enum Tile { case format, tools, actions, draft, save, circle
        var rect:CGRect {
            switch self {
            case .format:return CGRect(x:0,y:0,width:880,height:94)
            case .tools:return CGRect(x:0,y:110,width:892,height:130)
            case .actions:return CGRect(x:0,y:256,width:872,height:122)
            case .draft:return CGRect(x:0,y:394,width:280,height:90)
            case .save:return CGRect(x:300,y:394,width:265,height:94)
            case .circle:return CGRect(x:580,y:394,width:84,height:84)
            }
        }
    }
    let prefix:String
    let tile:Tile
    var body:some View {
        Canvas {context,size in
            let rect=tile.rect
            guard size.width>0,size.height>0 else{return}
            let art=context.resolve(Image(prefix+"editor_chrome"))
            let sy=size.height/rect.height
            let edge=min(rect.width/2,rect.height/2)
            let destEdge=min(size.width/2,size.height/2)
            let src:[CGFloat]=[rect.minX,rect.minX+edge,rect.maxX-edge,rect.maxX]
            let dst:[CGFloat]=[0,destEdge,size.width-destEdge,size.width]
            for i in 0..<3 {
                let sw=src[i+1]-src[i], dw=dst[i+1]-dst[i]
                guard sw>0,dw>0 else{continue}
                let sx=dw/sw
                var layer=context
                layer.clip(to:Path(CGRect(x:dst[i],y:0,width:dw,height:size.height)))
                layer.draw(art,in:CGRect(x:dst[i]-src[i]*sx,y:-rect.minY*sy,width:930*sx,height:540*sy))
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

// UIKit exposes real UTF-16 selection ranges to the durable editor session.
// Programmatic formatting updates the same text and selection without resetting
// the insertion point. No on-screen preview substitutes for the editable text.
private struct EditorTextSurface:UIViewRepresentable {
    @Binding var text:String
    @Binding var selection:NSRange
    let font:UIFont
    let ink:UIColor
    let identifier:String
    var scrollable:Bool=true
    var struck:Bool=false
    var onBegin:()->Void={}
    var onEnd:()->Void={}
    final class Coordinator:NSObject,UITextViewDelegate {
        var owner:EditorTextSurface
        var applying=false
        var wasStruck=false
        init(_ owner:EditorTextSurface){self.owner=owner}
        func textViewDidChange(_ view:UITextView) {
            guard !applying else{return}
            owner.text=view.text ?? ""
            owner.selection=view.selectedRange
        }
        func textViewDidChangeSelection(_ view:UITextView) {
            guard !applying,view.isFirstResponder else{return}
            owner.selection=view.selectedRange
        }
        func textViewDidBeginEditing(_ view:UITextView){owner.onBegin();owner.selection=view.selectedRange}
        func textViewDidEndEditing(_ view:UITextView){owner.selection=view.selectedRange;owner.onEnd()}
    }
    func makeCoordinator()->Coordinator{Coordinator(self)}
    func makeUIView(context:Context)->UITextView {
        let view=UITextView()
        view.delegate=context.coordinator
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding=0
        view.adjustsFontForContentSizeCategory=true
        view.keyboardDismissMode = .interactive
        view.setContentCompressionResistancePriority(.defaultLow,for:.horizontal)
        view.accessibilityLabel=identifier=="note-body" ? "Note body" : identifier=="checklist-intro" ? "Checklist introduction":"Checklist task"
        view.accessibilityIdentifier=identifier
        view.isScrollEnabled=scrollable
        view.font=font;view.textColor=ink;view.tintColor=ink
        return view
    }
    func updateUIView(_ view:UITextView,context:Context) {
        let c=context.coordinator,cursor=selection
        c.owner=self;c.applying=true
        defer{c.applying=false}
        view.font=font;view.textColor=ink;view.tintColor=ink;view.isScrollEnabled=scrollable
        if view.text != text || c.wasStruck != struck {
            c.wasStruck=struck
            if struck {
                view.attributedText=NSAttributedString(string:text,attributes:[
                    .font:font,.foregroundColor:ink,.strikethroughStyle:NSUnderlineStyle.single.rawValue
                ])
            } else {view.text=text}
        }
        let count=(text as NSString).length
        let loc=min(max(0,cursor.location),count)
        let range=NSRange(location:loc,length:min(max(0,cursor.length),count-loc))
        if view.selectedRange != range {view.selectedRange=range}
    }
    func sizeThatFits(_ proposal:ProposedViewSize,uiView: UITextView,context:Context)->CGSize? {
        guard !scrollable,let width=proposal.width,width>0 else{return nil}
        let fit=uiView.sizeThatFits(CGSize(width:width,height:.greatestFiniteMagnitude))
        return CGSize(width:width,height:max(font.lineHeight,fit.height))
    }
}

struct ReferenceNoteEditor: View {
    @Binding var draft:EditorDraft
    let folders:[NoteFolder]
    let tags:[NoteTag]
    let onSave:()->Void
    let onSaveDraft:()->Void
    let onCancel:()->Void
    let onDelete:()->Void
    let onAttach:()->Void
    let onImage:()->Void
    let onScan:()->Void
    let onVoice:()->Void
    let recording:Bool
    let onRemoveAttachment:(String)->Void
    let onViewAttachment:(NoteAttachment)->Void
    let onUndo:()->Void
    let onRedo:()->Void
    let canUndo:Bool
    let canRedo:Bool
    let onFormat:(EditorFormat)->Void
    let onAddTask:(String)->Void
    let onToggleTask:(Int)->Void
    let onEditTask:(Int,String)->Void
    let onDeleteTask:(Int)->Void
    let onMoveTask:(Int,Int)->Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var dynamicType
    @ScaledMetric(relativeTo:.body) private var typeScale:CGFloat=1
    @State private var sheet:Sheet?
    @State private var draftTask=""
    @State private var pendingAttachment:String?
    @State private var pendingTask:Int?
    @State private var confirmDeleteAttachment=false
    @State private var confirmDeleteTask=false
    @State private var focusedBody=false
    @State private var introLocalSelection=NSRange(location:0,length:0)
    @State private var unsupportedSelection=false
    @FocusState private var titleFocused:Bool
    @FocusState private var taskFocused:Bool
    private enum Sheet:String,Identifiable {case tags,artwork
        var id:String{rawValue}
    }
    private var checklist:Bool{draft.kind == .checklist}
    private var dark:Bool{scheme == .dark}
    private var prefix:String{dark ? "dark_":"light_"}
    private func rgb(_ v:Int)->Color{Color(red:Double((v>>16)&255)/255,green:Double((v>>8)&255)/255,blue:Double(v&255)/255)}
    private var ink:Color {dark ? rgb(0xf6e7cd):rgb(0x2b1d11)}
    private var tertiary:Color {dark ? rgb(0xb3a68e):rgb(0x71644e)}
    private var gold:Color {dark ? rgb(0xe4c47c):rgb(0x96732e)}
    private var surface:Color {dark ? rgb(0x25231f):rgb(0xfdf1dd)}
    private var backdrop:Color {checklist ? (dark ? rgb(0x111111):rgb(0xfbf5ed)) : (dark ? rgb(0x121b17):rgb(0xf9eed9))}
    private var valid:Bool {draft.validContent && !recording}
    private var folderName:String{folders.first{$0.id==draft.folderId}?.name ?? "Inbox"}
    private var date:String{draft.updatedAt.formatted(date:.abbreviated,time:.shortened)}
    private var scaleText:CGFloat{min(2.3,max(0.85,typeScale))}
    private func f(_ value:CGFloat,_ u:CGFloat,bold:Bool=false)->Font {
        .custom(bold ? "Georgia-Bold":"Georgia",fixedSize:max(12,value*u)*scaleText)
    }
    private func nativeFont(_ value:CGFloat,_ u:CGFloat)->UIFont {
        UIFont(name:"Georgia",size:max(14,value*u)*scaleText) ?? .systemFont(ofSize:max(14,value*u)*scaleText)
    }
    private func txt(_ text:String,_ size:CGFloat,_ u:CGFloat,bold:Bool=false)->Text {
        Text(text).font(f(size,u,bold:bold))
    }
    private func icon(_ name:String,_ u:CGFloat,_ size:CGFloat=37)->some View{
        Image(systemName:name).font(.system(size:max(15,size*u),weight:.regular))
    }
    private func plate(_ tile:EditorChrome.Tile,_ selected:Bool=false)->some View{
        Group {
            if checklist {
                Capsule().fill(selected ? rgb(dark ? 0x51492a:0x747a39):surface.opacity(dark ? 0.57 : 0.65))
                    .overlay(Capsule().stroke(gold.opacity(selected ? 0.85:0.3),lineWidth:0.8))
            } else {
                EditorChrome(prefix:prefix,tile:tile)
            }
        }
    }
    private func circle(_ name:String,_ u:CGFloat,_ label:String,id:String,action:@escaping()->Void)->some View{
        Button(action:action){
            icon(name,u,34).frame(width:78*u,height:78*u)
                .background(plate(.circle))
                .frame(minWidth:34,minHeight:34).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(label).accessibilityIdentifier(id)
    }
    var body:some View {
        GeometryReader {g in
            let u=min(g.size.width,560)/934
            ZStack {
                backdrop.ignoresSafeArea()
                if !checklist {editorScene}
                VStack(spacing:0) {
                    ScrollView {
                        VStack(alignment:.leading,spacing:21*u) {
                            if checklist {checklistHeader(u)} else {noteHeader(u)}
                            titleField(u)
                            if checklist {checklistMetadata(u);checklistContent(u)}
                            else {
                                noteMetadata(u)
                                divider(u)
                                formatRail(u)
                                noteWriting(u,max(170,g.size.height-660*u))
                            }
                            attachmentList(u)
                        }.padding(.horizontal,checklist ? 53*u:61*u).padding(.top,10*u)
                            .padding(.bottom,22*u)
                            .frame(maxWidth:560)
                    }.scrollDismissesKeyboard(.interactively).scrollIndicators(.hidden)
                    if checklist {
                        checklistRail(u).padding(.horizontal,31*u).padding(.bottom,14*u)
                    } else {
                        mediaRail(u).padding(.horizontal,27*u).padding(.bottom,16*u)
                        actionRail(u).padding(.horizontal,39*u).padding(.bottom,12*u)
                    }
                }.foregroundStyle(ink)
            }
        }
        .sheet(item:$sheet) {item in if item == .tags {tagSheet} else {artworkSheet}}
        .overlay {
            if confirmDeleteAttachment {
                NotesDecisionCard(title:"Remove attachment?",message:"Only the copy attached to this draft is removed.",confirm:"Remove",cancel:"Cancel",destructive:true,action:{
                    if let id=pendingAttachment{onRemoveAttachment(id)};pendingAttachment=nil;confirmDeleteAttachment=false
                },dismiss:{pendingAttachment=nil;confirmDeleteAttachment=false})
            } else if confirmDeleteTask {
                NotesDecisionCard(title:"Delete task?",message:"This removes the task from this draft.",confirm:"Delete",cancel:"Cancel",destructive:true,action:{
                    if let id=pendingTask{onDeleteTask(id)};pendingTask=nil;confirmDeleteTask=false
                },dismiss:{pendingTask=nil;confirmDeleteTask=false})
            }
        }
        .toolbar {
            ToolbarItemGroup(placement:.keyboard) {
                Spacer()
                Button("Done"){endEditing()}.accessibilityIdentifier("editor-keyboard-done")
            }
        }
    }
    private var editorScene:some View {
        Canvas {context,size in
            guard size.width>0,size.height>0 else{return}
            let art=context.resolve(Image(prefix+"editor_scene"))
            let fit=min(size.width/934,size.height/1684)
            let deskStart:CGFloat=dark ? 1028:1090
            let src:[CGFloat]=[0,350,deskStart,1345,1684]
            // Keep leaves and desk contiguous at any mobile ratio. Only the
            // uninterrupted blank writing surface receives surplus height.
            let dst:[CGFloat]=[0,350*fit,max(350*fit,size.height-(1684-deskStart)*fit),size.height-339*fit,size.height]
            for i in 0..<4 {
                let h=dst[i+1]-dst[i]
                guard h>0 else{continue}
                var layer=context
                layer.clip(to:Path(CGRect(x:0,y:dst[i],width:size.width,height:h)),style:FillStyle(antialiased:false))
                let sy=h/(src[i+1]-src[i])
                layer.draw(art,in:CGRect(x:0,y:dst[i]-src[i]*sy,width:size.width,height:1684*sy))
            }
        }.ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }
    private func endEditing() {
        titleFocused=false;taskFocused=false
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),to:nil,from:nil,for:nil)
    }
    private func noteHeader(_ u:CGFloat)->some View {
        HStack(spacing:14*u) {
            circle("arrow.left",u,"Back",id:"editor-cancel"){endEditing();onCancel()}
            Image(prefix+"leaf").resizable().scaledToFit().frame(width:60*u,height:75*u).accessibilityHidden(true)
            txt("Grapsee Notes",32,u,bold:true).lineLimit(1).minimumScaleFactor(0.62)
            Spacer(minLength:0)
            circle("tag",u,"Manage tags",id:"editor-tags"){endEditing();sheet = .tags}
            circle(draft.favorite ? "star.fill":"star",u,draft.favorite ? "Remove favorite":"Favorite",id:"editor-favorite"){draft.favorite.toggle()}
                .foregroundColor(draft.favorite ? gold:ink).accessibilityAddTraits(draft.favorite ? .isSelected:[])
            moreMenu(u)
        }.padding(.horizontal,-16*u)
    }
    private func checklistHeader(_ u:CGFloat)->some View {
        HStack(spacing:17*u) {
            circle("arrow.left",u,"Back",id:"editor-cancel"){endEditing();onCancel()}
            if dark {Rectangle().fill(gold).frame(width:1,height:42*u)}
            else {icon("checkmark.square",u,47).foregroundColor(gold)}
            txt("Checklist",36,u,bold:true).lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength:0)
            if dark {saveButton(u,compact:true);moreMenu(u)}
            else {moreMenu(u);saveButton(u,compact:true)}
        }.padding(.horizontal,-20*u)
    }
    private func moreMenu(_ u:CGFloat)->some View {
        Menu {
            Button {endEditing();onSaveDraft()} label:{Label("Save Draft",systemImage:"doc")}.disabled(recording)
            Button {draft.pinned.toggle()} label:{Label(draft.pinned ? "Unpin":"Pin",systemImage:draft.pinned ? "pin.slash":"pin")}
            if checklist {Button {draft.favorite.toggle()} label:{Label(draft.favorite ? "Remove favorite":"Favorite",systemImage:"star")}}
            Button {endEditing();sheet = .tags} label:{Label("Tags",systemImage:"tag")}
            Menu("Folder") {folderChoices}
            Button {endEditing();sheet = .artwork} label:{Label("Note artwork",systemImage:"photo")}
            if checklist && dark {Button {endEditing();onImage()} label:{Label("Add image",systemImage:"photo")}}
            Button {endEditing();draft.kind=checklist ? .note:.checklist} label:{Label(checklist ? "Edit as note":"Edit as checklist",systemImage:"checklist")}
            if draft.original != nil {
                Button(role:.destructive){endEditing();onDelete()}label:{Label("Delete note",systemImage:"trash")}
            }
        } label:{icon("ellipsis",u,35).frame(width:78*u,height:78*u).background(plate(.circle)).contentShape(Rectangle())}
        .buttonStyle(.plain).accessibilityLabel("More options").accessibilityIdentifier("editor-more")
    }
    private func titleField(_ u:CGFloat)->some View {
        TextField(checklist ? "Untitled Checklist":"Untitled Note",text:$draft.title)
            .font(f(checklist ? 55:60,u,bold:true)).foregroundStyle(ink)
            .lineLimit(1).minimumScaleFactor(0.55).focused($titleFocused)
            .accessibilityLabel("Note title").accessibilityIdentifier("note-title")
            .padding(.top,29*u).padding(.horizontal,checklist ? 0:20*u)
    }
    private var folderChoices:some View {
        Group {
            Button {draft.folderId=nil} label:{Label("Inbox",systemImage:draft.folderId==nil ? "checkmark":"tray")}
            ForEach(folders){folder in
                Button {draft.folderId=folder.id} label:{Label(folder.name,systemImage:draft.folderId==folder.id ? "checkmark":"folder")}
                    .accessibilityIdentifier("editor-folder-"+folder.id)
            }
        }
    }
    private func folderMenu(_ u:CGFloat,compact:Bool=false)->some View {
        Menu {folderChoices} label:{
            HStack(spacing:9*u){icon("folder",u,31);txt(folderName,25,u).lineLimit(1);icon("chevron.down",u,20)}
                .padding(.horizontal,compact ? 14*u:0).padding(.vertical,compact ? 9*u:0)
                .background {if compact{Capsule().fill(surface.opacity(0.6)).overlay(Capsule().stroke(gold.opacity(0.2),lineWidth:0.8))}}
        }.buttonStyle(.plain).accessibilityLabel("Folder, "+folderName).accessibilityIdentifier("editor-folder")
    }
    private func dateBadge(_ u:CGFloat,compact:Bool=false)->some View {
        HStack(spacing:13*u){icon("calendar",u,32);txt(date,24,u).lineLimit(1).minimumScaleFactor(0.7)}
            .padding(.horizontal,compact ? 14*u:0).padding(.vertical,compact ? 9*u:0)
            .background {if compact{Capsule().fill(surface.opacity(0.6)).overlay(Capsule().stroke(gold.opacity(0.2),lineWidth:0.8))}}
            .accessibilityLabel("Updated "+date)
    }
    private func noteMetadata(_ u:CGFloat)->some View {
        HStack(spacing:37*u) {
            dateBadge(u)
            Rectangle().fill(gold.opacity(0.8)).frame(width:1,height:34*u)
            folderMenu(u)
            Spacer(minLength:0)
        }.padding(.horizontal,20*u)
    }
    private func checklistMetadata(_ u:CGFloat)->some View {
        let assigned=tags.filter{draft.tags.contains($0.id)}
        return ScrollView(.horizontal,showsIndicators:false) {
            HStack(spacing:23*u) {
                if !dark || draft.folderId != nil {folderMenu(u,compact:true)}
                dateBadge(u,compact:!dark || draft.folderId != nil || !assigned.isEmpty)
                ForEach(assigned){tag in
                    Button {sheet = .tags} label:{HStack(spacing:8*u){icon("tag",u,27);txt(tag.name,24,u)}.padding(.horizontal,14*u).padding(.vertical,9*u).background(Capsule().fill(surface.opacity(0.6)).overlay(Capsule().stroke(gold.opacity(0.2),lineWidth:0.8)))}
                        .buttonStyle(.plain).accessibilityIdentifier("editor-tag-"+tag.id)
                }
            }
        }
    }
    private func divider(_ u:CGFloat)->some View {
        HStack(spacing:16*u){
            Rectangle().fill(gold).frame(height:max(0.6,2*u))
            Image(prefix+"editor_leaf_divider").resizable().scaledToFit().frame(width:40*u,height:34*u).accessibilityHidden(true)
            Rectangle().fill(LinearGradient(colors:[gold,gold.opacity(0.2)],startPoint:.leading,endPoint:.trailing)).frame(height:max(0.6,2*u))
        }.padding(.vertical,6*u)
    }
    @ViewBuilder private func styledLetter(_ letter:String,_ u:CGFloat)->some View {
        if letter=="I" {txt(letter,39,u).italic()}
        else if letter=="U" {txt(letter,39,u).underline()}
        else if letter=="S" {txt(letter,39,u).strikethrough()}
        else {txt(letter,39,u,bold:letter=="B")}
    }
    private func formatButton(_ name:String,_ format:EditorFormat,_ label:String,_ u:CGFloat,letter:String?=nil)->some View {
        Button {applyFormatting(format)} label:{
            Group {
                if let letter=letter {styledLetter(letter,u)}
                else {icon(name,u,35)}
            }.frame(maxWidth:.infinity).frame(height:66*u).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(checklist && unsupportedSelection).accessibilityLabel(label).accessibilityIdentifier("format-"+label.lowercased().replacingOccurrences(of:" ",with:"-"))
    }
    private func typeMenu(_ u:CGFloat)->some View {
        Menu {
            Button("Heading"){applyFormatting(.heading)}
            Button("Align left"){applyFormatting(.alignLeft)}
            Button("Align center"){applyFormatting(.alignCenter)}
            Button("Align right"){applyFormatting(.alignRight)}
            Button("Link"){applyFormatting(.link)}
        } label:{HStack(spacing:6*u){txt("Tt",35,u,bold:true);icon("chevron.down",u,23)}.frame(maxWidth:.infinity).frame(height:66*u)}
        .buttonStyle(.plain).disabled(checklist && unsupportedSelection).accessibilityIdentifier("format-text-style").accessibilityLabel("Text style")
    }
    private func separator(_ u:CGFloat,_ height:CGFloat=46)->some View {
        Rectangle().fill(gold.opacity(0.67)).frame(width:0.7,height:height*u).accessibilityHidden(true)
    }
    private func formatRail(_ u:CGFloat)->some View {
        HStack(spacing:0) {
            typeMenu(u).frame(width:116*u)
            separator(u)
            formatButton("",.bold,"Bold",u,letter:"B")
            formatButton("",.italic,"Italic",u,letter:"I")
            formatButton("",.underline,"Underline",u,letter:"U")
            formatButton("",.strikethrough,"Strikethrough",u,letter:"S")
            separator(u)
            formatButton("list.bullet",.bullet,"Bulleted list",u)
            formatButton("list.number",.ordered,"Numbered list",u)
            formatButton("checkmark.square",.checklist,"Checklist formatting",u)
            separator(u)
            formatButton("quote.closing",.quote,"Quote",u)
            formatButton("chevron.left.forwardslash.chevron.right",.code,"Code",u)
        }.padding(.horizontal,21*u).frame(height:94*u).background(plate(.format))
            .padding(.horizontal,-25*u)
    }
    private func noteWriting(_ u:CGFloat,_ height:CGFloat)->some View {
        ZStack(alignment:.topLeading) {
            EditorTextSurface(text:$draft.body,selection:$draft.selection,font:nativeFont(36,u),ink:UIColor(ink),identifier:"note-body",
                              onBegin:{focusedBody=true},onEnd:{focusedBody=false})
                .frame(height:max(170,height))
            if draft.body.isEmpty {
                txt("Start writing your note…",37,u).italic().foregroundColor(tertiary)
                    .padding(.top,2*u).allowsHitTesting(false).accessibilityHidden(true)
            }
        }.padding(.horizontal,5*u).padding(.top,15*u)
    }
    private func mediaButton(_ name:String,_ label:String,_ u:CGFloat,id:String?=nil,action:@escaping()->Void)->some View {
        Button(action:action) {
            VStack(spacing:8*u){icon(name,u,45);txt(label,26,u).lineLimit(1).minimumScaleFactor(0.65)}
                .frame(maxWidth:.infinity).frame(height:101*u).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier(id ?? "editor-"+label.lowercased())
    }
    private func mediaRail(_ u:CGFloat)->some View {
        HStack(spacing:0) {
            mediaButton("checkmark.square","Checklist",u){endEditing();draft.kind = .checklist}
            separator(u,82)
            mediaButton("paperclip","Attach",u){endEditing();onAttach()}
            separator(u,82)
            mediaButton("photo","Image",u){endEditing();onImage()}
            separator(u,82)
            mediaButton("viewfinder","Scan",u){endEditing();onScan()}
            separator(u,82)
            mediaButton(recording ? "stop.circle.fill":"mic",recording ? "Stop":"Voice",u,id:"editor-voice"){endEditing();onVoice()}
        }.padding(.horizontal,18*u).frame(height:130*u).background(plate(.tools))
    }
    private func saveButton(_ u:CGFloat,compact:Bool=false)->some View {
        Button{endEditing();onSave()}label:{
            HStack(spacing:15*u){icon("checkmark",u,39);txt("Save",35,u,bold:true).lineLimit(1)}
                .frame(maxWidth:compact ? 201*u:.infinity).frame(height:compact ? 78*u:94*u)
                .foregroundColor(dark ? rgb(0xffedce):.white).background(plate(.save,true)).contentShape(Capsule())
        }.buttonStyle(.plain).disabled(!valid).accessibilityIdentifier("editor-save")
    }
    private func historyButton(_ name:String,_ label:String,_ u:CGFloat,_ enabled:Bool,action:@escaping()->Void)->some View {
        Button(action:action){icon(name,u,37).frame(width:84*u,height:84*u).background(plate(.circle)).contentShape(Rectangle())}
            .buttonStyle(.plain).disabled(!enabled).accessibilityLabel(label).accessibilityIdentifier("editor-"+label.lowercased())
    }
    private func actionRail(_ u:CGFloat)->some View {
        HStack(spacing:17*u) {
            historyButton("arrow.uturn.backward","Undo",u,canUndo,action:onUndo)
            historyButton("arrow.uturn.forward","Redo",u,canRedo,action:onRedo)
            separator(u,54)
            Button{endEditing();onSaveDraft()}label:{
                HStack(spacing:13*u){icon("doc.text",u,37);txt("Save Draft",28,u,bold:true).lineLimit(1).minimumScaleFactor(0.72)}
                    .frame(maxWidth:.infinity).frame(height:90*u).background(plate(.draft))
            }.buttonStyle(.plain).disabled(recording).accessibilityIdentifier("editor-save-draft")
            saveButton(u).frame(maxWidth:265*u)
        }.padding(.horizontal,20*u).frame(height:122*u).background(plate(.actions))
    }
    private func checklistContent(_ u:CGFloat)->some View {
        VStack(alignment:.leading,spacing:10*u) {
            if !dark || !draft.intro.isEmpty {introEditor(u)}
            else {Capsule().fill(gold.opacity(0.85)).frame(width:96*u,height:5*u).padding(.vertical,10*u)}
            ForEach(draft.tasks){task in taskRow(task,u)}
            HStack(spacing:22*u) {
                Button{addTask()}label:{
                    icon("plus",u,32).frame(width:53*u,height:53*u)
                        .background(RoundedRectangle(cornerRadius:17*u).fill(gold.opacity(0.23)))
                }.buttonStyle(.plain).accessibilityIdentifier("checklist-add")
                TextField(dark ? "Add a checklist item…":"Add a task…",text:$draftTask)
                    .font(f(33,u)).italic().focused($taskFocused).submitLabel(.done).onSubmit{addTask()}
                    .accessibilityIdentifier("checklist-task-input")
            }.padding(.top,15*u)
        }.padding(.horizontal,12*u).padding(.top,12*u)
    }
    private func addTask() {
        let value=draftTask.trimmingCharacters(in:.whitespacesAndNewlines)
        if value.isEmpty {taskFocused=true;return}
        onAddTask(value)
        draftTask=""
        taskFocused=true
    }
    private func introEditor(_ u:CGFloat)->some View {
        HStack(alignment:.top,spacing:15*u) {
            RoundedRectangle(cornerRadius:1).fill(gold).frame(width:2,height:46*u)
            ZStack(alignment:.topLeading) {
                EditorTextSurface(text:$draft.intro,selection:introSelection,font:nativeFont(31,u),ink:UIColor(ink),identifier:"checklist-intro",scrollable:false)
                    .frame(minHeight:46*u)
                if draft.intro.isEmpty{txt("Add a checklist description…",30,u).italic().foregroundColor(tertiary).allowsHitTesting(false).accessibilityHidden(true)}
            }
        }.padding(.vertical,20*u)
    }
    private var introSelection:Binding<NSRange> {
        Binding(get:{introLocalSelection},set:{range in
            introLocalSelection=range
            guard let mapped=draft.canonicalRangeForIntroSelection(range) else {unsupportedSelection=true;return}
            unsupportedSelection=false;draft.selection=mapped
        })
    }
    private func taskSelection(_ task:EditorTask)->Binding<NSRange> {
        Binding(get:{
            guard let range=draft.taskTextRange(id:task.id) else{return NSRange(location:0,length:0)}
            let loc=min(max(0,draft.selection.location-range.location),range.length)
            return NSRange(location:loc,length:min(draft.selection.length,range.length-loc))
        },set:{range in
            guard let actual=draft.taskTextRange(id:task.id),range.location<=actual.length,range.length<=actual.length-range.location else{return}
            unsupportedSelection=false
            draft.selection=NSRange(location:actual.location+range.location,length:range.length)
        })
    }
    private func applyFormatting(_ value:EditorFormat){
        guard !checklist || !unsupportedSelection else{return}
        onFormat(value)
    }
    private func taskRow(_ task:EditorTask,_ u:CGFloat)->some View {
        VStack(spacing:5*u) {
            HStack(alignment:.top,spacing:25*u) {
                Button{onToggleTask(task.id)}label:{
                    ZStack {
                        Circle().strokeBorder(task.checked ? gold:tertiary,lineWidth:1.6).frame(width:49*u,height:49*u)
                        if task.checked {Circle().fill(rgb(dark ? 0x8a8040:0x788034)).frame(width:49*u,height:49*u);icon("checkmark",u,28).foregroundColor(.white)}
                    }.frame(minWidth:32,minHeight:32).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(task.checked ? "Mark incomplete":"Mark complete").accessibilityIdentifier("checklist-toggle-"+String(task.id)).accessibilityAddTraits(task.checked ? .isSelected:[])
                EditorTextSurface(text:Binding(get:{draft.tasks.first{$0.id==task.id}?.text ?? task.text},set:{onEditTask(task.id,$0)}),selection:taskSelection(task),font:nativeFont(34,u),ink:UIColor(task.checked ? tertiary:ink),identifier:"checklist-task-"+String(task.id),scrollable:false,struck:task.checked)
                    .frame(minHeight:55*u)
                taskGrip(task,u)
            }
            if !dark {Rectangle().fill(gold.opacity(0.16)).frame(height:0.7).padding(.leading,77*u)}
        }.padding(.vertical,10*u)
        .onDrop(of:[taskDragType],isTargeted:nil){providers in
            guard let item=providers.first else{return false}
            _=item.loadDataRepresentation(forTypeIdentifier:taskDragType.identifier){data,_ in
                guard let data=data,let value=String(data:data,encoding:.utf8),let from=Int(value) else{return}
                DispatchQueue.main.async {
                    if draft.tasks.contains(where:{$0.id==from}) && draft.tasks.contains(where:{$0.id==task.id}) && from != task.id{onMoveTask(from,task.id)}
                }
            }
            return true
        }
    }
    private var taskDragType:UTType{UTType(exportedAs:"com.grapsee.notes.checklist-task")}
    private func taskGrip(_ task:EditorTask,_ u:CGFloat)->some View {
        let list=draft.tasks
        let index=list.firstIndex{$0.id==task.id} ?? 0
        return Menu {
            Button("Move up"){if index>0{onMoveTask(task.id,list[index-1].id)}}.disabled(index==0).accessibilityIdentifier("checklist-move-up-"+String(task.id))
            Button("Move down"){if index+1<list.count{onMoveTask(task.id,list[index+1].id)}}.disabled(index+1>=list.count).accessibilityIdentifier("checklist-move-down-"+String(task.id))
            Button("Delete task",role:.destructive){pendingTask=task.id;confirmDeleteTask=true}
        } label:{
            VStack(spacing:5*u){ForEach(0..<3){_ in HStack(spacing:5*u){Circle().frame(width:5*u,height:5*u);Circle().frame(width:5*u,height:5*u)}}}
                .foregroundColor(tertiary).frame(width:42*u,height:53*u).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("Reorder task").accessibilityIdentifier("checklist-reorder-"+String(task.id))
        .onDrag{
            let provider=NSItemProvider()
            provider.registerDataRepresentation(forTypeIdentifier:taskDragType.identifier,visibility:.ownProcess){completion in
                completion(Data(String(task.id).utf8),nil);return nil
            }
            return provider
        }
    }
    private func checklistRail(_ u:CGFloat)->some View {
        HStack(spacing:0) {
            typeMenu(u).frame(width:108*u);separator(u)
            formatButton("",.bold,"Bold",u,letter:"B")
            formatButton("",.italic,"Italic",u,letter:"I")
            formatButton("",.underline,"Underline",u,letter:"U")
            separator(u)
            Button{taskFocused=true}label:{icon("checkmark.square",u,35).frame(maxWidth:.infinity).frame(height:65*u)}.buttonStyle(.plain).accessibilityIdentifier("checklist-toolbar-add")
            mediaIcon("paperclip","Attach",u,onAttach)
            if !dark {mediaIcon("photo","Image",u,onImage)}
            mediaIcon("viewfinder","Scan",u,onScan)
            mediaIcon(recording ? "stop.circle.fill":"mic",recording ? "Stop recording":"Voice",u,onVoice,id:"editor-voice")
            separator(u)
            Button(action:onUndo){icon("arrow.uturn.backward",u,35).frame(maxWidth:.infinity).frame(height:65*u)}.buttonStyle(.plain).disabled(!canUndo).accessibilityIdentifier("editor-undo").accessibilityLabel("Undo")
            Button(action:onRedo){icon("arrow.uturn.forward",u,35).frame(maxWidth:.infinity).frame(height:65*u)}.buttonStyle(.plain).disabled(!canRedo).accessibilityIdentifier("editor-redo").accessibilityLabel("Redo")
        }.padding(.horizontal,20*u).frame(height:94*u).background(plate(.format))
    }
    private func mediaIcon(_ glyph:String,_ label:String,_ u:CGFloat,_ action:@escaping()->Void,id:String?=nil)->some View{
        Button{endEditing();action()}label:{icon(glyph,u,36).frame(maxWidth:.infinity).frame(height:65*u).contentShape(Rectangle())}
            .buttonStyle(.plain).accessibilityLabel(label).accessibilityIdentifier(id ?? "editor-"+label.lowercased())
    }
    @ViewBuilder private func attachmentList(_ u:CGFloat)->some View {
        if !draft.attachments.isEmpty {
            txt("Attachments",31,u,bold:true)
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible()),GridItem(.flexible())],spacing:10*u) {
                ForEach(draft.attachments){item in
                    Button{endEditing();onViewAttachment(item)}label:{
                        VStack(alignment:.leading,spacing:8*u){
                            icon("doc",u,35).foregroundColor(gold)
                            txt(item.name,21,u).lineLimit(2)
                            txt(ByteCountFormatter.string(fromByteCount:Int64(item.byteCount),countStyle:.file),18,u).foregroundColor(tertiary)
                        }.padding(12*u).frame(maxWidth:.infinity,alignment:.leading).background(RoundedRectangle(cornerRadius:15*u).fill(surface.opacity(0.83)).overlay(RoundedRectangle(cornerRadius:15*u).stroke(gold.opacity(0.35))))
                    }.buttonStyle(.plain).accessibilityIdentifier("editor-attachment-"+item.id)
                    .contextMenu {Button("Remove attachment",role:.destructive){pendingAttachment=item.id;confirmDeleteAttachment=true}}
                }
            }
        }
    }
    private var tagSheet:some View {
        VStack(alignment:.leading,spacing:15) {
            Text("Note Tags").font(.system(.title2,design:.serif))
            if tags.isEmpty{Text("No tags yet. Create tags from the Tags page.").foregroundColor(tertiary)}
            ScrollView {
                ForEach(tags){tag in
                    Button {
                        if draft.tags.contains(tag.id){draft.tags.removeAll{$0==tag.id}}
                        else{draft.tags.append(tag.id)}
                    } label:{HStack{Text(tag.name);Spacer();Image(systemName:draft.tags.contains(tag.id) ? "checkmark.square.fill":"square")}}
                    .buttonStyle(.plain).padding(.vertical,9).accessibilityIdentifier("editor-tag-"+tag.id)
                }
            }
            Button("Done"){sheet=nil}.frame(maxWidth:.infinity).padding(10)
                .background(Capsule().fill(gold.opacity(0.22))).accessibilityIdentifier("editor-tags-done")
        }.padding(24).foregroundColor(ink).background(backdrop).presentationDetents([.medium,.large])
    }
    private var artworkSheet:some View {
        VStack(alignment:.leading,spacing:12) {
            Text("Note Artwork").font(.system(.title2,design:.serif))
            Text("Choose an artwork for your note cards. Automatic uses a stable decorative image.").font(.subheadline)
            Button {draft.artworkIndex=nil;sheet=nil} label:{HStack{Text("Automatic");Spacer();if draft.artworkIndex==nil{Image(systemName:"checkmark")}}.padding(12)}
                .buttonStyle(.plain).accessibilityIdentifier("editor-artwork-automatic")
            ScrollView {
                LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:12) {
                    ForEach(0..<10){index in
                        Button {draft.artworkIndex=index;sheet=nil} label:{
                            Image(prefix+"expand_thumb_"+String(index)).resizable().scaledToFill()
                                .frame(height:86).frame(maxWidth:.infinity).clipped().clipShape(RoundedRectangle(cornerRadius:12))
                                .overlay(alignment:.topTrailing){if draft.artworkIndex==index {Image(systemName:"checkmark.circle.fill").padding(6)}}
                        }.buttonStyle(.plain).accessibilityLabel("Artwork "+String(index+1)).accessibilityIdentifier("editor-artwork-"+String(index))
                    }
                }
            }
        }.padding(24).foregroundColor(ink).background(backdrop).presentationDetents([.medium,.large])
    }
}

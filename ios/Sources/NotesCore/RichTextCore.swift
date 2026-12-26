import Foundation

/// UTF-16 half-open spans are the durable interchange contract shared by the
/// native editors. The text itself stays literal. No HTML/Markdown is generated
/// for formatting newly edited rich notes.
struct RichRun: Codable, Equatable, Hashable, Sendable {
    let start: Int
    let end: Int
    let key: String
    let value: String
    var range: NSRange { NSRange(location: start, length: end-start) }
    static func == (lhs:RichRun,rhs:RichRun)->Bool {
        lhs.start==rhs.start && lhs.end==rhs.end && lhs.key==rhs.key && Array(lhs.value.utf16)==Array(rhs.value.utf16)
    }
    func hash(into hasher:inout Hasher) {
        hasher.combine(start);hasher.combine(end);hasher.combine(key)
        for unit in value.utf16 {hasher.combine(unit)}
    }
}

struct RichCommand: Equatable, Identifiable {
    let id: String
    let label: String
    let category: String
    let key: String
    let value: String
}

/// Shared with the Android editor: every item has an actual supported style
/// key and value. Native media/task actions are contextual UI commands.
let richCommands: [RichCommand] = {
    var commands: [RichCommand] = []
    func add(_ id:String,_ label:String,_ category:String,_ key:String,_ value:String) {
        commands.append(RichCommand(id:id,label:label,category:category,key:key,value:value))
    }
    for (id,label) in [("bold","Bold"),("italic","Italic"),("underline","Underline"),("strike","Strikethrough"),("code","Monospace code")] {
        add(id,label,"Text style",id,"true")
    }
    for (id,label) in [("sans","Sans-serif"),("serif","Serif"),("mono","Monospace"),("cursive","Cursive")] {
        add("font-"+id,label,"Font","font",id)
    }
    for size in 12...40 { add("size-"+String(size),String(size)+" pt","Size","size",String(size)) }
    for level in 1...6 { add("heading-"+String(level),"Heading "+String(level),"Paragraph","heading",String(level)) }
    for alignment in ["left","center","right","justify"] { add("align-"+alignment,"Align "+alignment,"Paragraph","align",alignment) }
    add("bullet","Bullet list","Paragraph","list","bullet")
    add("numbered","Numbered list","Paragraph","list","numbered")
    add("quote","Quote","Paragraph","quote","true")
    for level in 1...4 {add("indent-"+String(level),"Indent level "+String(level),"Paragraph","indent",String(level))}
    add("indent-reset","Reset indentation","Paragraph","indent","")
    add("code-block","Code block","Paragraph","code-block","true")
    add("callout","Callout","Paragraph","callout","true")
    add("lead-word","Opening lead","Text style","lead-word","true")
    add("clear-formatting","Clear formatting","Text style","clear","")
    let shades = [
        ("Slate","e2e8f0 cbd5e1 94a3b8 64748b 475569 334155 1e293b 0f172a"),
        ("Red","fecaca fca5a5 f87171 ef4444 dc2626 b91c1c 991b1b 7f1d1d"),
        ("Orange","fed7aa fdba74 fb923c f97316 ea580c c2410c 9a3412 7c2d12"),
        ("Amber","fde68a fcd34d fbbf24 f59e0b d97706 b45309 92400e 78350f"),
        ("Yellow","fef08a fde047 facc15 eab308 ca8a04 a16207 854d0e 713f12"),
        ("Lime","d9f99d bef264 a3e635 84cc16 65a30d 4d7c0f 3f6212 365314"),
        ("Green","bbf7d0 86efac 4ade80 22c55e 16a34a 15803d 166534 14532d"),
        ("Teal","99f6e4 5eead4 2dd4bf 14b8a6 0d9488 0f766e 115e59 134e4a"),
        ("Cyan","a5f3fc 67e8f9 22d3ee 06b6d4 0891b2 0e7490 155e75 164e63"),
        ("Blue","bfdbfe 93c5fd 60a5fa 3b82f6 2563eb 1d4ed8 1e40af 1e3a8a"),
        ("Indigo","c7d2fe a5b4fc 818cf8 6366f1 4f46e5 4338ca 3730a3 312e81"),
        ("Violet","ddd6fe c4b5fd a78bfa 8b5cf6 7c3aed 6d28d9 5b21b6 4c1d95"),
        ("Pink","fbcfe8 f9a8d4 f472b6 ec4899 db2777 be185d 9d174d 831843")
    ]
    for (hue,hexes) in shades {
        for (index,hexPart) in hexes.split(separator:" ").enumerated() {
            let hex=String(hexPart),value="#"+hex.uppercased()
            let name=hue+" "+String((index+2)*100)
            add("color-"+hex,name,"Text color","color",value)
            add("highlight-"+hex,name+" highlight","Highlight","highlight",value)
        }
    }
    return commands
}()

struct RichTaskLine: Equatable {
    let checked: Bool
    let text: String
    let prefixLength: Int
    let textRange: NSRange
    let checkboxRange: NSRange
}

enum RichTextCore {
    static let paragraphKeys: Set<String> = ["heading","align","list","quote","indent","code-block","callout"]
    static let booleanKeys: Set<String> = ["bold","italic","underline","strike","quote","code","code-block","callout","lead-word"]
    static let allKeys: Set<String> = booleanKeys.union(paragraphKeys).union(["font","size","color","highlight","link"])
    static let toggleKeys: Set<String> = booleanKeys.union(["heading","list"])

    static func canonicalKey(_ key: String) -> String { key == "strikethrough" ? "strike" : key }
    static func canonicalValue(key rawKey: String, value: String) -> String? {
        let key = canonicalKey(rawKey)
        if booleanKeys.contains(key) { return value == "true" ? value : nil }
        switch key {
        case "font": return ["sans","serif","mono","cursive"].contains(value) ? value : nil
        case "size":
            guard let n=Int(value), (12...40).contains(n), String(n)==value else { return nil }
            return value
        case "heading": return ["1","2","3","4","5","6"].contains(value) ? value : nil
        case "indent": return ["1","2","3","4"].contains(value) ? value : nil
        case "align": return ["left","center","right","justify"].contains(value) ? value : nil
        case "list": return value == "ordered" ? "numbered" : (["bullet","numbered"].contains(value) ? value : nil)
        case "color","highlight":
            guard value.range(of: #"^#[0-9A-Fa-f]{6}$"#, options:.regularExpression) != nil else { return nil }
            return value.uppercased()
        case "link":
            guard value.utf16.count<=2048,
                  !value.unicodeScalars.contains(where:{CharacterSet.controlCharacters.contains($0) || CharacterSet.whitespacesAndNewlines.contains($0)}),
                  let components=URLComponents(string:value),
                  let scheme=components.scheme?.lowercased(), ["https","http"].contains(scheme),
                  let host=components.host, !host.isEmpty, components.url != nil,
                  components.user==nil, components.password==nil,
                  components.port.map({(0...65535).contains($0)}) ?? true else { return nil }
            return value
        default: return nil
        }
    }

    static func valid(body: String, version: Int?, runs: [RichRun]) -> Bool {
        guard version == 1 || (version == nil && runs.isEmpty) else { return false }
        guard runs.count<=100_000,runs.allSatisfy({ run in
            run.start >= 0 && run.end > run.start && run.end <= body.utf16.count &&
            canonicalKey(run.key)==run.key && canonicalValue(key:run.key,value:run.value)==run.value &&
            Range(run.range,in:body) != nil
        }) else { return false }
        let groups = Dictionary(grouping:runs,by: \.key)
        return groups.values.allSatisfy { group in
            let sorted=group.sorted{$0.start<$1.start}
            return zip(sorted,sorted.dropFirst()).allSatisfy { pair in pair.0.end <= pair.1.start }
        }
    }

    static func normalized(_ runs: [RichRun]) -> [RichRun] {
        let byKey=Dictionary(grouping:runs,by: \.key)
        var result:[RichRun]=[]
        for key in byKey.keys.sorted() {
            var merged:[RichRun]=[]
            for run in (byKey[key] ?? []).sorted(by:{ $0.start == $1.start ? $0.end < $1.end : $0.start < $1.start }) where run.end>run.start {
                if let last=merged.last,last.end==run.start,last.value.utf16.elementsEqual(run.value.utf16) {
                    merged[merged.count-1]=RichRun(start:last.start,end:run.end,key:key,value:run.value)
                } else { merged.append(run) }
            }
            result += merged
        }
        return result.sorted {
            if $0.start != $1.start { return $0.start < $1.start }
            if $0.end != $1.end { return $0.end < $1.end }
            return $0.key < $1.key
        }
    }

    static func clamped(_ selection:NSRange, in body:String) -> NSRange {
        let source=body as NSString
        let start=min(max(0,selection.location),source.length)
        let count=min(max(0,selection.length),source.length-start)
        if count>0 { return source.rangeOfComposedCharacterSequences(for:NSRange(location:start,length:count)) }
        if start<source.length { return NSRange(location:source.rangeOfComposedCharacterSequence(at:start).location,length:0) }
        return NSRange(location:start,length:0)
    }

    static func paragraphRange(_ selection:NSRange,in body:String)->NSRange {
        let source=body as NSString
        let range=clamped(selection,in:body)
        guard source.length>0 else{return NSRange(location:0,length:0)}
        // A selection ending at the beginning of the following line must not
        // accidentally style that unselected paragraph.
        let probe=range.length>0 ? NSRange(location:range.location,length:range.length-1) : range
        return source.lineRange(for:probe)
    }

    static func apply(_ runs:[RichRun], key:String, value:String?, range:NSRange)->[RichRun] {
        guard range.length>0 else{return runs}
        let end=range.location+range.length
        var next:[RichRun]=[]
        for run in runs {
            guard run.key==key,run.start<end,run.end>range.location else{next.append(run);continue}
            if run.start<range.location {next.append(RichRun(start:run.start,end:range.location,key:key,value:run.value))}
            if run.end>end {next.append(RichRun(start:end,end:run.end,key:key,value:run.value))}
        }
        if let value {next.append(RichRun(start:range.location,end:end,key:key,value:value))}
        return normalized(next)
    }
    static func covers(_ runs:[RichRun], key:String,value:String,range:NSRange)->Bool {
        guard range.length>0 else{return false}
        var covered=range.location
        let end=range.location+range.length
        for run in runs.filter({$0.key==key && $0.value==value}).sorted(by:{$0.start<$1.start}) {
            if run.end<=covered {continue}
            if run.start>covered {return false}
            covered=max(covered,run.end)
            if covered>=end{return true}
        }
        return false
    }
    static func styles(at position:Int,body:String,runs:[RichRun])->[String:String] {
        let source=body as NSString
        let caret=min(max(0,position),source.length)
        let startsParagraph=caret>0 && caret<source.length && (source.character(at:caret-1)==10 || source.character(at:caret-1)==13)
        let point=startsParagraph ? caret : (caret>0 ? min(caret-1,max(0,source.length-1)) : 0)
        var values:[String:String]=[:]
        for run in runs where run.start<=point && point<run.end { values[run.key]=run.value }
        // A persisted trailing empty paragraph has no character span of its
        // own. After heading/bold, its normal style remains inferable on
        // reopening even without transient active typing overrides.
        if caret==source.length,caret>0,source.character(at:caret-1)==10,
           values["heading"] != nil || values["bold"]=="true" {return [:]}
        return values
    }

    /// A single edit is expressed as a composed-character-aligned replacement.
    /// Retain untouched spans on both sides; apply actual pending typing styles
    /// to inserted characters. Swift's Character segmentation prevents cutting
    /// a Bengali combining sequence or an emoji surrogate pair.
    static func replacement(old:String,new:String,preferred:NSRange?=nil)->(start:Int,oldEnd:Int,newEnd:Int) {
        let rawOld=Array(old.utf16),rawNew=Array(new.utf16)
        // UIKit's actual selected/replacement range is authoritative when the
        // unchanged prefix and suffix prove it. This disambiguates repeated
        // letters that a maximal string-prefix diff cannot identify.
        func exact(_ range:NSRange)->(Int,Int,Int)? {
            guard range.location>=0,range.length>=0,range.location<=rawOld.count,
                  range.length<=rawOld.count-range.location,Range(range,in:old) != nil else{return nil}
            let inserted=rawNew.count-rawOld.count+range.length
            guard inserted>=0,range.location<=rawNew.count,inserted<=rawNew.count-range.location,
                  Range(NSRange(location:range.location,length:inserted),in:new) != nil else{return nil}
            let end=NSMaxRange(range),newEnd=range.location+inserted
            guard rawOld.prefix(range.location).elementsEqual(rawNew.prefix(range.location)),
                  rawOld.dropFirst(end).elementsEqual(rawNew.dropFirst(newEnd)) else{return nil}
            return(range.location,end,newEnd)
        }
        if let preferred {
            if let found=exact(preferred){return found}
            if preferred.length==0,rawOld.count>rawNew.count {
                let removed=rawOld.count-rawNew.count
                if preferred.location>=removed,
                   let found=exact(NSRange(location:preferred.location-removed,length:removed)){return found}
                if preferred.location<=rawOld.count,removed<=rawOld.count-preferred.location,
                   let found=exact(NSRange(location:preferred.location,length:removed)){return found}
            }
        }
        let left=Array(old),right=Array(new)
        var prefix=0
        while prefix<min(left.count,right.count),left[prefix]==right[prefix] {
            // Canonically equal but byte-distinct text must still be treated as
            // a real replacement; only identical UTF-16 is unchanged.
            guard Array(String(left[prefix]).utf16)==Array(String(right[prefix]).utf16) else{break}
            prefix+=1
        }
        var suffix=0
        while suffix<min(left.count-prefix,right.count-prefix),
              Array(String(left[left.count-1-suffix]).utf16)==Array(String(right[right.count-1-suffix]).utf16) {suffix+=1}
        let start=left.prefix(prefix).reduce(0){$0+String($1).utf16.count}
        let oldEnd=old.utf16.count-left.suffix(suffix).reduce(0){$0+String($1).utf16.count}
        let newEnd=new.utf16.count-right.suffix(suffix).reduce(0){$0+String($1).utf16.count}
        return(start,oldEnd,newEnd)
    }
    static func remap(old:String,new:String,runs:[RichRun],typing:[String:String]=[:],inherit:Bool=true)->[RichRun] {
        if Array(old.utf16)==Array(new.utf16){return runs}
        let change=replacement(old:old,new:new)
        return replaceRange(old:old,new:new,runs:runs,start:change.start,oldEnd:change.oldEnd,newEnd:change.newEnd,typing:typing,inherit:inherit)
    }
    private static let firstWordPattern=try! NSRegularExpression(pattern:#"[\p{L}\p{N}][\p{L}\p{M}\p{N}'’\-]*"#)
    static func firstWordRange(body:String,within range:NSRange)->NSRange? {
        firstWordPattern.firstMatch(in:body,range:range)?.range
    }
    /// Keep the explicit lead-word attribute on one actual first word. When
    /// a new space or later word is typed, no lead styling leaks into it.
    static func canonicalizeLeadWords(body:String,runs:[RichRun])->[RichRun] {
        let leads=runs.filter{$0.key=="lead-word"}
        guard !leads.isEmpty else{return runs}
        let source=body as NSString
        var output=runs.filter{$0.key != "lead-word"}
        var seen=Set<Int>()
        for run in leads where run.start<source.length {
            let paragraph=source.lineRange(for:NSRange(location:run.start,length:0))
            var visible=paragraph
            let line=source.substring(with:paragraph).trimmingCharacters(in:.newlines)
            if let task=parseTaskLine(line),run.start>=paragraph.location+task.prefixLength {
                visible=NSRange(location:paragraph.location+task.prefixLength,length:task.text.utf16.count)
            }
            if let word=firstWordRange(body:body,within:visible),
               word.location<run.end,NSMaxRange(word)>run.start,seen.insert(word.location).inserted {
                output.append(RichRun(start:word.location,end:NSMaxRange(word),key:"lead-word",value:"true"))
            }
        }
        return normalized(output)
    }

    static func canonicalizeParagraphs(body:String,runs:[RichRun])->[RichRun] {
        let source=body as NSString
        guard source.length>0 else{return []}
        let blockRuns=runs.filter{paragraphKeys.contains($0.key)}
        guard !blockRuns.isEmpty else{return normalized(runs)}
        var result=runs.filter{!paragraphKeys.contains($0.key)}
        // One sorted stream per style, advancing monotonically across lines.
        // The previous implementation filtered/sorted every run for every
        // paragraph and every style on each keystroke.
        let streams=Dictionary(grouping:blockRuns,by: \.key).mapValues{$0.sorted{$0.start<$1.start}}
        var cursors=Dictionary(uniqueKeysWithValues:streams.keys.map{($0,0)})
        var position=0
        while position<source.length {
            let paragraph=source.lineRange(for:NSRange(location:position,length:0))
            let end=NSMaxRange(paragraph)
            guard end>position else{break}
            for (key,stream) in streams {
                var cursor=cursors[key] ?? 0
                while cursor<stream.count && stream[cursor].end<=paragraph.location {cursor+=1}
                cursors[key]=cursor
                if cursor<stream.count,stream[cursor].start<end {
                    // For a terminal LF, explicit empty-block exit clears
                    // only the continuation separator. Preserve that durable
                    // absence instead of rebuilding it on later text edits.
                    let continuationKeys:Set<String>=["list","quote","callout","indent"]
                    var blockEnd=end
                    if end==source.length,source.character(at:end-1)==10,continuationKeys.contains(key) {
                        var probe=cursor
                        while probe<stream.count,stream[probe].start<end-1,stream[probe].end<=end-1 {probe+=1}
                        if probe>=stream.count || stream[probe].start>=end || stream[probe].end<end {blockEnd=end-1}
                    }
                    if blockEnd>paragraph.location {
                        result.append(RichRun(start:paragraph.location,end:blockEnd,key:key,value:stream[cursor].value))
                    }
                }
            }
            position=end
        }
        return normalized(result)
    }

    static func replaceRange(old:String,new:String,runs:[RichRun],start:Int,oldEnd:Int,newEnd:Int,
                             typing:[String:String]=[:],inherit:Bool=true)->[RichRun] {
        let delta=newEnd-oldEnd
        var next:[RichRun]=[]
        for run in runs {
            if run.start<start {
                next.append(RichRun(start:run.start,end:min(run.end,start),key:run.key,value:run.value))
            }
            if run.end>oldEnd {
                next.append(RichRun(start:max(run.start,oldEnd)+delta,end:run.end+delta,key:run.key,value:run.value))
            }
        }
        if newEnd>start {
            var styles=inherit ? self.styles(at:start,body:old,runs:runs) : [:]
            for (key,value) in typing {
                if value.isEmpty { styles.removeValue(forKey:key) }
                else if let canonical=canonicalValue(key:key,value:value) {styles[key]=canonical}
            }
            for (key,value) in styles {
                next=apply(next,key:key,value:value,range:NSRange(location:start,length:newEnd-start))
            }
        }
        let source=new as NSString
        let grouped=Dictionary(grouping:normalized(next),by: \.key)
        var aligned:[RichRun]=[]
        aligned.reserveCapacity(next.count)
        for (key,stream) in grouped {
            // Source ranges of one style are ordered and disjoint. Composed
            // character expansion can overlap a neighboring range, but only
            // at its boundary; the later range wins just as sequential apply.
            // Build each stream once, rather than re-normalizing all spans
            // once per span (quadratic with formatted long notes).
            var bucket:[RichRun]=[]
            bucket.reserveCapacity(stream.count)
            for run in stream where run.start>=0 && run.end<=source.length && run.end>run.start {
                let range=source.rangeOfComposedCharacterSequences(for:run.range)
                let start=range.location,end=NSMaxRange(range)
                guard start<end else{continue}
                while let last=bucket.last,last.end>start {
                    bucket.removeLast()
                    if last.start<start {
                        bucket.append(RichRun(start:last.start,end:start,key:key,value:last.value))
                        break
                    }
                }
                bucket.append(RichRun(start:start,end:end,key:key,value:run.value))
            }
            aligned.append(contentsOf:bucket)
        }
        return canonicalizeLeadWords(body:new,runs:canonicalizeParagraphs(body:new,runs:aligned))
    }

    static func reassembleLines(old:String,runs:[RichRun],rows:[(Int?,String)],typing:[String:String]=[:],preferred:[Int:NSRange]=[:])->(String,[RichRun]) {
        let originals=old.components(separatedBy:"\n")
        var offsets:[Int]=[];var offset=0
        for line in originals {offsets.append(offset);offset+=line.utf16.count+1}
        var output="";var next:[RichRun]=[]
        for (newIndex,row) in rows.enumerated() {
            let newBreak=newIndex<rows.count-1 ? "\n" : ""
            let newLine=row.1+newBreak
            let start=output.utf16.count
            if let oldIndex=row.0,originals.indices.contains(oldIndex) {
                let oldLine=originals[oldIndex]+(oldIndex<originals.count-1 ? "\n":"")
                let oldStart=offsets[oldIndex],oldEnd=oldStart+oldLine.utf16.count
                let local=runs.compactMap { run -> RichRun? in
                    let a=max(run.start,oldStart),b=min(run.end,oldEnd)
                    return a<b ? RichRun(start:a-oldStart,end:b-oldStart,key:run.key,value:run.value) : nil
                }
                let change=replacement(old:oldLine,new:newLine,preferred:preferred[oldIndex])
                let mapped=Array(oldLine.utf16)==Array(newLine.utf16) ? local :
                    replaceRange(old:oldLine,new:newLine,runs:local,start:change.start,oldEnd:change.oldEnd,
                                 newEnd:change.newEnd,typing:typing)
                next += mapped.map{RichRun(start:start+$0.start,end:start+$0.end,key:$0.key,value:$0.value)}
            } else if !newLine.isEmpty {
                for (key,value) in typing where !value.isEmpty {
                    if let canonical=canonicalValue(key:key,value:value) {
                        next.append(RichRun(start:start,end:start+newLine.utf16.count,key:key,value:canonical))
                    }
                }
            }
            output+=newLine
        }
        return(output,canonicalizeParagraphs(body:output,runs:next))
    }

    /// Restore previous style runs onto reordered line identities without
    /// treating all intervening prose as a replacement.
    static func reorderingLines(in body:String,runs:[RichRun],order:[Int])->(String,[RichRun])? {
        let lines=body.components(separatedBy:"\n")
        guard order.count==lines.count,Set(order)==Set(lines.indices) else{return nil}
        var oldOffsets:[Int]=[];var offset=0
        for line in lines {oldOffsets.append(offset);offset+=line.utf16.count+1}
        var newOffset=0;var result:[RichRun]=[]
        for (newIndex,oldIndex) in order.enumerated() {
            let oldStart=oldOffsets[oldIndex],oldEnd=oldStart+lines[oldIndex].utf16.count
            let includeBreak = oldIndex<lines.count-1 && newIndex<order.count-1
            let bound=oldEnd+(includeBreak ? 1:0)
            for run in runs {
                let start=max(oldStart,run.start),end=min(bound,run.end)
                if start<end {result.append(RichRun(start:newOffset+start-oldStart,end:newOffset+end-oldStart,key:run.key,value:run.value))}
            }
            newOffset+=lines[oldIndex].utf16.count+1
        }
        let text=order.map{lines[$0]}.joined(separator:"\n")
        return(text,canonicalizeParagraphs(body:text,runs:result))
    }

    private static let taskMarker=try! NSRegularExpression(pattern:#"^([ \t]*[-*+] \[)([ xX])(\][ \t]?)(.*)$"#)
    static func parseTaskLine(_ line:String)->RichTaskLine? {
        let ns=line as NSString
        guard let match=taskMarker.firstMatch(in:line,range:NSRange(location:0,length:ns.length)) else{return nil}
        let textRange=match.range(at:4),box=match.range(at:2)
        return RichTaskLine(checked:ns.substring(with:box) != " ",text:ns.substring(with:textRange),
                            prefixLength:textRange.location,textRange:textRange,checkboxRange:box)
    }
    static func isTaskLine(_ line:String)->Bool {parseTaskLine(line) != nil}
    static func looksLikeLiteralTask(_ line:String)->Bool {
        let withoutEscapes=String(line.drop(while:{$0=="\\"}))
        return isTaskLine(withoutEscapes)
    }
    static func encodeProseLine(_ line:String)->String {looksLikeLiteralTask(line) ? "\\"+line : line}
    static func decodeProseLine(_ line:String)->String {
        line.hasPrefix("\\") && looksLikeLiteralTask(line) ? String(line.dropFirst()) : line
    }

    static func checklistProseText(_ line:String)->String {decodeProseLine(line)}
    static func checklistProseOffset(_ line:String)->Int {line.utf16.count-decodeProseLine(line).utf16.count}
    static func checklistVisibleBody(_ body:String)->String {
        body.components(separatedBy:"\n").map{isTaskLine($0) ? $0 : decodeProseLine($0)}.joined(separator:"\n")
    }

    /// Legacy notes are projected for editing only. The original Note remains
    /// byte-for-byte in EditorDraft.original for CAS and no-op saves.
    static func importLegacy(_ body:String,kind:NoteKind)->(body:String,runs:[RichRun],kind:NoteKind) {
        let lines=body.components(separatedBy:"\n")
        let projectedKind:NoteKind = kind == .checklist || lines.contains(where:isTaskLine) ? .checklist : .note
        var result=""
        var allRuns:[RichRun]=[]
        for (index,sourceLine) in lines.enumerated() {
            var line=sourceLine
            var block:[String:String]=[:]
            var taskPrefix=""
            if let parsed=parseTaskLine(line) {
                let ns=line as NSString
                taskPrefix=ns.substring(to:parsed.prefixLength)
                line=parsed.text
            } else {
                if let re=try? NSRegularExpression(pattern:#"^(#{1,6})[ \t]+"#),
                   let match=re.firstMatch(in:line,range:NSRange(location:0,length:line.utf16.count)) {
                    block["heading"]=String(match.range(at:1).length);line=(line as NSString).substring(from:match.range.length)
                } else if line.hasPrefix("> ") { block["quote"]="true";line=String(line.dropFirst(2)) }
                else if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("+ ") {block["list"]="bullet";line=String(line.dropFirst(2))}
                else if let re=try? NSRegularExpression(pattern:#"^[0-9]+\.[ \t]+"#),
                        let match=re.firstMatch(in:line,range:NSRange(location:0,length:line.utf16.count)) {
                    block["list"]="numbered";line=(line as NSString).substring(from:match.range.length)
                }
            }
            if let re=try? NSRegularExpression(pattern:#"^<div align="(left|center|right|justify)">(.*)</div>$"#),
               let match=re.firstMatch(in:line,range:NSRange(location:0,length:line.utf16.count)) {
                block["align"]=(line as NSString).substring(with:match.range(at:1))
                line=(line as NSString).substring(with:match.range(at:2))
            }
            let inline=importInline(line)
            let start=result.utf16.count
            let needsEscape=projectedKind == .checklist && taskPrefix.isEmpty && looksLikeLiteralTask(inline.0)
            let escape=needsEscape ? "\\" : ""
            result+=taskPrefix+escape+inline.0
            if index<lines.count-1{result+="\n"}
            let innerStart=start+taskPrefix.utf16.count+escape.utf16.count
            allRuns += inline.1.map{RichRun(start:innerStart+$0.start,end:innerStart+$0.end,key:$0.key,value:$0.value)}
            let end=result.utf16.count
            if end>start {for (key,value) in block {allRuns.append(RichRun(start:start,end:end,key:key,value:value))}}
        }
        return(result,normalized(allRuns),projectedKind)
    }

    private static func importInline(_ text:String)->(String,[RichRun]) {
        var line=text;var runs:[RichRun]=[]
        let patterns:[(String,String)] = [
            ("code",#"`([^`]+)`"#),
            ("link",#"\[([^\]]+)\]\((https?://[^\s)]+)\)"#),
            ("bold",#"\*\*(.+?)\*\*"#),
            ("underline",#"<u>(.+?)</u>"#),
            ("strike",#"~~(.+?)~~"#),
            ("italic",#"(?<!\*)\*([^*]+)\*(?!\*)"#)
        ]
        for (key,pattern) in patterns {
            guard let re=try? NSRegularExpression(pattern:pattern) else{continue}
            var cursor=0
            while cursor<line.utf16.count,let match=re.firstMatch(in:line,range:NSRange(location:cursor,length:line.utf16.count-cursor)) {
                let full=match.range;let inner=match.range(at:1)
                if key != "code",runs.contains(where:{$0.key=="code" && NSIntersectionRange($0.range,full).length>0}) {
                    cursor=NSMaxRange(full);continue
                }
                let ns=line as NSString
                let rawValue=key=="link" ? ns.substring(with:match.range(at:2)) : "true"
                guard let value=canonicalValue(key:key,value:rawValue) else{cursor=NSMaxRange(full);continue}
                let plain=ns.substring(with:inner)
                // Delete just the delimiters; retain nested styles already
                // projected within the selected inner text.
                let suffixStart=NSMaxRange(inner),suffixEnd=NSMaxRange(full)
                if suffixEnd>suffixStart {
                    let old=line;line=(line as NSString).replacingCharacters(in:NSRange(location:suffixStart,length:suffixEnd-suffixStart),with:"")
                    runs=replaceRange(old:old,new:line,runs:runs,start:suffixStart,oldEnd:suffixEnd,newEnd:suffixStart,inherit:false)
                }
                if inner.location>full.location {
                    let old=line;line=(line as NSString).replacingCharacters(in:NSRange(location:full.location,length:inner.location-full.location),with:"")
                    runs=replaceRange(old:old,new:line,runs:runs,start:full.location,oldEnd:inner.location,newEnd:full.location,inherit:false)
                }
                runs=apply(runs,key:key,value:value,range:NSRange(location:full.location,length:plain.utf16.count))
                cursor=full.location+plain.utf16.count
            }
        }
        return(line,runs)
    }
}

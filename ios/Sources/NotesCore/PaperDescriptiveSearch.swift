import Foundation
struct PaperSearchHints:Sendable {
 struct Row:Sendable{let sha:String,category:String,roles:Set<String>,terms:[String]}
 let rows:[String:Row],aliases:[String:Set<String>]
 static let empty=Self(rows:[:],aliases:[:])
 static func decode(_ data:Data)throws->Self{
  guard !data.isEmpty && data.count<=8*1024*1024 else{throw NotesError.invalidDocument}
  try validateStrictPrivateJSON(data)
  func fields(_ d:[String:Any],_ keys:Set<String>)throws{guard Set(d.keys)==keys else{throw NotesError.invalidDocument}}
  func str(_ x:Any?,_ n:Int)throws->String{guard let s=x as? String,!s.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,s.utf16.count<=n,!s.unicodeScalars.contains(where:{$0.value<32 || (127...159).contains($0.value)}) else{throw NotesError.invalidDocument};return s}
  func arr(_ x:Any?,_ max:Int,_ n:Int)throws->[String]{guard let a=x as? [Any],!a.isEmpty,a.count<=max else{throw NotesError.invalidDocument};let t=try a.map{try str($0,n)};guard Set(t).count==t.count else{throw NotesError.invalidDocument};return t}
  func pattern(_ s:String,_ p:String)->Bool{s.range(of:p,options:.regularExpression)==s.startIndex..<s.endIndex}
  guard let d=try JSONSerialization.jsonObject(with:data) as? [String:Any] else{throw NotesError.invalidDocument};try fields(d,["format","version","aliases","entries"])
  guard d["format"] as? String=="grapsee-paper-search-metadata",let n=d["version"] as? NSNumber, String(cString:n.objCType) != "c",n.stringValue=="1",let a=d["aliases"] as? [[String:Any]],a.count<=512,let es=d["entries"] as? [[String:Any]],es.count<=32768 else{throw NotesError.invalidDocument}
  var aliases=[String:Set<String>](),rows=[String:Row]()
  for e in a{try fields(e,["query","terms"]);let k=paperWords(try str(e["query"],64)),v=try arr(e["terms"],16,64).map{paperWords($0)};guard k.count==1,v.allSatisfy({$0.count==1}),aliases[k[0]]==nil else{throw NotesError.invalidDocument};aliases[k[0]]=Set(v.map{$0[0]})}
  for e in es{try fields(e,["id","sourceSHA256","category","roles","terms"]);let id=try str(e["id"],128),sha=try str(e["sourceSHA256"],64),cat=try str(e["category"],64),roles=Set(try arr(e["roles"],3,8)),t=try arr(e["terms"],32,256)
   guard pattern(id,"^[a-z0-9][a-z0-9:_-]{0,127}$"),pattern(sha,"^[a-f0-9]{64}$"),pattern(cat,"^[a-z0-9][a-z0-9-]{0,63}$"),roles.isSubset(of:["cover","sticker","folder","widget","surface"]),rows[id]==nil else{throw NotesError.invalidDocument};rows[id]=Row(sha:sha,category:cat,roles:roles,terms:t)
  };return Self(rows:rows,aliases:aliases)
 }
}
private func paperWords(_ s:String)->[String]{
 var words=[String](),w="",latin=false
 func fin(){if !w.isEmpty{words.append(w.precomposedStringWithCanonicalMapping);w=""};latin=false}
 for c in s.lowercased(with:Locale(identifier:"en_US_POSIX")).decomposedStringWithCanonicalMapping.unicodeScalars {
  switch c.properties.generalCategory{
  case .nonspacingMark,.spacingMark,.enclosingMark:if !latin && !w.isEmpty{w.unicodeScalars.append(c)}
  case .uppercaseLetter,.lowercaseLetter,.titlecaseLetter,.modifierLetter,.otherLetter,.decimalNumber:
   w.unicodeScalars.append(c);latin=(c.value>=65 && c.value<=90)||(c.value>=97 && c.value<=122)||((c.properties.name ?? "").contains("LATIN"))
  default:fin()}
 };fin();return words
}
private func paperSingleEdit(_ lhs:String,_ rhs:String)->Bool{
 let a=Array(lhs.utf8),b=Array(rhs.utf8)
 guard (5...32).contains(a.count),abs(a.count-b.count)<=1,a.allSatisfy({(97...122).contains($0)}),b.allSatisfy({(97...122).contains($0)}) else{return false}
 if a.count==b.count {let diff=a.indices.filter{a[$0] != b[$0]};return diff.count==1 || (diff.count==2 && diff[0]+1==diff[1] && a[diff[0]]==b[diff[1]] && a[diff[1]]==b[diff[0]])}
 let (s,l)=a.count<b.count ? (a,b):(b,a);let i=s.indices.first(where:{s[$0] != l[$0]}) ?? s.count
 return s[i...].elementsEqual(l[(i+1)...])
}
final class PaperSearchIndex:@unchecked Sendable{
 private struct Doc{let e:PaperAssetEntry,title:[String],t:Set<String>,m:Set<String>,c:Set<String>,p:Set<String>}
 private let items:[PaperAssetEntry],hints:PaperSearchHints,lock=NSLock();private var ready:[Doc]?
 init(_ items:[PaperAssetEntry],_ hints:PaperSearchHints){self.items=items;self.hints=hints}
 private func prepared()->[Doc]{
  lock.lock();let done=ready;lock.unlock();if let done{return done}
  var result=[Doc]();result.reserveCapacity(items.count)
  for e in items{if Task.isCancelled{return []}
   let t=paperWords(e.title),r=hints.rows[e.id];let terms=(r?.sha==e.sourceSHA256 && r?.category==e.category && r?.roles==e.roles) ? r?.terms ?? []:[]
   result.append(Doc(e:e,title:t,t:Set(t),m:Set(terms.flatMap(paperWords)),c:Set(paperWords(e.category)+e.roles.flatMap(paperWords)),p:Set(paperWords(e.sourceName)+paperWords(e.id))))
  };lock.lock();defer{lock.unlock()};if ready==nil{ready=result};return ready ?? []
 }
 func find(_ query:String,role:String?,category:String?)->[PaperAssetEntry]{
  guard query.utf16.count<=256 else{return []};let words=paperWords(query);guard !words.isEmpty,words.count<=32 else{return []}
  let needle=words.joined(separator:" ");var out=[(Int,Int,PaperAssetEntry)]()
  outer:for d in prepared(){if Task.isCancelled{return []};if let role,!d.e.roles.contains(role){continue};if let category,d.e.category != category{continue}
   var score=words==d.title ? 10000:(d.title.joined(separator:" ").contains(needle) ? 600:0),typo=false
   for k in words{let a=hints.aliases[k] ?? []
    if d.t.contains(k){score+=120}else if d.m.contains(k){score+=90}else if d.c.contains(k){score+=65}else if d.p.contains(k){score+=40}
    else if !a.isDisjoint(with:d.t){score+=65}else if !a.isDisjoint(with:d.m){score+=55}else if !a.isDisjoint(with:d.c){score+=45}
    else if k.unicodeScalars.count>=3 && (d.t.contains{$0.hasPrefix(k)} || d.m.contains{$0.hasPrefix(k)}){score+=25}
    else if !typo && (d.t.contains{paperSingleEdit(k,$0)} || d.m.contains{paperSingleEdit(k,$0)}){score+=10;typo=true}
    else{continue outer}
   };out.append((score,d.title.count,d.e))
  };return out.sorted{a,b in if a.0 != b.0{return a.0>b.0};if a.1 != b.1{return a.1<b.1};return a.2.id<b.2.id}.map{$0.2}
 }
}

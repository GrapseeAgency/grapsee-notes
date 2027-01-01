import Foundation
import NotesCore
// Expected fixture only. Execute the identical actual built-in profile saves
// used by PaperDrawingNativeFixture.presets; this is NOT native UI evidence.
var engine=DrawingEngine()
let known:[(String,String,String,Double,Double)]=[
    ("Botanical ink","advanced.paper-studio-pen","#1A8976",5,0.9),
    ("Pencil study","advanced.studio-pencil","#4A4658",4,1),
    ("Felt lettering","advanced.paper-felt-pen","#6923DA",7,0.9),
    ("Dry charcoal","advanced.charcoal-stick","#181434",12,0.8)
]
for (name,source,ink,size,opacity) in known{
    precondition(engine.selectAdvancedBrush(source,includeColor:true))
    var settings=engine.advancedBrushState.selectedProfile.settings;settings.size=size;settings.opacity=opacity
    precondition(engine.updateAdvancedBrushSettings(settings));engine.setBrush(color:ink)
    precondition(engine.saveAdvancedBrush(name,asNew:true,includeColor:true))
}
precondition(engine.advancedBrushState.custom.count==4)
let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys]
let profiles=try engine.advancedBrushState.custom.map{profile->[String:Any] in
    var value=try JSONSerialization.jsonObject(with:encoder.encode(profile)) as! [String:Any]
    precondition(value.removeValue(forKey:"id") != nil);return value
}
let data=try JSONSerialization.data(withJSONObject:profiles,options:[.sortedKeys]);FileHandle.standardOutput.write(data);print()

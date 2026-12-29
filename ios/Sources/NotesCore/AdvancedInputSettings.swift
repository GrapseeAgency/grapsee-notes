import Foundation

/// App-local gesture and calibration settings, not a claimed hardware driver.
public struct AdvancedInputSettings:Codable,Equatable,Sendable{
    public var pressureSensitivity:Double;public var minimumPressure:Double
    public var tiltSensitivity:Double;public var tiltRange:Double
    public var palmRejection:Bool;public var fingerDrawing:Bool
    public var twoFingerPan:Bool;public var pinchZoom:Bool;public var twoFingerRotate:Bool
    public var twoFingerTap:String;public var threeFingerTap:String
    public var pressureCurve:[Double];public var offsetX:Double;public var offsetY:Double
    public var threeFingerSwipe:String?;public var tiltEnabled:Bool?
    public var pressureEnabled:Bool?;public var pencilDoubleTap:String?;public var drawingHand:String?
    public var hasPaperInput:Bool{pressureEnabled != nil || pencilDoubleTap != nil || drawingHand != nil}
    public init(pressureSensitivity:Double=1,minimumPressure:Double=0,tiltSensitivity:Double=1,tiltRange:Double=1,palmRejection:Bool=true,fingerDrawing:Bool=true,twoFingerPan:Bool=true,pinchZoom:Bool=true,twoFingerRotate:Bool=false,twoFingerTap:String="undo",threeFingerTap:String="redo",pressureCurve:[Double]=[0,0.33,0.67,1],offsetX:Double=0,offsetY:Double=0,threeFingerSwipe:String?=nil,tiltEnabled:Bool?=nil,pressureEnabled:Bool?=nil,pencilDoubleTap:String?=nil,drawingHand:String?=nil){
        self.pressureSensitivity=pressureSensitivity;self.minimumPressure=minimumPressure;self.tiltSensitivity=tiltSensitivity;self.tiltRange=tiltRange
        self.palmRejection=palmRejection;self.fingerDrawing=fingerDrawing;self.twoFingerPan=twoFingerPan;self.pinchZoom=pinchZoom;self.twoFingerRotate=twoFingerRotate
        self.twoFingerTap=twoFingerTap;self.threeFingerTap=threeFingerTap;self.pressureCurve=pressureCurve;self.offsetX=offsetX;self.offsetY=offsetY
        self.threeFingerSwipe=threeFingerSwipe;self.tiltEnabled=tiltEnabled;self.pressureEnabled=pressureEnabled;self.pencilDoubleTap=pencilDoubleTap;self.drawingHand=drawingHand
    }
    /// Legacy and brand-new documents have no advanced settings record. Their
    /// effective policy must match the inspector without forcing a document edit.
    public static func rejectsPalms(_ stored:Self?)->Bool{stored?.palmRejection ?? true}
    public static let taps:Set<String> = ["none","undo","redo","fit"]
    public static let swipes:Set<String> = ["none","undo","redo","switch-tool"]
    public static let pencilTaps:Set<String> = ["none","eraser","undo","redo"]
    public static let hands:Set<String> = ["left","right"]
    public var isValid:Bool{
        (0.25...2).contains(pressureSensitivity)&&(0...1).contains(minimumPressure)&&(0.25...2).contains(tiltSensitivity)&&(0.1...1).contains(tiltRange) &&
        pressureCurve.count==4&&pressureCurve.allSatisfy{(0...1).contains($0)}&&zip(pressureCurve,pressureCurve.dropFirst()).allSatisfy{$0.0 <= $0.1} &&
        (-64...64).contains(offsetX)&&(-64...64).contains(offsetY)&&Self.taps.contains(twoFingerTap)&&Self.taps.contains(threeFingerTap)&&(threeFingerSwipe.map{Self.swipes.contains($0)} ?? true) &&
        (pencilDoubleTap.map{Self.pencilTaps.contains($0)} ?? true) && (drawingHand.map{Self.hands.contains($0)} ?? true)
    }
    public func calibrated(_ point:DrawingPoint,width:Int,height:Int,stylus:Bool)->DrawingPoint{
        guard stylus,isValid,width>0,height>0 else{return point}
        let p=min(1,max(0,point.pressure*pressureSensitivity)),pos=p*3,i=min(2,max(0,Int(floor(pos))))
        let mapped=pressureCurve[i]+(pressureCurve[i+1]-pressureCurve[i])*(pos-Double(i))
        var q=point
        q.x=min(1,max(0,point.x+offsetX/Double(width)));q.y=min(1,max(0,point.y+offsetY/Double(height)))
        q.pressure=pressureEnabled==false ? 1:minimumPressure+(1-minimumPressure)*mapped;q.tilt=tiltEnabled==false ? 0:min(1,max(0,point.tilt*tiltSensitivity/tiltRange))
        return q
    }
}

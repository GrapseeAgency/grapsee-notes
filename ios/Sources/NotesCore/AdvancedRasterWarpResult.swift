import Foundation
/// Immutable compare-and-swap receipt for exactly the selected image object.
public struct AdvancedRasterWarpResult:Equatable,Sendable{
    public let objectId:String
    public let original:DrawingObject
    public let pngBase64:String
    public init(objectId:String,original:DrawingObject,pngBase64:String){self.objectId=objectId;self.original=original;self.pngBase64=pngBase64}
}

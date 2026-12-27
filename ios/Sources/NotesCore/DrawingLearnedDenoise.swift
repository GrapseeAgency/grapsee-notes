import Foundation

/// Actual supervised small offline learned residual denoiser. Identical Q12
/// model and fixed-point inference to Android; original synthetic examples,
/// no network, external model runtime, semantic generation or resizing.
public enum DrawingLearnedDenoise {
    private static let q:Int64=4096
    private static let w1:[Int]=[246,466,-398,174,303,-292,-162,-394,-9,-170,-276,-221,-2428,-2224,-667,-1740,1791,-1793,-2562,3549,1972,-2066,2171,2081,-1951,2856,-1008,1144,996,-674,1568,1146,-950,1291,1951,-480,-1880,-459,2040,-831,-2080,522,2051,-2409,-1350,-1042,1202,1160,1733,-1561,221,-206,597,325,1740,523,-1853,579,-858,-808,115,-895,-1160,-2452,-28,538,1288,-279,752,1245,168,-2549,15,381,452,528,73,-505,-1100,-269,-540,353,29,657,-1591,-27,1502,-968,900,1789,-1910,-1718,-1390,-225,-1836,-1235]
    private static let b1:[Int]=[-250,-691,-326,885,403,120,912,-72,732,371,-177,941]
    private static let w2:[Int]=[-2172,2834,-558,-1411,1457,-455,1119,-682,-1415,-341,2285,1265]
    private static let b2: Int64 = -87
    private static func div(_ n:Int64,_ d:Int64)->Int64{n>=0 ? (n+d/2)/d : -((-n+d/2)/d)}
    public static func apply(pixels:inout [UInt32],width:Int,height:Int,amount:Double)->Bool{
        guard (1...2048).contains(width),(1...2048).contains(height),pixels.count==width*height,amount.isFinite,amount>0,amount<=1 else{return false}
        let strength=Int64(amount*1024+0.5);guard strength>0 else{return false}
        // Explicit integer intermediates avoid older Swift solver timeout.
        // Unchanged exact Q12 inference and 8-bit luminance coefficients.
        var luma = [UInt8](repeating: 0, count: pixels.count)
        for i in pixels.indices {
            let argb: UInt32 = pixels[i]
            let red: Int = Int((argb >> 16) & UInt32(255))
            let green: Int = Int((argb >> 8) & UInt32(255))
            let blue: Int = Int(argb & UInt32(255))
            let weightedRed: Int = red * 77
            let weightedGreen: Int = green * 150
            let weightedBlue: Int = blue * 29
            let weighted: Int = weightedRed + weightedGreen + weightedBlue + 128
            luma[i] = UInt8(weighted >> 8)
        }
        var sort=[Int](repeating:0,count:9),changed=false
        func at(_ i:Int)->Int{Int(luma[i])}
        for y in 0..<height{
            let above=max(0,y-1)*width,row=y*width,below=min(height-1,y+1)*width
            for x in 0..<width{
                let lx=max(0,x-1),rx=min(width-1,x+1),i=row+x,original=pixels[row+x],op=Int(pixels[row+x]>>24)
                if op==0{continue}
                let aa=Int(pixels[row+lx]>>24),ab=Int(pixels[row+rx]>>24),ac=Int(pixels[above+x]>>24),ad=Int(pixels[below+x]>>24)
                let ae=Int(pixels[above+lx]>>24),af=Int(pixels[above+rx]>>24),ag=Int(pixels[below+lx]>>24),ah=Int(pixels[below+rx]>>24)
                if abs(aa-op)>32||abs(ab-op)>32||abs(ac-op)>32||abs(ad-op)>32||abs(ae-op)>32||abs(af-op)>32||abs(ag-op)>32||abs(ah-op)>32{continue}
                let c=at(i),l=at(row+lx),r=at(row+rx),u=at(above+x),d=at(below+x),a=at(above+lx),b=at(above+rx),e=at(below+lx),f=at(below+rx)
                sort[0]=a;sort[1]=u;sort[2]=b;sort[3]=l;sort[4]=c;sort[5]=r;sort[6]=e;sort[7]=d;sort[8]=f
                for k in 1...8{let v=sort[k];var j=k;while j>0&&sort[j-1]>v{sort[j]=sort[j-1];j-=1};sort[j]=v}
                let x0=c-128,x1=(l+r+1)/2-c,x2=(u+d+1)/2-c,x3=(a+b+e+f+2)/4-c
                let x4=sort[4]-c,x5=abs(l-r),x6=abs(u-d),x7=sort[8]-sort[0]
                var out=b2*q
                for k in 0..<12{
                    let left=b1[k]*255+x0*w1[k]+x1*w1[12+k]+x2*w1[24+k]+x3*w1[36+k]
                    let right=x4*w1[48+k]+x5*w1[60+k]+x6*w1[72+k]+x7*w1[84+k]
                    let h=max(0,div(Int64(left+right),255));out+=h*Int64(w2[k])
                }
                let raw=max(-64,min(64,div(out*255,q*q)))
                let delta=Int(div(raw*strength,1024))
                if delta==0{continue}
                let red=max(0,min(255,Int((original>>16)&255)+delta))
                let green=max(0,min(255,Int((original>>8)&255)+delta))
                let blue=max(0,min(255,Int(original&255)+delta))
                let updated=(UInt32(op)<<24)|(UInt32(red)<<16)|(UInt32(green)<<8)|UInt32(blue)
                if updated != original{pixels[i]=updated;changed=true}
            }
        }
        return changed
    }
}

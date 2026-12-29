// SPDX-License-Identifier: Apache-2.0
import CoreGraphics
import Foundation

// Replay the subset emitted by NativeEMF as a nonzero-only GDI reader. Walk
// embedded EMF+ records by their sizes, never by searching arbitrary point data.
struct EMFChecks {
    var fills = [(color:Int,path:CGPath)]()
    var plusColors = [Int]()

    init(_ data:Data) throws {
        func point(_ offset:Int) throws -> CGPoint {
            func value(_ i:Int) throws -> CGFloat {
                CGFloat(Int32(truncatingIfNeeded:try data.integer(i,4)))/100
            }
            return try CGPoint(x:value(offset),y:value(offset+4))
        }
        var i = 0, color = 0, path = CGMutablePath(), continuing = false
        while i < data.count {
            let type = try data.integer(i,4), size = try data.integer(i+4,4)
            try require(size >= 8 && size%4 == 0 && size <= data.count-i,"Invalid EMF record size")
            switch type {
            case 67: throw ChemOfficeError("EMR_SELECTCLIPPATH in resolved EMF")
            case 19: try require(try data.integer(i+8,4) == 2,"GDI still depends on ALTERNATE")
            case 39: color = try data.integer(i+16,4)
            case 59: path = CGMutablePath()
            case 27: path.move(to:try point(i+8))
            case 54: path.addLine(to:try point(i+8))
            case 5: try path.addCurve(to:point(i+44),control1:point(i+28),control2:point(i+36))
            case 61: path.closeSubpath()
            case 62: fills.append((color,path))
            case 70:
                try require(try data.integer(i+12,4) == 0x2b464d45,"Missing EMF+ signature")
                var j = i+16
                while j < i+size {
                    let code = try data.integer(j,2), flags = try data.integer(j+2,2), length = try data.integer(j+4,4)
                    try require(length >= 12 && length%4 == 0 && length <= i+size-j,"Invalid EMF+ record size")
                    if code == 0x4033 { throw ChemOfficeError("EmfPlusSetClipPath in resolved EMF") }
                    if code == 0x4008 {
                        let more = flags & 0x8000 != 0
                        if !continuing {
                            try require(try data.integer(j+(more ? 24 : 20),4) == 0,"Nonzero EMF+ PathFlags")
                        }
                        continuing = more
                    }
                    if code == 0x4014 { plusColors.append(try data.integer(j+12,4)) }
                    j += length
                }
            default: break
            }
            i += size
        }
        try require(!continuing && !fills.isEmpty && plusColors.count == fills.count,"Incomplete dual EMF")
    }
}

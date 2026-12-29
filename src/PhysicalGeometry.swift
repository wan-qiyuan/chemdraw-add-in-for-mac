// SPDX-License-Identifier: Apache-2.0
import Foundation

enum PhysicalGeometry {
    static func ptToTwips(_ pt:Double) -> Int { Int((pt*20).rounded()) }
    static func ptToEMU(_ pt:Double) -> Int { Int((pt*12700).rounded()) }
    static func ptToHimetric(_ pt:Double) -> Int { Int((pt*2540/72).rounded()) }

    private static func valid(_ size:CGSize) -> Bool {
        [size.width,size.height].allSatisfy { $0.isFinite && $0 > 0 }
    }
    private static func size(_ width:Double,_ height:Double) -> CGSize? {
        let result = CGSize(width:width,height:height)
        return valid(result) ? result : nil
    }
    private static func signed(_ data:Data,_ offset:Int) throws -> Double {
        Double(Int32(truncatingIfNeeded:try data.integer(offset,4)))
    }
    // A ChemDraw zoom or window resize can change document-level CDX view
    // properties. Never ignore a drawing bounding box, style or child object.
    static func sameDrawing(_ a:Data,_ b:Data) -> Bool {
        if a == b { return true }
        guard a.count == b.count, a.starts(with:"VjCD0100".utf8),
              (try? a.integer(22,2)) == 0x8000, a.prefix(28) == b.prefix(28) else { return false }
        var offset = 28
        do {
            while offset+2 <= a.count {
                let tag = try a.integer(offset,2)
                if tag == 0 || tag >= 0x8000 { return a[offset...] == b[offset...] }
                let start = offset
                var length = try a.integer(offset+2,2)
                offset += 4
                if length == 0xffff { length = try a.integer(offset,4); offset += 4 }
                guard length <= a.count-offset, a[start..<offset] == b[start..<offset] else { return false }
                let view = (tag == 0x080e && length == 2) || ((tag == 0x0901 || tag == 0x0902) && length == 8)
                if !view && a[offset..<offset+length] != b[offset..<offset+length] { return false }
                offset += length
            }
        } catch { return false }
        return false
    }
    // Only inspect document properties. A page, atom or fragment may have
    // its own bounding box, unrelated to the complete drawing.
    static func cdx(_ data:Data) -> CGSize? {
        guard data.starts(with:"VjCD0100".utf8), (try? data.integer(22,2)) == 0x8000 else { return nil }
        var offset = 28
        do {
            while offset+4 <= data.count {
                let tag = try data.integer(offset,2)
                guard tag > 0 && tag < 0x8000 else { return nil }
                var length = try data.integer(offset+2,2)
                offset += 4
                if length == 0xffff { length = try data.integer(offset,4); offset += 4 }
                guard length <= data.count-offset else { return nil }
                if tag == 0x0204 && length == 16 {
                    // CDX rectangles are top, left, bottom, right in signed 16.16 points.
                    return try size((signed(data,offset+12)-signed(data,offset+4))/65536,
                                    (signed(data,offset+8)-signed(data,offset))/65536)
                }
                offset += length
            }
        } catch { return nil }
        return nil
    }
    static func emf(_ data:Data) -> CGSize? {
        do {
            guard data.count >= 88, try data.integer(0,4) == 1,
                  (88...data.count).contains(try data.integer(4,4)),
                  try data.integer(40,4) == 0x464d4520, try data.integer(48,4) == data.count else { return nil }
            return try size((signed(data,32)-signed(data,24))*72/2540,
                            (signed(data,36)-signed(data,28))*72/2540)
        } catch { return nil }
    }
    static func wordOriginal(_ object:XMLElement) -> CGSize? {
        guard let w = Int32(localAttribute(object,"dxaOrig")), let h = Int32(localAttribute(object,"dyaOrig")) else { return nil }
        return size(Double(w)/20,Double(h)/20)
    }
    static func olePres(_ data:Data) -> CGSize? {
        // The former Mac DIB writer stored pixel counts here.
        guard data.count >= 40, (try? data.integer(0,4)) == 0xffffffff,
              let format = try? data.integer(4,4), [3,14].contains(format),
              (try? data.integer(8,4)) == 4 else { return nil }
        return try? size(signed(data,28)*72/2540,signed(data,32)*72/2540)
    }
    private static func scaled(_ size:CGSize,_ scale:Double) -> CGSize {
        CGSize(width:size.width*scale,height:size.height*scale)
    }
    static func wordPaste(_ intrinsic:CGSize,pageContentWidthPt:Double = 415.3) -> CGSize {
        scaled(intrinsic,min(1,pageContentWidthPt/intrinsic.width))
    }
    static func powerPointPaste(_ intrinsic:CGSize,safeEMU:CGSize = CGSize(width:9144000,height:5143500)) -> CGSize {
        scaled(intrinsic,min(1,safeEMU.width/12700/intrinsic.width,safeEMU.height/12700/intrinsic.height))
    }
    static func edit(oldDisplayPt:CGSize,oldIntrinsicPt:CGSize?,newIntrinsicPt:CGSize) -> (displayPt:CGSize,anisotropic:Bool) {
        var scale = 1.0, anisotropic = false
        if let old = oldIntrinsicPt, valid(old), valid(oldDisplayPt) {
            let sx = oldDisplayPt.width/old.width, sy = oldDisplayPt.height/old.height
            anisotropic = abs(sx-sy)/max(sx,sy) > 0.02
            // A round trip through the EMF frame rounds to 0.01 mm. Avoid
            // compounding that rounding on each save of an unchanged canvas.
            let sameWidth = abs(old.width-newIntrinsicPt.width) <= 0.5*72/2540
            let anchored = sameWidth ? oldDisplayPt.width/newIntrinsicPt.width : sx
            if anchored.isFinite && anchored > 0 { scale = anchored }
        }
        return (scaled(newIntrinsicPt,min(scale,2000/max(newIntrinsicPt.width,newIntrinsicPt.height))),anisotropic)
    }
}

// SPDX-License-Identifier: Apache-2.0
import Foundation

extension CompoundFile {
    private static func entry(_ name:String,root:Bool = false) -> Data {
        var record = Data(count:128)
        let text = name.data(using:.utf16LittleEndian)!
        record.replaceSubrange(0..<text.count,with:text)
        record.putLE(text.count+2,at:64,count:2)
        record[66] = root ? 5 : 2
        record[67] = 1
        for offset in [68,72,76] { record.putLE(Self.free,at:offset) }
        record.putLE(Self.end,at:116)
        return record
    }

    init(chemDrawClassID:Data) {
        var header = Data(count:512)
        header.replaceSubrange(0..<8,with:[0xd0,0xcf,0x11,0xe0,0xa1,0xb1,0x1a,0xe1])
        for (offset,value) in [(24,0x3e),(26,3),(28,0xfffe),(30,9),(32,6)] { header.putLE(value,at:offset,count:2) }
        header.putLE(4096,at:56)
        var root = Self.entry("Root Entry",root:true)
        root.replaceSubrange(80..<96,with:chemDrawClassID)
        bytes = header; sectorSize = 512; directories = [root]
        fat = []; miniFat = []; miniStream = Data()
    }

    func stream(_ name:String) throws -> Data? {
        try rootStreams()[name].map { try read($0) }
    }

    func updating(_ values:[String:Data]) throws -> Data {
        var children = try rootChildren(), records = directories, changes = [Int:Data]()
        for name in values.keys.sorted() {
            if children[name] == nil {
                try require(name.utf16.count <= 31,L("ole.storage"))
                children[name] = records.count
                records.append(Self.entry(name))
            }
            let i = children[name]!
            try require(records[i][66] == 2,L("ole.storage"))
            changes[i] = values[name]
        }
        if records.count != directories.count {
            // MS-CFB orders siblings by UTF-16 length then uppercase code units.
            // Rebalance only root siblings, retaining nested storages and stream IDs.
            let ids = children.keys.sorted {
                if $0.utf16.count != $1.utf16.count { return $0.utf16.count < $1.utf16.count }
                return $0.uppercased().utf16.lexicographicallyPrecedes($1.uppercased().utf16)
            }.map { children[$0]! }
            let deepest = Int.bitWidth - ids.count.leadingZeroBitCount - 1
            func tree(_ range:Range<Int>,_ depth:Int) -> Int {
                if range.isEmpty { return Self.free }
                let mid = range.lowerBound + range.count/2, i = ids[mid]
                let left = tree(range.lowerBound..<mid,depth+1), right = tree(mid+1..<range.upperBound,depth+1)
                records[i][67] = depth > 0 && depth == deepest ? 0 : 1
                records[i].putLE(left,at:68); records[i].putLE(right,at:72)
                return i
            }
            let top = tree(ids.indices,0)
            records[0].putLE(top,at:76)
            while records.count % 4 != 0 { records.append(Data(count:128)) }
        }
        return try replacing(changes,directory:records)
    }

    func powerPointPreview() throws -> WindowsPreview? {
        guard let pres = try stream("\u{2}OlePres000"), let size = PhysicalGeometry.olePres(pres),
              try pres.integer(4,4) == 14, try pres.integer(36,4) == pres.count-40 else { return nil }
        let payload = Data(pres.dropFirst(40))
        let emf = ChemDrawOLE.unwrapWMFC(payload) ?? payload
        guard PhysicalGeometry.emf(emf) == size else { return nil }
        return WindowsPreview(emf:emf,intrinsicPt:size)
    }

    func intrinsicPt() throws -> CGSize? {
        if let print = try stream("\u{3}EPRINT"), let size = PhysicalGeometry.emf(print) { return size }
        if let pres = try stream("\u{2}OlePres000"), let size = PhysicalGeometry.olePres(pres) { return size }
        return try PhysicalGeometry.cdx(chemdrawSource())
    }
}

extension ChemDrawOLE {
    static let windowsProgramID = "ChemDraw_x64.Document.6.0"
    static var svgPreview:Bool { ProcessInfo.processInfo.environment["CFM_PPT_PREVIEW"] == "svg" }
    static var windowsCompObj:Data {
        var comp = Data([1,0,0xfe,0xff,3,10,0,0,0xff,0xff,0xff,0xff])+classID
        for text in ["CS ChemDraw 64-bit Drawing","ChemDraw Interchange Format",windowsProgramID] {
            comp.appendLE(text.utf8.count+1); comp.append(contentsOf:text.utf8); comp.append(0)
        }
        comp.appendLE(0x71b239f4); comp.append(Data(count:12))
        return comp
    }

    static func profile(source:Data,original:Data?,updates:[String:Data],defaults:[String:Data] = [:],refresh:[String:Data] = [:]) throws -> Data {
        try validateSource(source)
        try require(source.starts(with:"VjCD0100".utf8),L("ole.cdx"))
        let storage = try original.map { try CompoundFile($0) } ?? CompoundFile(chemDrawClassID:classID)
        if original != nil { _ = try storage.chemdrawSource() }
        let streams = try storage.rootStreams()
        var values = updates
        for (key,data) in defaults where streams[key] == nil { values[key] = data }
        for (key,data) in refresh where streams[key] != nil { values[key] = data }
        values["CONTENTS"] = source
        if original == nil { values["\u{1}CompObj"] = windowsCompObj }
        if streams["\u{1}Ole"] == nil { values["\u{1}Ole"] = Data([1,0,0,2])+Data(count:16) }
        let result = try storage.updating(values)
        try require(try CompoundFile(result).chemdrawSource() == source,L("ole.storage"))
        return result
    }

    static func createWord(source:Data,emf:Data,original:Data? = nil) throws -> Data {
        try require(PhysicalGeometry.emf(emf) != nil,L("ole.storage"))
        return try profile(source:source,original:original,updates:["\u{3}EPRINT":emf],
                           defaults:["\u{3}ObjInfo":Data([0,0,3,0,13,0])])
    }

    static func wrapEMFAsWMFC(_ emf:Data,widthHimetric:Int,heightHimetric:Int) -> Data {
        var recs = Data(), maxWords = 3
        func addRecord(_ function:Int,_ payload:Data) {
            let words = 3 + payload.count/2
            maxWords = max(maxWords,words)
            recs.appendLE(words); recs.appendLE(function,count:2); recs.append(payload)
        }
        var mode = Data(); mode.appendLE(8,count:2); addRecord(0x0103,mode)
        var org = Data(); org.appendLE(0,count:2); org.appendLE(0,count:2); addRecord(0x020B,org)
        var ext = Data(); ext.appendLE(min(32767,max(1,heightHimetric)),count:2); ext.appendLE(min(32767,max(1,widthHimetric)),count:2); addRecord(0x020C,ext)
        var padded = emf; if padded.count % 2 != 0 { padded.append(0) }
        var checksum:UInt16 = 0
        padded.withUnsafeBytes { raw in
            for i in stride(from:0,to:raw.count,by:2) {
                checksum ^= UInt16(raw[i]) | (UInt16(raw[i+1]) << 8)
            }
        }
        let chunkMax = 8192, total = padded.count
        let chunkCount = max(1,(total + chunkMax - 1)/chunkMax)
        var remaining = total
        for index in 0..<chunkCount {
            let start = index * chunkMax, end = min(total,start + chunkMax)
            let chunk = padded.subdata(in:start..<end)
            remaining -= chunk.count
            var comment = Data("WMFC".utf8)
            comment.appendLE(1); comment.appendLE(0x00010000)
            comment.appendLE(index == 0 ? Int(checksum) : 0,count:2)
            comment.appendLE(0); comment.appendLE(chunkCount); comment.appendLE(chunk.count)
            comment.appendLE(remaining); comment.appendLE(total); comment.append(chunk)
            var esc = Data(); esc.appendLE(0x000F,count:2); esc.appendLE(comment.count,count:2); esc.append(comment)
            addRecord(0x0626,esc)
        }
        addRecord(0x0000,Data())
        var header = Data()
        header.appendLE(1,count:2); header.appendLE(9,count:2); header.appendLE(0x0300,count:2)
        header.appendLE(9 + recs.count/2); header.appendLE(0,count:2); header.appendLE(maxWords); header.appendLE(0,count:2)
        return header + recs
    }

    static func unwrapWMFC(_ wmf:Data) -> Data? {
        guard wmf.count >= 24, (try? wmf.integer(0,2)) == 1, (try? wmf.integer(2,2)) == 9 else { return nil }
        var pos = 18, out = Data(), expectedTotal = 0
        while pos + 6 <= wmf.count {
            guard let words = try? wmf.integer(pos,4), let fn = try? wmf.integer(pos+4,2), words >= 3 else { break }
            let size = words * 2
            guard pos + size <= wmf.count else { break }
            if fn == 0x0626, size >= 44, (try? wmf.integer(pos+6,2)) == 0x000F,
               wmf.subdata(in:pos+10..<pos+14) == Data("WMFC".utf8) {
                guard let chunkLen = try? wmf.integer(pos+32,4), let total = try? wmf.integer(pos+40,4),
                      pos + 44 + chunkLen <= pos + size else { return nil }
                expectedTotal = total
                out.append(wmf.subdata(in:pos+44..<pos+44+chunkLen))
            }
            pos += size
            if fn == 0 { break }
        }
        guard !out.isEmpty, expectedTotal > 0, out.count >= expectedTotal else { return nil }
        return Data(out.prefix(expectedTotal))
    }

    static func createPowerPoint(source:Data,emf:Data,widthPt:Double,heightPt:Double,original:Data? = nil) throws -> Data {
        guard let frame = PhysicalGeometry.emf(emf), abs(frame.width-widthPt) < 0.015,
              abs(frame.height-heightPt) < 0.015 else { throw ChemOfficeError(L("ole.storage")) }
        func presentation(_ format:Int,_ w:Int,_ h:Int,_ payload:Data) -> Data {
            var data = Data()
            for n in [0xffffffff,format,4,1,0xffffffff,2,0,w,h,payload.count] { data.appendLE(n) }
            data.append(payload)
            return data
        }
        let wHm = PhysicalGeometry.ptToHimetric(widthPt), hHm = PhysicalGeometry.ptToHimetric(heightPt)
        let wmfPayload = wrapEMFAsWMFC(emf,widthHimetric:wHm,heightHimetric:hHm)
        let primary = presentation(14,wHm,hHm,wmfPayload)
        let updates = ["\u{2}OlePres000":primary,"\u{2}OlePres001":presentation(3,0,0,Data())]
        return try profile(source:source,original:original,updates:updates,refresh:["\u{3}EPRINT":emf])
    }
}

struct WindowsPreview {
    let emf:Data
    let intrinsicPt:CGSize

    func object(host:String,source:Data,original:Data? = nil) throws -> Data {
        if host == "word" { return try ChemDrawOLE.createWord(source:source,emf:emf,original:original) }
        return try ChemDrawOLE.createPowerPoint(source:source,emf:emf,widthPt:intrinsicPt.width,heightPt:intrinsicPt.height,original:original)
    }
}

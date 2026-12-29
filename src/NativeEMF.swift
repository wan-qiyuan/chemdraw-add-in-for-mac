// SPDX-License-Identifier: Apache-2.0
import CoreGraphics
import Foundation

public enum EMFMode { case classicGDI, dual }

public struct EMFOutput {
    public let data: Data
    public let widthPt, heightPt: Double
    public let hasAlpha: Bool
}

private struct EMFError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
    init(_ message: String) { self.message = message }
}

extension Data {
    fileprivate mutating func word(_ value: Int) {
        var bits = UInt32(truncatingIfNeeded: value).littleEndian
        Swift.withUnsafeBytes(of: &bits) { append(contentsOf: $0) }
    }
    fileprivate mutating func words(_ values: [Int]) {
        for value in values { word(value) }
    }
}

extension VectorRGBA {
    fileprivate func byte(_ v: CGFloat) -> Int { Int((v * 255).rounded()) }
    fileprivate var argb: Int { byte(a) << 24 | byte(r) << 16 | byte(g) << 8 | byte(b) }
    fileprivate var colorRef: Int {
        func white(_ v: CGFloat) -> Int { byte(1 - a * (1 - v)) }
        return white(r) | white(g) << 8 | white(b) << 16
    }
}

// Store the same cubic control points for both players. Quantize only at GDI emission.
private struct EMFPath {
    var points = [CGPoint]()
    var types = [UInt8]()
    let rule: VectorFillRule
    let bounds: [Int]

    init(_ path: CGPath, _ rule: VectorFillRule) throws {
        self.rule = rule
        var points = [CGPoint]()
        var types = [UInt8]()
        var current = CGPoint.zero
        var start = CGPoint.zero
        func add(_ p: CGPoint, _ type: UInt8) {
            points.append(CGPoint(x: p.x * 100, y: p.y * 100))
            types.append(type)
            current = p
        }
        path.applyWithBlock { pointer in
            let e = pointer.pointee
            let p = e.points
            switch e.type {
            case .moveToPoint:
                start = p[0]
                add(start, 0)
            case .addLineToPoint: add(p[0], 1)
            case .addQuadCurveToPoint:
                func control(_ end: CGPoint) -> CGPoint {
                    CGPoint(x: (end.x + 2 * p[0].x) / 3, y: (end.y + 2 * p[0].y) / 3)
                }
                add(control(current), 3)
                add(control(p[1]), 3)
                add(p[1], 3)
            case .addCurveToPoint:
                add(p[0], 3)
                add(p[1], 3)
                add(p[2], 3)
            case .closeSubpath:
                if !types.isEmpty { types[types.count - 1] |= 0x80 }
                current = start
            @unknown default: break
            }
        }
        guard points.allSatisfy({ abs($0.x) <= CGFloat(Int32.max) && abs($0.y) <= CGFloat(Int32.max) })
        else { throw EMFError("Path exceeds the signed 32-bit EMF coordinate range") }
        self.points = points
        self.types = types
        let box = path.boundingBoxOfPath
        bounds =
            points.isEmpty
            ? [0, 0, 0, 0]
            : [
                Int(floor(box.minX * 100)), Int(floor(box.minY * 100)),
                Int(ceil(box.maxX * 100)), Int(ceil(box.maxY * 100)),
            ]
    }
}

private struct EMFWriter {
    var body = Data()
    var records = 0

    mutating func record(_ type: Int, _ fields: [Int] = [], payload: Data = Data()) {
        body.words([type, 8 + 4 * fields.count + payload.count])
        body.words(fields)
        body.append(payload)
        records += 1
    }

    mutating func path(_ path: EMFPath) {
        record(19, [path.rule == .evenOdd ? 1 : 2])  // SETPOLYFILLMODE
        record(59)  // BEGINPATH
        var i = 0
        while i < path.points.count {
            let type = path.types[i] & 0x7f
            let count = type == 3 ? 3 : 1
            var fields = type == 3 ? path.bounds + [3] : []
            for p in path.points[i..<i + count] {
                fields += [Int(p.x.rounded()), Int(p.y.rounded())]
            }
            record(type == 3 ? 5 : type == 0 ? 27 : 54, fields)
            i += count
            if path.types[i - 1] & 0x80 != 0 { record(61) }
        }
        record(60)
    }

    mutating func fill(_ geometry: EMFPath, _ color: VectorRGBA, _ clips: [EMFPath]) {
        if !clips.isEmpty { record(33) }
        for clip in clips {
            path(clip)
            record(67, [1])  // SELECTCLIPPATH, RGN_AND
        }
        record(39, [1, 0, color.colorRef, 0])
        record(37, [1])
        record(37, [0x8000_0008])
        path(geometry)
        record(62, geometry.bounds)
        record(37, [0x8000_0000])
        record(40, [1])
        if !clips.isEmpty { record(34, [-1]) }
    }

    mutating func comment(_ payload: Data) {
        record(70, [payload.count + 4, 0x2b46_4d45], payload: payload)
    }
}

private struct PlusWriter {
    static let version = 0xdbc0_1002
    var output = EMFWriter()
    var pending = Data()

    mutating func flush() {
        if !pending.isEmpty {
            output.comment(pending)
            pending.removeAll(keepingCapacity: true)
        }
    }
    mutating func record(_ type: Int, _ flags: Int = 0, _ fields: [Int] = [], payload: Data = Data()) {
        let size = 12 + fields.count * 4 + payload.count
        if pending.count + size + 16 >= 65536 { flush() }
        pending.words([type | flags << 16, size, size - 12])
        pending.words(fields)
        pending.append(payload)
    }
    mutating func begin() {
        record(0x4001, 1, [Self.version, 1, 7200, 7200])
        flush()
        record(0x401e, (2 << 1) | 1)  // HighQuality smoothing, antialias enabled
        record(0x4022, 2)
        record(0x4023, 0)
        record(0x4024, 2)
        record(0x4030, 2, [Int(Float(1).bitPattern)])
    }
    mutating func object(_ path: EMFPath) {
        var data = Data()
        // Uncompressed PointF, no RLE, reserved bits clear.
        data.words([Self.version, path.points.count, 0])
        for p in path.points {
            data.words([Int(Float(p.x).bitPattern), Int(Float(p.y).bitPattern)])
        }
        data.append(contentsOf: path.types)
        while data.count % 4 != 0 { data.append(0) }
        // Continue oversized objects, never split a record between comments.
        var offset = 0
        while data.count - offset > 65500 {
            record(0x4008, 0x8300, [data.count], payload: data.subdata(in: offset..<offset + 65500))
            offset += 65500
        }
        record(0x4008, 0x0300, payload: data.subdata(in: offset..<data.count))
    }
    mutating func fill(_ path: EMFPath, _ color: VectorRGBA, _ clips: [EMFPath]) {
        if !clips.isEmpty { record(0x4025, 0, [0]) }
        for clip in clips {
            object(clip)
            record(0x4033, 0x0100)  // Intersect with path object 0
        }
        object(path)
        record(0x4014, 0x8000, [color.argb])
        if !clips.isEmpty { record(0x4026, 0, [0]) }
    }
}

public enum NativeEMF {
    public static func encode(scene: VectorScene, mode: EMFMode = .dual) throws -> EMFOutput {
        let w = scene.boundsPt.size.width
        let h = scene.boundsPt.size.height
        guard scene.boundsPt.origin == .zero,
            [w, h].allSatisfy({ $0 * 100 <= CGFloat(Int32.max) && $0 * 2540 / 72 >= 0.5 })
        else { throw EMFError("Invalid EMF canvas size or origin") }
        let units = [w, h].map { Int(($0 * 100).rounded()) }
        let frame = [w, h].map { Int(($0 * 2540 / 72).rounded()) }
        var gdi = EMFWriter()
        var plus = PlusWriter()
        if mode == .dual { plus.begin() }
        gdi.record(17, [8])
        gdi.record(10, [0, 0])
        gdi.record(9, units)
        gdi.record(12, [0, 0])
        gdi.record(11, units)
        var alpha = scene.hasTranslucentOps
        for op in scene.ops {
            guard case let .path(path, fill, rule, stroke, style, clips) = op else {
                throw EMFError(
                    "Embedded PNG images require STRETCHDIBITS and are unsupported by the vector encoder")
            }
            if clips.contains(where: { $0.path.isEmpty }) { continue }
            // Mac Office reduces SELECTCLIPPATH to a rectangle and can ignore
            // ALTERNATE. Both players must receive the actual painted contours.
            let masks: [EMFPath]
            if #available(macOS 13.0, *) { masks = [] }
            else { masks = try clips.map { try EMFPath(closeOpenSubpaths($0.path), $0.fillRule) } }
            func paint(_ source: CGPath, _ color: VectorRGBA, _ rule: VectorFillRule) throws {
                guard !source.isEmpty, color.a > 0 else { return }
                let geometry: EMFPath
                if #available(macOS 13.0, *) {
                    let resolved = resolvedFill(source, rule: rule, clips: clips)
                    guard !resolved.isEmpty else { return }
                    geometry = try EMFPath(resolved, .nonzero)
                } else {
                    geometry = try EMFPath(closeOpenSubpaths(source), rule)
                }
                alpha = alpha || color.a < 1
                gdi.fill(geometry, color, masks)
                if mode == .dual { plus.fill(geometry, color, masks) }
            }
            if let fill { try paint(path, fill, rule) }
            if let stroke {
                guard let style, style.width.isFinite, style.miterLimit.isFinite, style.dashPhase.isFinite,
                    style.dashLengths.allSatisfy({ $0.isFinite && $0 >= 0 }),
                    style.dashLengths.isEmpty || style.dashLengths.contains(where: { $0 > 0 })
                else { throw EMFError("Missing or invalid stroke style") }
                try paint(style.outline(path), stroke, .nonzero)
            }
        }
        if mode == .dual {
            plus.flush()
            // Plus readers skip the fallback until the Plus EOF. Never request a GDI DC.
            plus.record(0x4002)
            gdi.comment(plus.pending)
        }
        gdi.record(14, [0, 16, 20])
        let bytes = 108 + plus.output.body.count + gdi.body.count
        guard bytes <= Int(UInt32.max) else { throw EMFError("EMF exceeds 4 GB") }
        var data = Data()
        data.words([1, 108, 0, 0] + units + [0, 0] + frame)
        data.words([0x464d_4520, 0x10000, bytes, 1 + plus.output.records + gdi.records, 2, 0, 0, 0])
        // 72,000 device pixels over 254 mm = 7,200 dpi = 100 units per point.
        data.words([72000, 72000, 254, 254, 0, 0, 0, 254000, 254000])
        data.append(plus.output.body)
        data.append(gdi.body)
        return EMFOutput(data: data, widthPt: w, heightPt: h, hasAlpha: alpha)
    }
}

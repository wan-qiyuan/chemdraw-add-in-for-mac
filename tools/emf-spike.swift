// SPDX-License-Identifier: Apache-2.0
import Cocoa

@main
struct EMFSpike {
    static func main() {
        do { try run(Array(CommandLine.arguments.dropFirst())) } catch {
            fputs("emf-spike: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }

    static func run(_ args: [String]) throws {
        let start = CACurrentMediaTime()
        func elapsed(_ since: Double) -> String {
            String(format: "%.2f ms", (CACurrentMediaTime() - since) * 1000)
        }
        func file(_ i: Int) -> URL { URL(fileURLWithPath: args[i]) }
        let scene: VectorScene
        switch (args.first, args.count) {
        case ("render", 4):
            let input = try Data(contentsOf: file(1))
            scene = try pdfToVectorScene(input)
        case ("alpha-fixture", 3): scene = alphaFixture()
        case ("verify-shadows", 3):
            guard #available(macOS 13.0, *) else { throw ChemOfficeError("Requires macOS 13") }
            try verifyShadows(Data(contentsOf:file(1)),Data(contentsOf:file(2)))
            return
        case ("inject-docx", 4):
            try inject(file(1), Data(contentsOf: file(2)), file(3))
            print("\(args[3]) injected in \(elapsed(start))")
            return
        default:
            throw ChemOfficeError(
                "Usage: emf-spike render input.pdf gdi.emf dual.emf | verify-shadows win-sample-rendered.pdf dual.emf | alpha-fixture gdi.emf dual.emf | inject-docx source.docx preview.emf output.docx"
            )
        }
        print(
            "\(scene.boundsPt.width) × \(scene.boundsPt.height) pt, \(scene.ops.count) ops, scene \(elapsed(start))"
        )
        for (mode, index) in [(EMFMode.classicGDI, args.count - 2), (.dual, args.count - 1)] {
            let before = CACurrentMediaTime()
            let result = try NativeEMF.encode(scene: scene, mode: mode)
            let time = elapsed(before)
            try result.data.write(to: file(index), options: .atomic)
            print("\(args[index]) \(result.data.count) bytes, encode \(time)")
        }
    }

    // Coordinates are taken from the two unshifted rounded rectangles in
    // win-sample-rendered.pdf, in PDF points (origin at bottom left).
    @available(macOS 13.0, *)
    static func verifyShadows(_ pdf:Data, _ dual:Data) throws {
        let scene = try pdfToVectorScene(pdf), preview = try pdfVectorPreview(pdf)
        let records = try EMFChecks(dual)
        try require(try NativeEMF.encode(scene:scene).data == dual,"EMF differs from the supplied PDF")
        try require(scene.boundsPt.size == preview.bounds.size,"SVG and EMF canvas sizes differ")
        // Compare the full drawing, including glyphs and bond widths, against
        // the source PDF using the same tolerances as the vector unit suite.
        let reference = try referencePNG(pdf,bounds:preview.bounds)
        try pdfAgreement(preview.svg,reference)
        let width = 1024, height = Int((CGFloat(width)*scene.boundsPt.height/scene.boundsPt.width).rounded())
        guard let raster = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:width,pixelsHigh:height,
                bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,
                bytesPerRow:width*4,bitsPerPixel:32), let context = NSGraphicsContext(bitmapImageRep:raster)?.cgContext
        else { throw ChemOfficeError("Cannot allocate GDI replay canvas") }
        context.setFillColor(CGColor(gray:1,alpha:1))
        context.fill(CGRect(x:0,y:0,width:width,height:height))
        context.translateBy(x:0,y:CGFloat(height))
        context.scaleBy(x:CGFloat(width)/scene.boundsPt.width,y:-CGFloat(height)/scene.boundsPt.height)
        for (color,path) in records.fills {
            func channel(_ shift:Int) -> CGFloat { CGFloat((color >> shift) & 255)/255 }
            context.setFillColor(red:channel(0),green:channel(8),blue:channel(16),alpha:1)
            context.addPath(path)
            context.fillPath(using:.winding)
        }
        guard let replay = raster.representation(using:.png,properties:[:]) else { throw ChemOfficeError("GDI replay failed") }
        try pdfAgreement(replay,reference)
        print("PASS full SVG and winding-only GDI replay against PDF")
        let boxes = [CGRect(x:255.43,y:342.90,width:177.38,height:71.50),
                     CGRect(x:144.01,y:271.65,width:89.30,height:57)]
        func point(_ x:CGFloat,_ y:CGFloat) -> CGPoint {
            CGPoint(x:x-preview.bounds.minX,y:preview.bounds.maxY-y)
        }
        let shadows = scene.ops.compactMap { op -> CGPath? in
            guard case let .path(path,fill?,rule,_,_,clips) = op,
                  fill.a < 1 || (fill.r == fill.g && fill.g == fill.b && fill.r > 0 && fill.r < 1)
            else { return nil }
            return resolvedFill(path,rule:rule,clips:clips)
        }
        let gray = records.fills.filter { $0.color == 0xc0c0c0 }.map(\.path)
        try require(gray.count == 2 && records.plusColors.filter { $0 == 0x3f000000 }.count == 2,
                    "Missing GDI or EMF+ shadow brushes")
        // Remove every SVG clipping group constraint and isolate the translucent
        // paths. The shadow must still work on an importer that ignores clips.
        let svg = try xml(preview.svg)
        for node in try nodes(svg,"//*[@clip-path]") { node.removeAttribute(forName:"clip-path") }
        for node in try nodes(svg,"//*[local-name()='path']") {
            if (Double(attribute(node,"fill-opacity")) ?? 1) >= 1 { node.detach() }
        }
        let bitmap = try renderImage(svg.xmlData,width:2048)
        func brightness(_ p:CGPoint) -> UInt8 {
            let x = Int(p.x*CGFloat(bitmap.pixelsWide)/scene.boundsPt.width)
            let y = Int(p.y*CGFloat(bitmap.pixelsHigh)/scene.boundsPt.height)
            guard (0..<bitmap.pixelsWide).contains(x), (0..<bitmap.pixelsHigh).contains(y) else { return 0 }
            return bitmap.bitmapData![y*bitmap.bytesPerRow+x*4]
        }
        for box in boxes {
            let center = point(box.midX,box.midY)
            let edges = [point(box.maxX+1,box.midY),point(box.midX,box.minY-1),point(box.maxX,box.minY-1)]
            for paths in [shadows,gray] {
                for rule in [CGPathFillRule.winding,.evenOdd] {
                    try require(!paths.contains { $0.contains(center,using:rule) },"Shadow covers center at \(center)")
                    for edge in edges {
                        try require(paths.contains { $0.contains(edge,using:rule) },"Missing exterior shadow at \(edge)")
                    }
                }
            }
            try require(brightness(center) > 250 && edges.allSatisfy { (180...205).contains(brightness($0)) },
                        "SVG shadow failed without clips at \(center)")
        }
        let ink = records.fills.filter { $0.color != 0xffffff }.reduce(CGRect.null) { $0.union($1.path.boundingBoxOfPath) }
        try require(scene.boundsPt.insetBy(dx:1.99,dy:1.99).contains(ink),"Missing 2 pt ink margin after GDI rounding")
        print("PASS both shadow interiors and bottom/right edges, SVG without clips, 2 pt margins")
        print("PASS \(records.fills.count) dual fills, 0 EMR_SELECTCLIPPATH, 0 EmfPlusSetClipPath, PathFlags 0")
    }

    static func alphaFixture() -> VectorScene {
        let ring = CGMutablePath()
        func point(_ i: Int, _ radius: CGFloat) -> CGPoint {
            let angle = CGFloat(i) * .pi / 3
            return CGPoint(x: 144 + radius * cos(angle), y: 108 + radius * sin(angle))
        }
        ring.move(to: point(0, 88))
        for i in 1..<6 { ring.addLine(to: point(i, 88)) }
        ring.closeSubpath()
        for i in [0, 2, 4] {
            ring.move(to: point(i, 75))
            ring.addLine(to: point(i + 1, 75))
        }
        let style = VectorStrokeStyle(
            width: 3, lineCap: .butt, lineJoin: .miter, miterLimit: 10, dashLengths: [], dashPhase: 0)
        func box(_ x: CGFloat, _ y: CGFloat, _ color: VectorRGBA) -> VectorDrawOp {
            .path(
                path: CGPath(rect: CGRect(x: x, y: y, width: 154, height: 118), transform: nil),
                fill: color, fillRule: .nonzero, stroke: nil, strokeStyle: nil, clips: [])
        }
        return VectorScene(
            boundsPt: CGRect(x: 0, y: 0, width: 288, height: 216),
            ops: [
                .path(
                    path: ring, fill: nil, fillRule: .nonzero, stroke: VectorRGBA(r: 0, g: 0, b: 0),
                    strokeStyle: style, clips: []),
                box(18, 18, VectorRGBA(r: 1, g: 1, b: 0, a: 0.30)),
                box(116, 80, VectorRGBA(r: 0, g: 0, b: 1, a: 0.25)),
            ], hasTranslucentOps: true)
    }

    static func inject(_ source: URL, _ emf: Data, _ destination: URL) throws {
        let archive = try OfficeArchive(source)
        let media = "word/media/image1.emf"
        let embedding = "word/embeddings/oleObject1.bin"
        let original = try CompoundFile(archive.read(embedding))
        guard archive.entries[media] != nil, let index = try original.rootStreams()["\u{3}EPRINT"] else {
            throw ChemOfficeError("Expected image1.emf and an EPRINT stream in oleObject1.bin")
        }
        guard emf.count >= 88, try emf.integer(40, 4) == 0x464d_4520, try emf.integer(48, 4) == emf.count else {
            throw ChemOfficeError("Invalid EMF signature or length")
        }
        let updated = try original.replacing([index: emf])
        let check = try CompoundFile(updated)
        guard original.directories[0][80..<96] == check.directories[0][80..<96],
            try check.read(index) == emf
        else { throw ChemOfficeError("OLE identity or preview changed during rewrite") }
        for i in original.directories.indices where i != index && original.directories[i][66] == 2 {
            guard try original.read(i) == check.read(i) else {
                throw ChemOfficeError("Unexpected change in OLE stream \(i)")
            }
        }
        var parts = [media: emf, embedding: updated]
        for key in archive.entries.keys where parts[key] == nil { parts[key] = try archive.read(key) }
        try zipPackage(parts).write(to: destination, options: .atomic)
    }
}

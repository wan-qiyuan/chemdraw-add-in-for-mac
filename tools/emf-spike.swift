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
        case ("inject-docx", 4):
            try inject(file(1), Data(contentsOf: file(2)), file(3))
            print("\(args[3]) injected in \(elapsed(start))")
            return
        default:
            throw ChemOfficeError(
                "Usage: emf-spike render input.pdf gdi.emf dual.emf | alpha-fixture gdi.emf dual.emf | inject-docx source.docx preview.emf output.docx"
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

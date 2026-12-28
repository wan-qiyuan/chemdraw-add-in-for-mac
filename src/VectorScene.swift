// SPDX-License-Identifier: Apache-2.0
import CoreGraphics
import Foundation

public struct VectorRGBA {
    public let r, g, b, a: CGFloat
    public init(r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat = 1) {
        func unit(_ v: CGFloat) -> CGFloat { min(1, max(0, v)) }
        self.r = unit(r)
        self.g = unit(g)
        self.b = unit(b)
        self.a = unit(a)
    }
}

public enum VectorFillRule { case nonzero, evenOdd }

public struct VectorStrokeStyle {
    public let width: CGFloat
    public let lineCap: CGLineCap
    public let lineJoin: CGLineJoin
    public let miterLimit: CGFloat
    public let dashLengths: [CGFloat]
    public let dashPhase: CGFloat

    public init(
        width: CGFloat, lineCap: CGLineCap, lineJoin: CGLineJoin, miterLimit: CGFloat,
        dashLengths: [CGFloat] = [], dashPhase: CGFloat = 0
    ) {
        self.width = width
        self.lineCap = lineCap
        self.lineJoin = lineJoin
        self.miterLimit = miterLimit
        self.dashLengths = dashLengths
        self.dashPhase = dashPhase
    }

    func outline(_ path: CGPath) -> CGPath {
        let dashed = dashLengths.isEmpty ? path : path.copy(dashingWithPhase: dashPhase, lengths: dashLengths)
        return dashed.copy(
            strokingWithWidth: width == 0 ? 0.01 : abs(width), lineCap: lineCap,
            lineJoin: lineJoin, miterLimit: miterLimit)
    }
}

public struct VectorClip {
    public let path: CGPath
    public let fillRule: VectorFillRule

    public init(path: CGPath, fillRule: VectorFillRule) {
        self.path = path
        self.fillRule = fillRule
    }
}

public enum VectorDrawOp {
    case path(
        path: CGPath, fill: VectorRGBA?, fillRule: VectorFillRule, stroke: VectorRGBA?,
        strokeStyle: VectorStrokeStyle?, clips: [VectorClip])
    case image(pngData: Data, rect: CGRect, clips: [VectorClip])
}

/// All geometry, including clips, is in physical points from the top left, positive Y down.
public struct VectorScene {
    public let boundsPt: CGRect
    public let ops: [VectorDrawOp]
    public let hasTranslucentOps: Bool

    public init(boundsPt: CGRect, ops: [VectorDrawOp], hasTranslucentOps: Bool) {
        self.boundsPt = boundsPt
        self.ops = ops
        self.hasTranslucentOps = hasTranslucentOps
    }
}

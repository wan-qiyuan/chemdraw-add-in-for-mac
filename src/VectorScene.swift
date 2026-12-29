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

// PDF fill and clip operators implicitly close each contour. Boolean path
// operations need that closure even when the final curve ends at the start.
// Stroke centerlines must stay open until after dashing and outlining.
func closeOpenSubpaths(_ path: CGPath) -> CGPath {
    let result = CGMutablePath()
    var open = false
    path.applyWithBlock { pointer in
        let element = pointer.pointee, points = element.points
        switch element.type {
        case .moveToPoint:
            if open { result.closeSubpath() }
            result.move(to: points[0])
            open = false
        case .addLineToPoint:
            result.addLine(to: points[0])
            open = true
        case .addQuadCurveToPoint:
            result.addQuadCurve(to: points[1], control: points[0])
            open = true
        case .addCurveToPoint:
            result.addCurve(to: points[2], control1: points[0], control2: points[1])
            open = true
        case .closeSubpath:
            result.closeSubpath()
            open = false
        @unknown default: break
        }
    }
    if open { result.closeSubpath() }
    return result
}

@available(macOS 13.0, *)
func resolvedFill(_ source: CGPath, rule: VectorFillRule, clips: [VectorClip]) -> CGPath {
    var path = closeOpenSubpaths(source).normalized(using: rule == .evenOdd ? .evenOdd : .winding)
    for clip in clips {
        if path.isEmpty { return path }
        let mask = closeOpenSubpaths(clip.path).normalized(
            using: clip.fillRule == .evenOdd ? .evenOdd : .winding)
        if mask.isEmpty { return mask }
        path = path.intersection(mask, using: .winding)
    }
    // Give holes the opposite winding so alternate and winding players agree.
    return path.normalized(using: .winding)
}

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

import PDFKit

/// A smooth line through a few points the user places (the Pen's Line stroke).
///
/// The curve is a Catmull-Rom spline: it passes through every point, so moving a point
/// bends the line there. It's saved as an ordinary Ink annotation sampled finely enough to
/// look smooth in any reader, with the points themselves kept in a private key so the
/// app can edit them again.
enum Spline {
    /// Points along the curve through `points`, close enough together to draw it with
    /// straight segments.
    static func samples(through points: [CGPoint]) -> [CGPoint] {
        guard points.count > 2 else { return points }
        var result = [points[0]]
        for i in 0..<points.count - 1 {
            let p0 = points[max(i - 1, 0)], p1 = points[i], p2 = points[i + 1]
            let p3 = points[min(i + 2, points.count - 1)]
            // The span as a cubic Bézier.
            let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
            let length = hypot(c1.x - p1.x, c1.y - p1.y) + hypot(c2.x - c1.x, c2.y - c1.y)
                + hypot(p2.x - c2.x, p2.y - c2.y)
            let steps = min(max(Int(length / 2), 4), 200)
            for step in 1...steps {
                let t = CGFloat(step) / CGFloat(steps), u = 1 - t
                let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
                result.append(CGPoint(x: a * p1.x + b * c1.x + c * c2.x + d * p2.x,
                                      y: a * p1.y + b * c1.y + c * c2.y + d * p2.y))
            }
        }
        return result
    }

    /// Distance from `point` to the polyline through `samples`.
    static func distance(from point: CGPoint, toPolyline samples: [CGPoint]) -> CGFloat {
        guard var previous = samples.first else { return .infinity }
        var best = hypot(point.x - previous.x, point.y - previous.y)
        for next in samples.dropFirst() {
            let dx = next.x - previous.x, dy = next.y - previous.y
            let lengthSquared = dx * dx + dy * dy
            let t = lengthSquared > 0
                ? min(max(((point.x - previous.x) * dx + (point.y - previous.y) * dy) / lengthSquared, 0), 1)
                : 0
            best = min(best, hypot(point.x - (previous.x + t * dx), point.y - (previous.y + t * dy)))
            previous = next
        }
        return best
    }
}

extension PDFAnnotationKey {
    /// The points a Line is drawn through: x y pairs relative to the bounds' origin
    /// (like the ink path), so moving the annotation moves them too.
    static let splinePoints = PDFAnnotationKey(rawValue: "/NoteItSpline")
}

extension PDFAnnotation {
    /// For a Line drawn with the Pen: the points it passes through, in page coordinates.
    var splinePoints: [CGPoint]? {
        guard subtypeName == "Ink",
              let values = value(forAnnotationKey: .splinePoints) as? [Any] else { return nil }
        let numbers = values.compactMap { ($0 as? NSNumber).map { CGFloat($0.doubleValue) } }
        guard numbers.count >= 4, numbers.count.isMultiple(of: 2) else { return nil }
        return stride(from: 0, to: numbers.count, by: 2).map {
            CGPoint(x: bounds.minX + numbers[$0], y: bounds.minY + numbers[$0 + 1])
        }
    }

    var isSpline: Bool { splinePoints != nil }
}

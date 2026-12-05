// SPDX-License-Identifier: GPL-3.0-or-later
#include "engine/Spline.h"

#include <QtMath>

#include <algorithm>
#include <array>
#include <cmath>
#include <limits>

namespace Spline {

namespace {

/// The span from `points[i]` to the next point as a cubic Bézier: start, two control
/// points, end. (With only two points, a straight segment.) On a closed curve the
/// neighbours wrap round, so the curve is smooth where it closes as well.
std::array<QPointF, 4> span(int i, const QList<QPointF> &points, bool closed)
{
    const int n = int(points.size());
    const bool wraps = closed && n > 2;
    auto at = [&](int j) {
        return wraps ? points[((j % n) + n) % n] : points[std::clamp(j, 0, n - 1)];
    };
    const QPointF p0 = at(i - 1), p1 = at(i), p2 = at(i + 1), p3 = at(i + 2);
    return {p1, p1 + (p2 - p0) / 6, p2 - (p3 - p1) / 6, p2};
}

qreal length(QPointF a, QPointF b) { return std::hypot(b.x() - a.x(), b.y() - a.y()); }

/// The samples, and the index among them of each of `points`.
std::pair<QList<QPointF>, QList<int>> sampled(const QList<QPointF> &points, bool closed)
{
    if (points.size() <= 2) {
        QList<int> indices;
        for (int i = 0; i < points.size(); ++i)
            indices.append(i);
        return {points, indices};
    }
    QList<QPointF> result{points[0]};
    QList<int> indices{0};
    const int spans = spanCount(points, closed);
    for (int i = 0; i < spans; ++i) {
        const auto [p1, c1, c2, p2] = span(i, points, closed);
        const qreal along = length(p1, c1) + length(c1, c2) + length(c2, p2);
        const int steps = std::min(std::max(int(along / 2), 4), 200);
        for (int step = 1; step <= steps; ++step) {
            const qreal t = qreal(step) / steps, u = 1 - t;
            const qreal a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t;
            result.append(a * p1 + b * c1 + c * c2 + d * p2);
        }
        // The span ends on the next point (on a closed curve, the last one ends on the
        // first, which is already counted).
        if (i + 1 < points.size())
            indices.append(int(result.size()) - 1);
    }
    return {result, indices};
}

/// The length along a polyline up to each of its points.
QList<qreal> cumulativeLengths(const QList<QPointF> &polyline)
{
    QList<qreal> lengths{0};
    for (int i = 1; i < polyline.size(); ++i)
        lengths.append(lengths.last() + length(polyline[i - 1], polyline[i]));
    return lengths;
}

} // namespace

int spanCount(const QList<QPointF> &points, bool closed)
{
    if (points.size() < 2)
        return 0;
    return closed && points.size() > 2 ? int(points.size()) : int(points.size()) - 1;
}

QList<QPointF> samples(const QList<QPointF> &points, bool closed)
{
    return sampled(points, closed).first;
}

QList<QPointF> midpoints(const QList<QPointF> &points, bool closed)
{
    QList<QPointF> result;
    const int spans = spanCount(points, closed);
    for (int i = 0; i < spans; ++i) {
        // The cubic Bézier at t = 1/2.
        const auto [p1, c1, c2, p2] = span(i, points, closed);
        result.append((p1 + 3 * c1 + 3 * c2 + p2) / 8);
    }
    return result;
}

QList<QPointF> following(const QList<QPointF> &points, bool closed, const QList<QPointF> &drawing)
{
    const auto [ours, indices] = sampled(points, closed);
    if (drawing.size() < 2 || ours.size() < 2)
        return {};
    // Each point sits on the curve at a known sample; it's moved to the matching place on
    // the new drawing: the same sample if the app kept their number, else the same
    // fraction of the length along it.
    if (drawing.size() == ours.size()) {
        bool unchanged = true;
        for (int i = 0; unchanged && i < ours.size(); ++i)
            unchanged = length(drawing[i], ours[i]) < 0.05;
        if (unchanged)
            return {};
        QList<QPointF> result;
        for (int index : indices)
            result.append(drawing[index]);
        return result;
    }
    const QList<qreal> ourLengths = cumulativeLengths(ours), theirLengths = cumulativeLengths(drawing);
    const qreal total = ourLengths.last(), theirTotal = theirLengths.last();
    if (total <= 0 || theirTotal <= 0)
        return {};
    QList<QPointF> result;
    for (int index : indices) {
        const qreal target = ourLengths[index] / total * theirTotal;
        // The segment of the drawing that reaches that length.
        int next = int(std::lower_bound(theirLengths.begin(), theirLengths.end(), target) - theirLengths.begin());
        next = std::clamp(next, 1, int(drawing.size()) - 1);
        const qreal start = theirLengths[next - 1], span = theirLengths[next] - start;
        const qreal t = span > 0 ? (target - start) / span : 0;
        result.append(drawing[next - 1] + t * (drawing[next] - drawing[next - 1]));
    }
    return result;
}

qreal distance(QPointF point, const QList<QPointF> &samples)
{
    if (samples.isEmpty())
        return std::numeric_limits<qreal>::infinity();
    qreal best = length(point, samples.first());
    for (int i = 1; i < samples.size(); ++i) {
        const QPointF a = samples[i - 1], d = samples[i] - a;
        const qreal lengthSquared = QPointF::dotProduct(d, d);
        const qreal t = lengthSquared > 0
            ? std::clamp(QPointF::dotProduct(point - a, d) / lengthSquared, qreal(0), qreal(1)) : 0;
        best = std::min(best, length(point, a + t * d));
    }
    return best;
}

qreal arrowLength(qreal width)
{
    return std::max(3 * width, qreal(3));
}

QList<QPointF> arrowhead(const QList<QPointF> &samples, qreal width)
{
    if (samples.size() < 2)
        return {};
    const QPointF tip = samples.last();
    const qreal reach = arrowLength(width);
    // The direction from a point an arrow's length back along the line, so on a curve the
    // head follows the bend rather than the last tiny segment.
    QPointF base = tip;
    qreal travelled = 0;
    for (qsizetype i = samples.size() - 2; i >= 0; --i) {
        travelled += length(base, samples[i]);
        base = samples[i];
        if (travelled >= reach)
            break;
    }
    const qreal distance = length(base, tip);
    if (distance <= 0.001)
        return {};
    const QPointF u = (tip - base) / distance;
    const qreal side = reach * std::tan(M_PI / 6);
    return {QPointF(tip.x() - reach * u.x() - side * u.y(), tip.y() - reach * u.y() + side * u.x()),
            tip,
            QPointF(tip.x() - reach * u.x() + side * u.y(), tip.y() - reach * u.y() - side * u.x())};
}

QList<QList<QPointF>> strokes(const QList<QPointF> &points, bool closed, bool startArrow, bool endArrow,
                              qreal width)
{
    const QList<QPointF> curve = samples(points, closed);
    QList<QList<QPointF>> result{curve};
    if (closed && points.size() > 2)
        return result;
    if (startArrow) {
        QList<QPointF> reversed(curve.rbegin(), curve.rend());
        const QList<QPointF> head = arrowhead(reversed, width);
        if (!head.isEmpty())
            result.append(head);
    }
    if (endArrow) {
        const QList<QPointF> head = arrowhead(curve, width);
        if (!head.isEmpty())
            result.append(head);
    }
    return result;
}

} // namespace Spline

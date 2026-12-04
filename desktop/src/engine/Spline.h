// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QList>
#include <QPointF>

/// A smooth line through a few points the user places (the Pen's Line stroke), as in the
/// Apple app (Spline.swift): the same curve, so a Line looks and edits the same in both.
///
/// The curve is a Catmull-Rom spline: it passes through every point, so moving a point
/// bends the line there. A closed Line is periodic: the curve runs on from the last point
/// back to the first, smooth all the way round. It's saved as an ordinary Ink annotation
/// sampled finely enough to look smooth in any reader, with the points kept in private
/// keys (see MuDocument) so the app can edit them again.
///
/// Works in any coordinate system (page points, y up or down).
namespace Spline {

/// Points along the curve through `points`, close enough together to draw it with
/// straight segments.
QList<QPointF> samples(const QList<QPointF> &points, bool closed = false);

/// The middle of each span, where a new point can be pulled out to bend the line there.
QList<QPointF> midpoints(const QList<QPointF> &points, bool closed = false);

/// How many spans: one between each pair of consecutive points, and on a closed curve
/// (three points or more) one more from the last point back to the first.
int spanCount(const QList<QPointF> &points, bool closed);

/// The points of a Line, moved to follow its drawing after another app changed it
/// (Acrobat, say, reshapes or resizes the stroke but knows nothing of the points). Empty
/// when the drawing is still the curve through `points`.
QList<QPointF> following(const QList<QPointF> &points, bool closed, const QList<QPointF> &drawing);

/// Distance from `point` to the polyline through `samples`.
qreal distance(QPointF point, const QList<QPointF> &samples);

} // namespace Spline

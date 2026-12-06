// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QObject>
#include <QQmlEngine>
#include <QUrl>
#include <QVariantMap>

/// Where each file was last being read, so it reopens there: the page and how far down
/// it, in points. Kept in the settings ("readingPositions") for the most recent files.
class ReadingPositions : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    static constexpr int kLimit = 200;

    static ReadingPositions *instance();
    static ReadingPositions *create(QQmlEngine *, QJSEngine *);

    /// { page, y } for a local file, or an empty map if none was kept.
    Q_INVOKABLE QVariantMap position(const QUrl &file) const;
    Q_INVOKABLE void setPosition(const QUrl &file, int page, double y);

private:
    explicit ReadingPositions(QObject *parent = nullptr) : QObject(parent) {}
};

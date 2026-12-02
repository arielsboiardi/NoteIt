// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QList>
#include <QObject>
#include <QPointer>
#include <QQuickItem>
#include <QtQml/qqmlregistration.h>

#include <QQuickWindow>
namespace QWK { class QuickWindowAgent; }

/// Puts the tab bar in the title bar on Windows and Linux: removes the system's title
/// bar, makes the empty parts of the tab bar move the window (double-click maximises),
/// and tells the system where the app's window buttons are, so that Windows' snap
/// layouts appear over the maximise button. Uses QWindowKit.
///
/// Does nothing on macOS, where QWindowKit isn't built: the window uses Qt's
/// ExpandedClientAreaHint and the system's buttons (or is frameless, to try the other
/// platforms' title bar). Nor offscreen (in the tests), where there is no title bar.
class WindowFrame : public QObject
{
    Q_OBJECT
    QML_ELEMENT

    /// True once the frame is set up: the app's own buttons replace the system's.
    Q_PROPERTY(bool active READ isActive NOTIFY activeChanged)

public:
    enum Button { Minimize, Maximize, Close };
    Q_ENUM(Button)

    explicit WindowFrame(QObject *parent = nullptr);
    ~WindowFrame() override;

    bool isActive() const { return m_agent != nullptr; }

    /// Takes over `window`'s title bar, with `titleBar` as the area that moves it.
    Q_INVOKABLE void setup(QQuickWindow *window, QQuickItem *titleBar);
    Q_INVOKABLE void setButton(Button button, QQuickItem *item);
    /// Lets clicks on `item`, inside the title bar, reach it instead of moving the window.
    Q_INVOKABLE void setInteractive(QQuickItem *item);

signals:
    void activeChanged();

private:
    QWK::QuickWindowAgent *m_agent = nullptr;
    // Items registered before setup (QML completes children first).
    QPointer<QQuickItem> m_buttons[3];
    QList<QPointer<QQuickItem>> m_interactive;
};

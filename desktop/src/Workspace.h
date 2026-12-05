// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "RecentFiles.h"

#include <QAbstractListModel>
#include <QUrl>
#include <QtQml/qqmlregistration.h>

class PdfDocument;

/// The open documents (tabs) and which one is shown; -1 shows Home.
/// The session (open tabs and the active one) is restored at launch.
class Workspace : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(int currentIndex READ currentIndex WRITE setCurrentIndex NOTIFY currentIndexChanged)
    Q_PROPERTY(PdfDocument *currentDocument READ currentDocument NOTIFY currentIndexChanged)
    Q_PROPERTY(int count READ rowCount NOTIFY countChanged)
    Q_PROPERTY(RecentFiles *recents READ recents CONSTANT)

public:
    enum Role { DocumentRole = Qt::UserRole + 1, TitleRole, PathRole };

    explicit Workspace(QObject *parent = nullptr);
    ~Workspace() override;

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    int currentIndex() const { return m_current; }
    void setCurrentIndex(int index);
    PdfDocument *currentDocument() const;
    RecentFiles *recents() { return &m_recents; }

    /// Opens a file in a new tab, or selects its tab if it is already open.
    Q_INVOKABLE void open(const QUrl &url);
    /// Opens copies of `pages` of `source` (with their annotations) as a new, untitled
    /// document in its own tab. Returns false if the pages couldn't be copied.
    Q_INVOKABLE bool openPages(PdfDocument *source, const QVariantList &pages);
    /// Closes a tab without asking (the window asks about unsaved changes first).
    Q_INVOKABLE void close(int index);
    Q_INVOKABLE PdfDocument *documentAt(int index) const
    {
        return index >= 0 && index < m_documents.size() ? m_documents.at(index) : nullptr;
    }
    Q_INVOKABLE int indexOfDocument(PdfDocument *document) const { return int(m_documents.indexOf(document)); }
    Q_INVOKABLE void showHome() { setCurrentIndex(-1); }
    /// Ctrl+Tab order: Home, then the documents, wrapping around.
    Q_INVOKABLE void selectNext();
    Q_INVOKABLE void selectPrevious();
    Q_INVOKABLE void restoreSession();

signals:
    void currentIndexChanged();
    void countChanged();
    /// A file couldn't be opened; `message` says why.
    void openFailed(const QString &title, const QString &message);

private:
    int indexOf(const QString &path) const;
    void saveSession() const;
    /// Adds an opened document as the last tab and shows it.
    void addDocument(PdfDocument *document);

    QList<PdfDocument *> m_documents;
    int m_current = -1;
    RecentFiles m_recents;
    bool m_restoring = false;
};

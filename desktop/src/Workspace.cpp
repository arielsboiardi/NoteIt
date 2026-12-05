// SPDX-License-Identifier: GPL-3.0-or-later
#include "Workspace.h"

#include "PdfDocument.h"
#include "engine/MuDocument.h"

#include <QDir>
#include <QFileInfo>
#include <QSettings>

namespace {
const auto kOpenTabs = QStringLiteral("openTabs");
const auto kActiveTab = QStringLiteral("activeTab");

QString canonical(const QString &path)
{
    return QDir::cleanPath(QFileInfo(path).absoluteFilePath());
}
} // namespace

Workspace::Workspace(QObject *parent)
    : QAbstractListModel(parent)
{
}

Workspace::~Workspace()
{
    qDeleteAll(m_documents);
}

int Workspace::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_documents.size());
}

QVariant Workspace::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() >= m_documents.size())
        return {};
    PdfDocument *document = m_documents.at(index.row());
    switch (role) {
    case DocumentRole:
        return QVariant::fromValue(document);
    case TitleRole:
        return document->fileName();
    case PathRole:
        return document->filePath();
    default:
        return {};
    }
}

QHash<int, QByteArray> Workspace::roleNames() const
{
    return {{DocumentRole, "document"}, {TitleRole, "title"}, {PathRole, "path"}};
}

void Workspace::setCurrentIndex(int index)
{
    index = qBound(-1, index, int(m_documents.size()) - 1);
    if (index == m_current)
        return;
    m_current = index;
    emit currentIndexChanged();
    saveSession();
}

PdfDocument *Workspace::currentDocument() const
{
    return m_current >= 0 ? m_documents.at(m_current) : nullptr;
}

int Workspace::indexOf(const QString &path) const
{
    for (int i = 0; i < m_documents.size(); ++i) {
        if (!m_documents[i]->isUntitled() && canonical(m_documents[i]->source().toLocalFile()) == path)
            return i;
    }
    return -1;
}

void Workspace::open(const QUrl &url)
{
    if (!url.isLocalFile())
        return;
    const QString path = canonical(url.toLocalFile());
    const QString name = QFileInfo(path).fileName();

    if (const int existing = indexOf(path); existing >= 0) {
        setCurrentIndex(existing);
        return;
    }
    if (!QFileInfo::exists(path)) {
        emit openFailed(tr("Couldn't open the document"),
                        tr("“%1” can't be found. It may have been moved or deleted.").arg(name));
        m_recents.add(path); // keeps it listed, marked as not found
        return;
    }

    auto *document = new PdfDocument(this);
    document->setSource(QUrl::fromLocalFile(path));
    if (document->status() == PdfDocument::Error) {
        emit openFailed(tr("Couldn't open the document"),
                        tr("“%1” couldn't be opened: %2").arg(name, document->errorString()));
        delete document;
        return;
    }

    m_recents.add(path);
    addDocument(document);
}

bool Workspace::openPages(PdfDocument *source, const QVariantList &pages)
{
    if (!source || !source->engine())
        return false;
    QList<int> numbers;
    for (const QVariant &page : pages)
        numbers.append(page.toInt());
    const QByteArray pdf = source->engine()->pagesAsPdf(numbers);
    if (pdf.isEmpty())
        return false;

    // "Untitled", or "Untitled 2" and on beside other untitled tabs.
    QStringList taken;
    for (PdfDocument *document : std::as_const(m_documents)) {
        if (document->isUntitled())
            taken.append(document->fileName());
    }
    QString name = tr("Untitled");
    for (int number = 2; taken.contains(name); ++number)
        name = tr("Untitled %1").arg(number);

    auto *document = new PdfDocument(this);
    if (!document->openUntitled(pdf, name)) {
        delete document;
        return false;
    }
    addDocument(document);
    return true;
}

void Workspace::addDocument(PdfDocument *document)
{
    // Save As moves a document to another file: its tab, the recents and the session follow.
    connect(document, &PdfDocument::sourceChanged, this, [this, document] {
        const int row = int(m_documents.indexOf(document));
        if (row < 0)
            return;
        emit dataChanged(index(row), index(row), {TitleRole, PathRole});
        if (!document->isUntitled())
            m_recents.add(document->source().toLocalFile());
        saveSession();
    });

    const int row = int(m_documents.size());
    beginInsertRows({}, row, row);
    m_documents.append(document);
    endInsertRows();
    emit countChanged();
    setCurrentIndex(row);
    saveSession();
}

void Workspace::close(int index)
{
    if (index < 0 || index >= m_documents.size())
        return;
    const int previous = m_current;
    beginRemoveRows({}, index, index);
    PdfDocument *document = m_documents.takeAt(index);
    endRemoveRows();
    emit countChanged();

    if (m_documents.isEmpty())
        m_current = -1;
    else if (previous == index)
        m_current = std::min(index, int(m_documents.size()) - 1);
    else if (previous > index)
        m_current = previous - 1;
    emit currentIndexChanged();
    document->deleteLater();
    saveSession();
}

void Workspace::selectNext()
{
    // -1 (Home), 0 … count-1, then back to Home.
    const int next = m_current + 1 >= m_documents.size() ? -1 : m_current + 1;
    setCurrentIndex(next);
}

void Workspace::selectPrevious()
{
    const int previous = m_current - 1 < -1 ? int(m_documents.size()) - 1 : m_current - 1;
    setCurrentIndex(previous);
}

void Workspace::restoreSession()
{
    QSettings settings;
    const QStringList paths = settings.value(kOpenTabs).toStringList();
    const QString active = settings.value(kActiveTab).toString();
    m_restoring = true;
    for (const QString &path : paths) {
        if (QFileInfo::exists(path))
            open(QUrl::fromLocalFile(path));
    }
    m_restoring = false;
    setCurrentIndex(active.isEmpty() ? -1 : indexOf(canonical(active)));
    saveSession();
}

void Workspace::saveSession() const
{
    if (m_restoring)
        return;
    // Untitled tabs have no file to come back to.
    QStringList paths;
    for (PdfDocument *document : m_documents) {
        if (!document->isUntitled())
            paths.append(document->source().toLocalFile());
    }
    const PdfDocument *current = currentDocument();
    QSettings settings;
    settings.setValue(kOpenTabs, paths);
    settings.setValue(kActiveTab, current && !current->isUntitled() ? current->source().toLocalFile() : QString());
}

// SPDX-License-Identifier: GPL-3.0-or-later
#include "DocumentRegistry.h"

#include <QHash>
#include <QMutex>
#include <QMutexLocker>

namespace {
QMutex g_mutex;
QHash<int, std::shared_ptr<MuDocument>> g_documents;
int g_nextId = 1;
}

int DocumentRegistry::add(std::shared_ptr<MuDocument> document)
{
    QMutexLocker lock(&g_mutex);
    const int id = g_nextId++;
    g_documents.insert(id, std::move(document));
    return id;
}

void DocumentRegistry::remove(int id)
{
    std::shared_ptr<MuDocument> removed;
    {
        QMutexLocker lock(&g_mutex);
        removed = g_documents.take(id);
    }
    // `removed` is released here, outside the lock.
}

std::shared_ptr<MuDocument> DocumentRegistry::get(int id)
{
    QMutexLocker lock(&g_mutex);
    return g_documents.value(id);
}

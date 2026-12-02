// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <memory>

class MuDocument;

/// Open documents by id, so the image provider (which only gets a URL, on a worker
/// thread) can find the document to draw. A render in flight keeps its document alive
/// through its own shared_ptr even if the document is closed meanwhile.
namespace DocumentRegistry {
int add(std::shared_ptr<MuDocument> document);
void remove(int id);
std::shared_ptr<MuDocument> get(int id);
}

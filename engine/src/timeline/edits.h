// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Document edit grammar. Every mutation arrives as one JSON operation so the
// engine can validate it, apply it atomically, and record a single undo state.
// See docs/PROJECT_FORMAT.md for the full list.
#pragma once

#include <string>

#include "timeline/project.h"

namespace dwh {

/// Apply one operation to `doc`. Returns 0 on success; on failure `doc` is left
/// untouched and `error` describes the rejection.
int apply_edit(ProjectDocument* doc, const std::string& op_json, std::string* error);

/// Number of distinct operations the engine accepts (for the ABI/docs tests).
int edit_op_count();

/// Name of the operation at `index` in the dispatch table, or nullptr when the
/// index is out of range. Exposed so tests can prove that every advertised
/// operation is genuinely dispatchable rather than trusting a literal count.
const char* edit_op_name(int index);

}  // namespace dwh

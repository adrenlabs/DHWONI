// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Project document <-> JSON. Schema v2 with migration from v1.
// The pretty form additionally carries effect parameter descriptors
// ("param_defs") so the UI never has to keep its own copy of the ranges; the
// loader ignores that block.
#pragma once

#include <string>

#include "timeline/project.h"

namespace dwh {

constexpr int kProjectFormatVersion = 2;

std::string document_to_json(const ProjectDocument& doc, bool pretty);
/// Parse and migrate; returns 0 on success, negative on corruption.
int document_from_json(const std::string& json, ProjectDocument* out, std::string* error);

}  // namespace dwh

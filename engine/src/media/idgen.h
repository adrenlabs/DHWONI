// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Identifier generation for tracks, clips, effects and assets. Deterministic
// within a process run and collision-free across a document.
#pragma once

#include <string>

namespace dwh {

/// `prefix_<8 hex digits>` from a monotonic counter mixed with the clock.
std::string make_id(const std::string& prefix);
/// Stable short hash of a string, used for content-derived asset ids.
std::string short_hash(const std::string& text);

}  // namespace dwh

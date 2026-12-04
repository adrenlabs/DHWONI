// Copyright (c) 2026 Adren Labs. All rights reserved.
#include "media/idgen.h"

#include <atomic>
#include <chrono>
#include <cstdio>

namespace dwh {
namespace {
std::atomic<uint64_t> g_counter{0};

uint64_t mix(uint64_t x) {
  x ^= x >> 33;
  x *= 0xff51afd7ed558ccdULL;
  x ^= x >> 33;
  x *= 0xc4ceb9fe1a85ec53ULL;
  x ^= x >> 33;
  return x;
}
}  // namespace

std::string make_id(const std::string& prefix) {
  const uint64_t count = g_counter.fetch_add(1, std::memory_order_relaxed) + 1;
  const uint64_t now = static_cast<uint64_t>(
      std::chrono::steady_clock::now().time_since_epoch().count());
  const uint64_t value = mix(count * 0x9E3779B97F4A7C15ULL ^ now);
  char buf[32];
  std::snprintf(buf, sizeof(buf), "_%08llx", static_cast<unsigned long long>(value & 0xFFFFFFFFULL));
  return prefix + buf;
}

std::string short_hash(const std::string& text) {
  uint64_t h = 1469598103934665603ULL;  // FNV-1a
  for (const char c : text) {
    h ^= static_cast<unsigned char>(c);
    h *= 1099511628211ULL;
  }
  char buf[17];
  std::snprintf(buf, sizeof(buf), "%016llx", static_cast<unsigned long long>(mix(h)));
  return buf;
}

}  // namespace dwh

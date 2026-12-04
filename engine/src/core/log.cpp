// Copyright (c) 2026 Adren Labs. All rights reserved.
#include "core/log.h"

#include <atomic>
#include <cstring>

namespace dwh {
namespace {

std::atomic<int> g_level{static_cast<int>(LogLevel::kWarn)};

const char* level_name(LogLevel level) {
  switch (level) {
    case LogLevel::kError:
      return "ERROR";
    case LogLevel::kWarn:
      return "WARN";
    case LogLevel::kInfo:
      return "INFO";
    case LogLevel::kDebug:
      return "DEBUG";
    case LogLevel::kOff:
      break;
  }
  return "?";
}

const char* base_name(const char* path) {
  const char* slash = std::strrchr(path, '/');
  if (slash) return slash + 1;
  const char* back = std::strrchr(path, '\\');
  return back ? back + 1 : path;
}

}  // namespace

void set_log_level(int level) {
  if (level < 0) level = 0;
  if (level > 4) level = 4;
  g_level.store(level, std::memory_order_relaxed);
}

int log_level() { return g_level.load(std::memory_order_relaxed); }

void log_vmessage(LogLevel level, const char* file, int line, const char* fmt, va_list args) {
  if (static_cast<int>(level) > g_level.load(std::memory_order_relaxed)) return;
  std::fprintf(stderr, "[dhwoni %s %s:%d] ", level_name(level), base_name(file), line);
  std::vfprintf(stderr, fmt, args);
  std::fputc('\n', stderr);
}

void log_message(LogLevel level, const char* file, int line, const char* fmt, ...) {
  va_list args;
  va_start(args, fmt);
  log_vmessage(level, file, line, fmt, args);
  va_end(args);
}

}  // namespace dwh

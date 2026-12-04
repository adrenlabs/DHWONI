// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Minimal levelled logger. Never called from the real-time callback: it formats
// and writes to stderr, which is not real-time safe.
#pragma once

#include <cstdarg>
#include <cstdio>
#include <exception>  // std::exception: the ABI boundary catches it

namespace dwh {

enum class LogLevel : int { kOff = 0, kError = 1, kWarn = 2, kInfo = 3, kDebug = 4 };

void set_log_level(int level);
int log_level();

void log_message(LogLevel level, const char* file, int line, const char* fmt, ...);
void log_vmessage(LogLevel level, const char* file, int line, const char* fmt, va_list args);

}  // namespace dwh

#define DWH_LOGE(...) ::dwh::log_message(::dwh::LogLevel::kError, __FILE__, __LINE__, __VA_ARGS__)
#define DWH_LOGW(...) ::dwh::log_message(::dwh::LogLevel::kWarn, __FILE__, __LINE__, __VA_ARGS__)
#define DWH_LOGI(...) ::dwh::log_message(::dwh::LogLevel::kInfo, __FILE__, __LINE__, __VA_ARGS__)
#define DWH_LOGD(...) ::dwh::log_message(::dwh::LogLevel::kDebug, __FILE__, __LINE__, __VA_ARGS__)

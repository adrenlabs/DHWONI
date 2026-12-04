// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Minimal assertion harness: each test registers itself, main() runs them all
// and reports `passed`/`failed` counts that CI greps for.
#pragma once

#include <cmath>
#include <cstdio>
#include <functional>
#include <string>
#include <vector>

namespace dwh_test {

struct Case {
  std::string name;
  std::function<void()> body;
};

std::vector<Case>& registry();
int& failure_count();
std::string& current_test();

struct Registrar {
  Registrar(const char* name, std::function<void()> body);
};

#define TEST(name)                                                     \
  static void name();                                                  \
  static ::dwh_test::Registrar registrar_##name(#name, name);          \
  static void name()

#define CHECK(cond)                                                                   \
  do {                                                                                \
    if (!(cond)) {                                                                    \
      std::printf("  FAIL %s (%s:%d): %s\n", ::dwh_test::current_test().c_str(),       \
                  __FILE__, __LINE__, #cond);                                          \
      ++::dwh_test::failure_count();                                                   \
    }                                                                                  \
  } while (0)

#define CHECK_NEAR(a, b, tol)                                                          \
  do {                                                                                 \
    const double va = static_cast<double>(a);                                          \
    const double vb = static_cast<double>(b);                                          \
    if (!(std::fabs(va - vb) <= (tol))) {                                              \
      std::printf("  FAIL %s (%s:%d): %s=%g vs %s=%g (tol %g)\n",                      \
                  ::dwh_test::current_test().c_str(), __FILE__, __LINE__, #a, va, #b,  \
                  vb, static_cast<double>(tol));                                       \
      ++::dwh_test::failure_count();                                                   \
    }                                                                                  \
  } while (0)

#define CHECK_NE(a, b)                                                                 \
  do {                                                                                 \
    if (!((a) != (b))) {                                                               \
      std::printf("  FAIL %s (%s:%d): %s == %s\n", ::dwh_test::current_test().c_str(), \
                  __FILE__, __LINE__, #a, #b);                                         \
      ++::dwh_test::failure_count();                                                   \
    }                                                                                  \
  } while (0)

#define CHECK_EQ(a, b)                                                                 \
  do {                                                                                 \
    if (!((a) == (b))) {                                                               \
      std::printf("  FAIL %s (%s:%d): %s != %s\n", ::dwh_test::current_test().c_str(), \
                  __FILE__, __LINE__, #a, #b);                                         \
      ++::dwh_test::failure_count();                                                   \
    }                                                                                  \
  } while (0)

}  // namespace dwh_test

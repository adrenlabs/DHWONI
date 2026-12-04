// Copyright (c) 2026 Adren Labs. All rights reserved.
#include "test_harness.h"

#include <cstring>

namespace dwh_test {

std::vector<Case>& registry() {
  static std::vector<Case> cases;
  return cases;
}
int& failure_count() {
  static int count = 0;
  return count;
}
std::string& current_test() {
  static std::string name;
  return name;
}
Registrar::Registrar(const char* name, std::function<void()> body) {
  registry().push_back(Case{name, std::move(body)});
}

}  // namespace dwh_test

int main(int argc, char** argv) {
  const char* filter = argc > 1 ? argv[1] : nullptr;
  int passed = 0;
  int failed = 0;
  for (const auto& test : dwh_test::registry()) {
    if (filter != nullptr && test.name.find(filter) == std::string::npos) continue;
    dwh_test::current_test() = test.name;
    const int before = dwh_test::failure_count();
    test.body();
    if (dwh_test::failure_count() == before) {
      ++passed;
    } else {
      ++failed;
      std::printf("FAILED: %s\n", test.name.c_str());
    }
  }
  std::printf("RESULT passed=%d failed=%d\n", passed, failed);
  return failed == 0 ? 0 : 1;
}

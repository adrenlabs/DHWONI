// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Allocation-free view over a contiguous buffer. Used by the image/pool plumbing
// so the real-time path never copies a std::vector.
#pragma once

#include <cstddef>
#include <vector>

namespace dwh {

template <typename T>
struct Span {
  T* data = nullptr;
  size_t size = 0;

  Span() = default;
  Span(T* ptr, size_t count) : data(ptr), size(count) {}
  template <typename U>
  Span(std::vector<U>& v) : data(v.data()), size(v.size()) {}  // NOLINT

  bool empty() const { return size == 0; }
  T& operator[](size_t i) { return data[i]; }
  const T& operator[](size_t i) const { return data[i]; }
  T* begin() const { return data; }
  T* end() const { return data + size; }
};

}  // namespace dwh

// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Lock-free single-producer / single-consumer ring buffer used to hand rendered
// blocks from the message thread to the audio callback. No allocation, no
// mutexes, no syscalls after construction.
#pragma once

#include <atomic>
#include <cstddef>
#include <cstring>
#include <vector>

namespace dwh {

template <typename T>
class SpscRing {
 public:
  /// `capacity` must be a power of two; one slot is always kept empty.
  explicit SpscRing(size_t capacity = 0) { reset(capacity); }

  void reset(size_t capacity) {
    size_t cap = 2;
    while (cap < capacity) cap <<= 1;
    buffer_.assign(cap, T{});
    mask_ = cap - 1;
    head_.store(0, std::memory_order_relaxed);
    tail_.store(0, std::memory_order_relaxed);
  }

  size_t capacity() const { return buffer_.size(); }

  /// Bytes (elements) readable without wrapping games.
  size_t readable() const {
    const size_t head = head_.load(std::memory_order_acquire);
    const size_t tail = tail_.load(std::memory_order_acquire);
    return head - tail;
  }

  size_t writable() const { return buffer_.size() - readable(); }

  bool empty() const { return readable() == 0; }
  bool full() const { return writable() == 0; }

  /// Producer side. Returns elements written.
  size_t write(const T* data, size_t count) {
    if (data == nullptr || count == 0) return 0;
    const size_t space = writable();
    const size_t n = count < space ? count : space;
    const size_t head = head_.load(std::memory_order_relaxed);
    for (size_t i = 0; i < n; ++i) {
      buffer_[(head + i) & mask_] = data[i];
    }
    head_.store(head + n, std::memory_order_release);
    return n;
  }

  /// Consumer side. Returns elements read.
  size_t read(T* out, size_t count) {
    if (out == nullptr || count == 0) return 0;
    const size_t avail = readable();
    const size_t n = count < avail ? count : avail;
    const size_t tail = tail_.load(std::memory_order_relaxed);
    for (size_t i = 0; i < n; ++i) {
      out[i] = buffer_[(tail + i) & mask_];
    }
    tail_.store(tail + n, std::memory_order_release);
    return n;
  }

  void clear() {
    tail_.store(head_.load(std::memory_order_acquire), std::memory_order_release);
  }

 private:
  std::vector<T> buffer_;
  size_t mask_ = 1;
  alignas(64) std::atomic<size_t> head_{0};
  alignas(64) std::atomic<size_t> tail_{0};
};

}  // namespace dwh

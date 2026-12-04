// Copyright (c) 2026 Adren Labs. All rights reserved.
//
// Compact JSON value + parser. In-house because the dependency policy forbids
// third-party JSON libraries with incompatible licences (nlohmann/json is
// MIT but adds 900 KB to every ABI, and the engine only needs parse/dump of
// objects, arrays, strings, numbers, bools and nulls).
#pragma once

#include <cmath>
#include <cstdint>
#include <map>
#include <memory>
#include <string>
#include <vector>

namespace dwh {

class JsonValue;
using JsonArray = std::vector<JsonValue>;

class JsonValue {
 public:
  enum class Type { kNull, kBool, kNumber, kString, kArray, kObject };

  JsonValue() = default;
  explicit JsonValue(bool v) : type_(Type::kBool), bool_(v) {}
  explicit JsonValue(double v) : type_(Type::kNumber), num_(v) {}
  explicit JsonValue(int64_t v) : type_(Type::kNumber), num_(static_cast<double>(v)) {}
  explicit JsonValue(const char* v) : type_(Type::kString), str_(v ? v : "") {}
  explicit JsonValue(std::string v) : type_(Type::kString), str_(std::move(v)) {}
  explicit JsonValue(JsonArray v) : type_(Type::kArray), arr_(std::move(v)) {}

  static JsonValue object() {
    JsonValue v;
    v.type_ = Type::kObject;
    return v;
  }
  static JsonValue array() {
    JsonValue v;
    v.type_ = Type::kArray;
    return v;
  }
  static JsonValue boolean(bool b) { return JsonValue(b); }
  static JsonValue number(double d) { return JsonValue(d); }
  static JsonValue integer(int64_t i) { return JsonValue(i); }
  static JsonValue string(std::string s) { return JsonValue(std::move(s)); }

  Type type() const { return type_; }
  bool is_null() const { return type_ == Type::kNull; }
  bool is_object() const { return type_ == Type::kObject; }
  bool is_array() const { return type_ == Type::kArray; }
  bool is_string() const { return type_ == Type::kString; }
  bool is_number() const { return type_ == Type::kNumber; }
  bool is_bool() const { return type_ == Type::kBool; }

  bool has(const std::string& key) const {
    return type_ == Type::kObject && obj_.find(key) != obj_.end();
  }

  const JsonValue& get(const std::string& key) const {
    static const JsonValue kNull;
    if (type_ != Type::kObject) return kNull;
    auto it = obj_.find(key);
    return it == obj_.end() ? kNull : it->second;
  }

  JsonValue& operator[](const std::string& key) {
    if (type_ != Type::kObject) {
      type_ = Type::kObject;
      obj_.clear();
    }
    return obj_[key];
  }

  void set(const std::string& key, JsonValue value) {
    if (type_ != Type::kObject) {
      type_ = Type::kObject;
      obj_.clear();
    }
    obj_[key] = std::move(value);
  }

  void push_back(JsonValue value) {
    if (type_ != Type::kArray) {
      type_ = Type::kArray;
      arr_.clear();
    }
    arr_.push_back(std::move(value));
  }

  size_t size() const { return type_ == Type::kArray ? arr_.size() : 0; }
  const JsonValue& operator[](size_t index) const {
    static const JsonValue kNull;
    return (type_ == Type::kArray && index < arr_.size()) ? arr_[index] : kNull;
  }

  std::vector<std::string> keys() const {
    std::vector<std::string> out;
    if (type_ != Type::kObject) return out;
    out.reserve(obj_.size());
    for (const auto& kv : obj_) out.push_back(kv.first);
    return out;
  }

  // Typed accessors with defaults: the document loader is total, never throws.
  double as_double(double fallback = 0.0) const {
    if (type_ == Type::kNumber) return num_;
    if (type_ == Type::kBool) return bool_ ? 1.0 : 0.0;
    return fallback;
  }
  int64_t as_int(int64_t fallback = 0) const {
    if (type_ == Type::kNumber) return static_cast<int64_t>(num_ < 0 ? num_ - 0.5 : num_ + 0.5);
    return fallback;
  }
  bool as_bool(bool fallback = false) const {
    if (type_ == Type::kBool) return bool_;
    if (type_ == Type::kNumber) return std::fabs(num_) > 0.0;
    return fallback;
  }
  std::string as_string(const std::string& fallback = std::string()) const {
    return type_ == Type::kString ? str_ : fallback;
  }

  double number_or(const std::string& key, double fallback) const {
    const JsonValue& v = get(key);
    return v.is_number() || v.is_bool() ? v.as_double(fallback) : fallback;
  }
  int64_t int_or(const std::string& key, int64_t fallback) const {
    const JsonValue& v = get(key);
    return v.is_number() ? v.as_int(fallback) : fallback;
  }
  bool bool_or(const std::string& key, bool fallback) const {
    const JsonValue& v = get(key);
    return v.is_bool() ? v.as_bool(fallback) : fallback;
  }
  std::string string_or(const std::string& key, const std::string& fallback) const {
    const JsonValue& v = get(key);
    return v.is_string() ? v.as_string(fallback) : fallback;
  }

  std::string dump(bool pretty = false, int indent = 0) const;

  /// Parse; returns false and fills `error` on malformed input.
  static bool parse(const std::string& text, JsonValue* out, std::string* error);

 private:
  static void dump_into(const JsonValue& v, std::string* out, bool pretty, int indent);
  Type type_ = Type::kNull;
  bool bool_ = false;
  double num_ = 0.0;
  std::string str_;
  JsonArray arr_;
  std::map<std::string, JsonValue> obj_;
};

/// Escape a string into a JSON literal.
void json_escape_into(const std::string& in, std::string* out);

}  // namespace dwh

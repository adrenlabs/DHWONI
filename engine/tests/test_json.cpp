// Copyright (c) 2026 Adren Labs. All rights reserved.
#include "test_harness.h"

#include "timeline/json.h"

using dwh::JsonValue;

namespace {
/// Disambiguates JsonValue's const array subscript from the string-key overload.
const JsonValue& index(const JsonValue& v, size_t i) { return v[i]; }
}  // namespace

TEST(json_parses_scalars_and_nesting) {
  JsonValue v;
  std::string error;
  CHECK(JsonValue::parse(R"({"a":1,"b":[true,false,null],"c":"x\n\"y\"","d":{"e":2.5}})", &v,
                         &error));
  CHECK_EQ(v.int_or("a", 0), 1);
  CHECK_EQ(v.get("b").size(), 3u);
  CHECK(v.get("b")[0].as_bool(false));
  CHECK(!v.get("b")[1].as_bool(true));
  CHECK(v.get("b")[2].is_null());
  CHECK_EQ(v.string_or("c", ""), std::string("x\n\"y\""));
  CHECK_NEAR(v.get("d").number_or("e", 0.0), 2.5, 1e-12);
}

TEST(json_rejects_malformed_input) {
  JsonValue v;
  std::string error;
  CHECK(!JsonValue::parse("{", &v, &error));
  CHECK(!error.empty());
  CHECK(!JsonValue::parse(R"({"a":})", &v, &error));
  CHECK(!JsonValue::parse("[]]", &v, &error));
}

TEST(json_rejects_excessive_depth) {
  JsonValue v;
  std::string error;
  std::string deep;
  for (int i = 0; i < 200; ++i) deep += "[";
  for (int i = 0; i < 200; ++i) deep += "]";
  CHECK(!JsonValue::parse(deep, &v, &error));
}

TEST(json_escapes_on_dump_and_reparses) {
  JsonValue v = JsonValue::object();
  v.set("text", JsonValue::string("quote \" slash \\ tab \t unicode \xE2\x9C\x93"));
  const std::string text = v.dump(false);
  JsonValue back;
  std::string error;
  CHECK(JsonValue::parse(text, &back, &error));
  CHECK_EQ(back.string_or("text", ""), "quote \" slash \\ tab \t unicode \xE2\x9C\x93");
}

TEST(json_pretty_dump_is_indented) {
  JsonValue v = JsonValue::object();
  v.set("a", JsonValue::integer(1));
  const std::string pretty = v.dump(true);
  CHECK(pretty.find("\n") != std::string::npos);
  CHECK(pretty.find("  ") != std::string::npos);
}

TEST(json_preserves_numbers) {
  JsonValue v;
  std::string error;
  CHECK(JsonValue::parse("[0,-12,3.25,1e-3,-2.5e2,9007199254740992]", &v, &error));
  CHECK_EQ(index(v, 0).as_int(-1), 0);
  CHECK_EQ(index(v, 1).as_int(0), -12);
  CHECK_NEAR(index(v, 2).as_double(0), 3.25, 1e-12);
  CHECK_NEAR(index(v, 3).as_double(0), 0.001, 1e-12);
  CHECK_NEAR(index(v, 4).as_double(0), -250.0, 1e-9);
  CHECK_EQ(index(v, 5).as_int(0), static_cast<int64_t>(9007199254740992LL));
}

TEST(json_unknown_keys_are_ignored) {
  JsonValue v;
  std::string error;
  CHECK(JsonValue::parse(R"({"known":7,"future":{"x":[1,2,3]}})", &v, &error));
  CHECK_EQ(v.int_or("known", 0), 7);
  CHECK_EQ(v.int_or("missing", 42), 42);
  CHECK_EQ(v.string_or("missing", "fallback"), std::string("fallback"));
  CHECK(!v.bool_or("missing", false));
}

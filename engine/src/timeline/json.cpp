// Copyright (c) 2026 Adren Labs. All rights reserved.
#include "timeline/json.h"

#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>

namespace dwh {
namespace {

constexpr int kMaxDepth = 64;

struct Parser {
  const char* p;
  const char* end;
  std::string* error;

  bool fail(const char* what) {
    if (error) {
      *error = std::string(what) + " at offset " +
               std::to_string(static_cast<long>(p - (end - static_cast<long>(0))));
    }
    return false;
  }

  void skip_ws() {
    while (p < end && (*p == ' ' || *p == '\t' || *p == '\n' || *p == '\r')) ++p;
  }

  bool parse_value(JsonValue* out, int depth);

  bool parse_string(std::string* out) {
    if (p >= end || *p != '"') return fail("expected string");
    ++p;
    out->clear();
    while (p < end) {
      const char c = *p++;
      if (c == '"') return true;
      if (c == '\\') {
        if (p >= end) return fail("truncated escape");
        const char e = *p++;
        switch (e) {
          case '"': out->push_back('"'); break;
          case '\\': out->push_back('\\'); break;
          case '/': out->push_back('/'); break;
          case 'b': out->push_back('\b'); break;
          case 'f': out->push_back('\f'); break;
          case 'n': out->push_back('\n'); break;
          case 'r': out->push_back('\r'); break;
          case 't': out->push_back('\t'); break;
          case 'u': {
            if (end - p < 4) return fail("truncated \\u escape");
            unsigned cp = 0;
            for (int i = 0; i < 4; ++i) {
              const char h = p[i];
              cp <<= 4;
              if (h >= '0' && h <= '9') cp |= static_cast<unsigned>(h - '0');
              else if (h >= 'a' && h <= 'f') cp |= static_cast<unsigned>(h - 'a' + 10);
              else if (h >= 'A' && h <= 'F') cp |= static_cast<unsigned>(h - 'A' + 10);
              else return fail("bad hex in \\u escape");
            }
            p += 4;
            // Encode as UTF-8; surrogate pairs are passed through as-is, which
            // is enough for the identifiers Dhwoni stores.
            if (cp < 0x80) {
              out->push_back(static_cast<char>(cp));
            } else if (cp < 0x800) {
              out->push_back(static_cast<char>(0xC0 | (cp >> 6)));
              out->push_back(static_cast<char>(0x80 | (cp & 0x3F)));
            } else {
              out->push_back(static_cast<char>(0xE0 | (cp >> 12)));
              out->push_back(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
              out->push_back(static_cast<char>(0x80 | (cp & 0x3F)));
            }
            break;
          }
          default:
            return fail("unknown escape");
        }
        continue;
      }
      if (static_cast<unsigned char>(c) < 0x20) return fail("raw control char in string");
      out->push_back(c);
    }
    return fail("unterminated string");
  }

  bool parse_number(JsonValue* out) {
    const char* start = p;
    if (p < end && (*p == '-' || *p == '+')) ++p;
    bool digits = false;
    while (p < end && *p >= '0' && *p <= '9') {
      ++p;
      digits = true;
    }
    if (p < end && *p == '.') {
      ++p;
      while (p < end && *p >= '0' && *p <= '9') {
        ++p;
        digits = true;
      }
    }
    if (p < end && (*p == 'e' || *p == 'E')) {
      ++p;
      if (p < end && (*p == '-' || *p == '+')) ++p;
      while (p < end && *p >= '0' && *p <= '9') ++p;
    }
    if (!digits) return fail("expected number");
    const std::string text(start, static_cast<size_t>(p - start));
    *out = JsonValue::number(std::strtod(text.c_str(), nullptr));
    return true;
  }
};

bool Parser::parse_value(JsonValue* out, int depth) {
  if (depth > kMaxDepth) return fail("nesting too deep");
  skip_ws();
  if (p >= end) return fail("unexpected end of input");
  const char c = *p;
  if (c == '{') {
    ++p;
    *out = JsonValue::object();
    skip_ws();
    if (p < end && *p == '}') {
      ++p;
      return true;
    }
    while (true) {
      skip_ws();
      std::string key;
      if (!parse_string(&key)) return false;
      skip_ws();
      if (p >= end || *p != ':') return fail("expected ':'");
      ++p;
      JsonValue value;
      if (!parse_value(&value, depth + 1)) return false;
      out->set(key, std::move(value));
      skip_ws();
      if (p < end && *p == ',') {
        ++p;
        continue;
      }
      if (p < end && *p == '}') {
        ++p;
        return true;
      }
      return fail("expected ',' or '}'");
    }
  }
  if (c == '[') {
    ++p;
    *out = JsonValue::array();
    skip_ws();
    if (p < end && *p == ']') {
      ++p;
      return true;
    }
    while (true) {
      JsonValue value;
      if (!parse_value(&value, depth + 1)) return false;
      out->push_back(std::move(value));
      skip_ws();
      if (p < end && *p == ',') {
        ++p;
        continue;
      }
      if (p < end && *p == ']') {
        ++p;
        return true;
      }
      return fail("expected ',' or ']'");
    }
  }
  if (c == '"') {
    std::string s;
    if (!parse_string(&s)) return false;
    *out = JsonValue::string(std::move(s));
    return true;
  }
  if (c == 't' && end - p >= 4 && std::strncmp(p, "true", 4) == 0) {
    p += 4;
    *out = JsonValue::boolean(true);
    return true;
  }
  if (c == 'f' && end - p >= 5 && std::strncmp(p, "false", 5) == 0) {
    p += 5;
    *out = JsonValue::boolean(false);
    return true;
  }
  if (c == 'n' && end - p >= 4 && std::strncmp(p, "null", 4) == 0) {
    p += 4;
    *out = JsonValue();
    return true;
  }
  return parse_number(out);
}

void write_indent(std::string* out, int indent) {
  out->append(static_cast<size_t>(indent) * 2, ' ');
}

}  // namespace

void json_escape_into(const std::string& in, std::string* out) {
  out->push_back('"');
  for (const char c : in) {
    switch (c) {
      case '"': out->append("\\\""); break;
      case '\\': out->append("\\\\"); break;
      case '\n': out->append("\\n"); break;
      case '\r': out->append("\\r"); break;
      case '\t': out->append("\\t"); break;
      case '\b': out->append("\\b"); break;
      case '\f': out->append("\\f"); break;
      default:
        if (static_cast<unsigned char>(c) < 0x20) {
          char buf[8];
          std::snprintf(buf, sizeof(buf), "\\u%04x", static_cast<unsigned>(c));
          out->append(buf);
        } else {
          out->push_back(c);
        }
    }
  }
  out->push_back('"');
}

void JsonValue::dump_into(const JsonValue& v, std::string* out, bool pretty, int indent) {
  switch (v.type_) {
    case Type::kNull:
      out->append("null");
      break;
    case Type::kBool:
      out->append(v.bool_ ? "true" : "false");
      break;
    case Type::kNumber: {
      if (std::isfinite(v.num_)) {
        const double truncated = static_cast<double>(static_cast<int64_t>(v.num_));
        if (std::fabs(v.num_ - truncated) < 1e-12 && std::fabs(v.num_) < 9.0e15) {
          char buf[32];
          std::snprintf(buf, sizeof(buf), "%lld", static_cast<long long>(v.num_));
          out->append(buf);
        } else {
          char buf[40];
          std::snprintf(buf, sizeof(buf), "%.10g", v.num_);
          out->append(buf);
        }
      } else {
        out->append("0");
      }
      break;
    }
    case Type::kString:
      json_escape_into(v.str_, out);
      break;
    case Type::kArray: {
      if (v.arr_.empty()) {
        out->append("[]");
        break;
      }
      out->push_back('[');
      for (size_t i = 0; i < v.arr_.size(); ++i) {
        if (i) out->push_back(',');
        if (pretty) {
          out->push_back('\n');
          write_indent(out, indent + 1);
        }
        dump_into(v.arr_[i], out, pretty, indent + 1);
      }
      if (pretty) {
        out->push_back('\n');
        write_indent(out, indent);
      }
      out->push_back(']');
      break;
    }
    case Type::kObject: {
      if (v.obj_.empty()) {
        out->append("{}");
        break;
      }
      out->push_back('{');
      bool first = true;
      for (const auto& kv : v.obj_) {
        if (!first) out->push_back(',');
        first = false;
        if (pretty) {
          out->push_back('\n');
          write_indent(out, indent + 1);
        }
        json_escape_into(kv.first, out);
        out->push_back(':');
        if (pretty) out->push_back(' ');
        dump_into(kv.second, out, pretty, indent + 1);
      }
      if (pretty) {
        out->push_back('\n');
        write_indent(out, indent);
      }
      out->push_back('}');
      break;
    }
  }
}

std::string JsonValue::dump(bool pretty, int indent) const {
  std::string out;
  out.reserve(4096);
  dump_into(*this, &out, pretty, indent);
  return out;
}

bool JsonValue::parse(const std::string& text, JsonValue* out, std::string* error) {
  Parser parser{text.data(), text.data() + text.size(), error};
  JsonValue value;
  if (!parser.parse_value(&value, 0)) return false;
  parser.skip_ws();
  if (parser.p != parser.end) {
    if (error) *error = "trailing characters after JSON value";
    return false;
  }
  *out = std::move(value);
  return true;
}

}  // namespace dwh

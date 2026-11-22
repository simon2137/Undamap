#include "iperf_json.h"
#include <cstdlib>
#include <cmath>

namespace iperf {

JsonValue::JsonValue(const JsonValue& other)
    : type_(other.type_), strVal_(other.strVal_), intVal_(other.intVal_),
      doubleVal_(other.doubleVal_), boolVal_(other.boolVal_),
      objectVal_(other.objectVal_), arrayVal_(other.arrayVal_) {}

JsonValue::~JsonValue() {}

JsonValue& JsonValue::operator[](const std::string& key) {
    type_ = OBJECT;
    return objectVal_[key];
}

JsonValue& JsonValue::operator[](size_t index) {
    type_ = ARRAY;
    if (index >= arrayVal_.size()) {
        arrayVal_.resize(index + 1);
    }
    return arrayVal_[index];
}

void JsonValue::push_back(const JsonValue& val) {
    type_ = ARRAY;
    arrayVal_.push_back(val);
}

bool JsonValue::asBool() const { return boolVal_; }
int64_t JsonValue::asInt() const { return intVal_; }
double JsonValue::asDouble() const { return doubleVal_; }
std::string JsonValue::asString() const { return strVal_; }

bool JsonValue::has(const std::string& key) const {
    return type_ == OBJECT && objectVal_.find(key) != objectVal_.end();
}

std::string JsonValue::serialize() const {
    return serializeInternal();
}

std::string JsonValue::serializeInternal() const {
    switch (type_) {
    case NULL_VAL: return "null";
    case BOOL: return boolVal_ ? "true" : "false";
    case INT: {
        std::ostringstream oss;
        oss << intVal_;
        return oss.str();
    }
    case DOUBLE: {
        std::ostringstream oss;
        if (std::floor(doubleVal_) == doubleVal_) {
            oss << static_cast<int64_t>(doubleVal_);
        } else {
            oss.precision(6);
            oss << doubleVal_;
        }
        return oss.str();
    }
    case STRING: {
        std::string escaped;
        for (char c : strVal_) {
            switch (c) {
            case '"': escaped += "\\\""; break;
            case '\\': escaped += "\\\\"; break;
            case '\n': escaped += "\\n"; break;
            case '\r': escaped += "\\r"; break;
            case '\t': escaped += "\\t"; break;
            default: escaped += c;
            }
        }
        return "\"" + escaped + "\"";
    }
    case ARRAY: {
        std::string result = "[";
        for (size_t i = 0; i < arrayVal_.size(); i++) {
            if (i > 0) result += ",";
            result += arrayVal_[i].serializeInternal();
        }
        return result + "]";
    }
    case OBJECT: {
        std::string result = "{";
        size_t count = 0;
        for (auto& pair : objectVal_) {
            if (count++ > 0) result += ",";
            result += "\"" + pair.first + "\":" + pair.second.serializeInternal();
        }
        return result + "}";
    }
    }
    return "";
}

void JsonValue::skipWhitespace(const std::string& json, size_t& pos) {
    while (pos < json.size() && (json[pos] == ' ' || json[pos] == '\t' ||
           json[pos] == '\n' || json[pos] == '\r')) {
        pos++;
    }
}

std::string JsonValue::parseString(const std::string& json, size_t& pos) {
    if (pos >= json.size() || json[pos] != '"') return "";
    pos++;
    std::string result;
    while (pos < json.size() && json[pos] != '"') {
        if (json[pos] == '\\') {
            pos++;
            if (pos >= json.size()) break;
            switch (json[pos]) {
            case '"': result += '"'; break;
            case '\\': result += '\\'; break;
            case '/': result += '/'; break;
            case 'n': result += '\n'; break;
            case 'r': result += '\r'; break;
            case 't': result += '\t'; break;
            case 'u': {
                if (pos + 4 < json.size()) {
                    std::string hex = json.substr(pos + 1, 4);
                    unsigned int cp = std::strtoul(hex.c_str(), nullptr, 16);
                    result += static_cast<char>(cp > 127 ? '?' : cp);
                    pos += 4;
                }
                break;
            }
            default: result += json[pos];
            }
        } else {
            result += json[pos];
        }
        pos++;
    }
    if (pos < json.size()) pos++;
    return result;
}

JsonValue JsonValue::parseNumber(const std::string& json, size_t& pos) {
    size_t start = pos;
    bool isDouble = false;
    if (pos < json.size() && json[pos] == '-') pos++;
    while (pos < json.size() && json[pos] >= '0' && json[pos] <= '9') pos++;
    if (pos < json.size() && json[pos] == '.') {
        isDouble = true;
        pos++;
        while (pos < json.size() && json[pos] >= '0' && json[pos] <= '9') pos++;
    }
    if (pos < json.size() && (json[pos] == 'e' || json[pos] == 'E')) {
        isDouble = true;
        pos++;
        if (pos < json.size() && (json[pos] == '+' || json[pos] == '-')) pos++;
        while (pos < json.size() && json[pos] >= '0' && json[pos] <= '9') pos++;
    }
    std::string numStr = json.substr(start, pos - start);
    if (isDouble) {
        return JsonValue(std::strtod(numStr.c_str(), nullptr));
    }
    return JsonValue(static_cast<int64_t>(std::strtoll(numStr.c_str(), nullptr, 10)));
}

JsonValue JsonValue::parseObject(const std::string& json, size_t& pos) {
    JsonValue obj;
    obj.type_ = OBJECT;
    pos++;
    skipWhitespace(json, pos);
    if (pos < json.size() && json[pos] == '}') {
        pos++;
        return obj;
    }
    while (pos < json.size()) {
        skipWhitespace(json, pos);
        std::string key = parseString(json, pos);
        skipWhitespace(json, pos);
        if (pos < json.size() && json[pos] == ':') pos++;
        skipWhitespace(json, pos);
        JsonValue val = parseValue(json, pos);
        obj.objectVal_[key] = val;
        skipWhitespace(json, pos);
        if (pos < json.size() && json[pos] == ',') {
            pos++;
            continue;
        }
        if (pos < json.size() && json[pos] == '}') {
            pos++;
            break;
        }
    }
    return obj;
}

JsonValue JsonValue::parseArray(const std::string& json, size_t& pos) {
    JsonValue arr;
    arr.type_ = ARRAY;
    pos++;
    skipWhitespace(json, pos);
    if (pos < json.size() && json[pos] == ']') {
        pos++;
        return arr;
    }
    while (pos < json.size()) {
        skipWhitespace(json, pos);
        arr.arrayVal_.push_back(parseValue(json, pos));
        skipWhitespace(json, pos);
        if (pos < json.size() && json[pos] == ',') {
            pos++;
            continue;
        }
        if (pos < json.size() && json[pos] == ']') {
            pos++;
            break;
        }
    }
    return arr;
}

JsonValue JsonValue::parseValue(const std::string& json, size_t& pos) {
    skipWhitespace(json, pos);
    if (pos >= json.size()) return JsonValue();

    char c = json[pos];
    if (c == '"') return JsonValue(parseString(json, pos));
    if (c == '{') return parseObject(json, pos);
    if (c == '[') return parseArray(json, pos);
    if (c == 't') { pos += 4; return JsonValue(true); }
    if (c == 'f') { pos += 5; return JsonValue(false); }
    if (c == 'n') { pos += 4; return JsonValue(); }
    if (c == '-' || (c >= '0' && c <= '9')) return parseNumber(json, pos);

    return JsonValue();
}

JsonValue JsonValue::parse(const std::string& json) {
    size_t pos = 0;
    return parseValue(json, pos);
}

} // namespace iperf

#ifndef IPERF_JSON_H
#define IPERF_JSON_H

#include <string>
#include <map>
#include <vector>
#include <sstream>
#include <cstdint>

namespace iperf {

class JsonValue {
public:
    enum Type { NULL_VAL, BOOL, INT, DOUBLE, STRING, ARRAY, OBJECT };

    JsonValue() : type_(NULL_VAL), intVal_(0), doubleVal_(0.0), boolVal_(false) {}
    explicit JsonValue(bool v) : type_(BOOL), intVal_(0), doubleVal_(0.0), boolVal_(v) {}
    explicit JsonValue(int64_t v) : type_(INT), intVal_(v), doubleVal_(0.0), boolVal_(false) {}
    explicit JsonValue(double v) : type_(DOUBLE), intVal_(0), doubleVal_(v), boolVal_(false) {}
    explicit JsonValue(const std::string& v) : type_(STRING), strVal_(v), intVal_(0), doubleVal_(0.0), boolVal_(false) {}
    explicit JsonValue(const char* v) : type_(STRING), strVal_(v), intVal_(0), doubleVal_(0.0), boolVal_(false) {}
    JsonValue(const JsonValue& other);
    ~JsonValue();

    JsonValue& operator[](const std::string& key);
    JsonValue& operator[](size_t index);
    void push_back(const JsonValue& val);

    Type getType() const { return type_; }
    bool asBool() const;
    int64_t asInt() const;
    double asDouble() const;
    std::string asString() const;

    std::string serialize() const;
    static JsonValue parse(const std::string& json);
    bool has(const std::string& key) const;

    std::map<std::string, JsonValue>& getObject() { return objectVal_; }
    std::vector<JsonValue>& getArray() { return arrayVal_; }

private:
    Type type_;
    std::string strVal_;
    int64_t intVal_;
    double doubleVal_;
    bool boolVal_;
    std::map<std::string, JsonValue> objectVal_;
    std::vector<JsonValue> arrayVal_;

    std::string serializeInternal() const;

    static JsonValue parseValue(const std::string& json, size_t& pos);
    static std::string parseString(const std::string& json, size_t& pos);
    static JsonValue parseNumber(const std::string& json, size_t& pos);
    static JsonValue parseObject(const std::string& json, size_t& pos);
    static JsonValue parseArray(const std::string& json, size_t& pos);
    static void skipWhitespace(const std::string& json, size_t& pos);
};

} // namespace iperf

#endif

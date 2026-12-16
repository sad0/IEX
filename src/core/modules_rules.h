#pragma once

// Pure rules of the EEex modules IEX adds (no engine access): tools/modulestest checks them.
//   ParseModuleLine: one switch line of override/EEex_Modules.lua (src/core/settings.cpp reads the file, never runs it).
//   UiScaleTarget: the UI size of the Scale module (src/core/ui_scale.cpp).
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <string>

namespace iex::modules {

inline std::string TrimSpaces(const std::string& s)
{
    const auto a = s.find_first_not_of(" \t\r\n");
    if (a == std::string::npos)
        return {};
    const auto b = s.find_last_not_of(" \t\r\n");
    return s.substr(a, b - a + 1);
}

inline bool IsNameChar(char c)
{
    return (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_';
}

// One switch: optional `EEex_Modules.` / `EEex_Modules[` prefix, the name (quoted in brackets or bare), `=`,
// true / false, an optional `,` or `;`. A `--` comment ends the line. Anything else is not a switch.
inline bool ParseModuleLine(std::string line, std::string& name, bool& value)
{
    const auto comment = line.find("--");
    if (comment != std::string::npos)
        line.erase(comment);
    line = TrimSpaces(line);
    const std::string prefix = "EEex_Modules";
    if (line.compare(0, prefix.size(), prefix) == 0) {
        line = line.substr(prefix.size());
        if (!line.empty() && line[0] == '.')
            line = line.substr(1);
    }
    std::size_t i = 0;
    if (i < line.size() && line[i] == '[') {
        ++i;
        while (i < line.size() && line[i] == ' ') ++i;
        if (i >= line.size() || (line[i] != '"' && line[i] != '\''))
            return false;
        const char quote = line[i++];
        const auto end = line.find(quote, i);
        if (end == std::string::npos)
            return false;
        name = line.substr(i, end - i);
        i = line.find(']', end);
        if (i == std::string::npos)
            return false;
        ++i;
    } else {
        const std::size_t start = i;
        while (i < line.size() && IsNameChar(line[i])) ++i;
        name = line.substr(start, i - start);
    }
    if (name.empty())
        return false;
    std::string rest = TrimSpaces(line.substr(i));
    if (rest.empty() || rest[0] != '=')
        return false;
    rest = TrimSpaces(rest.substr(1));
    while (!rest.empty() && (rest.back() == ',' || rest.back() == ';' || rest.back() == ' '))
        rest.pop_back();
    if (rest == "true") value = true;
    else if (rest == "false") value = false;
    else return false;
    return true;
}

enum class ScaleMode { Engine, Percent, Width };

// UI size for drawable size w x h when the engine has just chosen ew x eh (its 'Scale UI' rule). Percent: value
// 0..1 from the engine's scaled height (768, or 1024 wide under 4:3) to one UI pixel per screen pixel. Width:
// value = UI width. The height stays between those two engine heights; the aspect ratio is the engine's.
inline bool UiScaleTarget(ScaleMode mode, double value, int w, int h, std::uint16_t ew, std::uint16_t eh,
                          std::uint16_t& outW, std::uint16_t& outH)
{
    if (mode == ScaleMode::Engine || ew == 0 || eh == 0 || w <= 0 || h <= 0)
        return false;
    // The engine's width is truncated (1920 x 1058: 1393 x 768, not 1393.7): when it is the drawable size's own
    // aspect, use that one, so 100 % is exactly the drawable size (1920, not 1919).
    double ratio = static_cast<double>(ew) / eh;
    const double drawable = static_cast<double>(w) / h;
    if (std::abs(ew - eh * drawable) < 1.0)
        ratio = drawable;
    const double native = std::min(static_cast<double>(h), w / ratio);
    const double scaled = ratio < 4.0 / 3.0 ? 1024.0 / ratio : 768.0;
    const double lo = std::min(native, scaled), hi = std::max(native, scaled);
    double height = scaled;
    if (mode == ScaleMode::Percent)
        height = scaled + (native - scaled) * std::clamp(value, 0.0, 1.0);
    else
        height = value / ratio;
    height = std::clamp(height, lo, hi);
    const double width = height * ratio;
    if (height < 1 || width < 1 || width > 65535 || height > 65535)
        return false;
    outW = static_cast<std::uint16_t>(std::lround(width));
    outH = static_cast<std::uint16_t>(std::lround(height));
    if (outH == eh)
        outW = ew;  // the engine's own size (its truncated width): 0 % is exactly 'Scale UI'
    return true;
}

} // namespace iex::modules

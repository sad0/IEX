#include "game_files.h"

#include "iex_core.h"

#include <cctype>
#include <filesystem>
#include <system_error>

namespace iex {

namespace {

std::string Lower(std::string v)
{
    for (char& c : v)
        c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return v;
}

} // namespace

std::string ResolvePathNoCase(const std::string& base, const std::string& relative)
{
    namespace fs = std::filesystem;
    const std::string exact = base.empty() ? relative : base + "/" + relative;
#if defined(_WIN32)
    return exact;  // the file system already ignores case
#else
    std::error_code ec;
    if (fs::exists(fs::u8path(exact), ec))
        return exact;
    std::string current = base;
    std::size_t start = 0;
    while (start <= relative.size()) {
        std::size_t slash = relative.find('/', start);
        if (slash == std::string::npos)
            slash = relative.size();
        const std::string part = relative.substr(start, slash - start);
        start = slash + 1;
        if (part.empty())
            continue;
        const std::string candidate = current.empty() ? part : current + "/" + part;
        if (fs::exists(fs::u8path(candidate), ec)) {
            current = candidate;
            continue;
        }
        const std::string want = Lower(part);
        std::string found;
        for (const auto& entry : fs::directory_iterator(fs::u8path(current.empty() ? "." : current), ec)) {
            const std::string name = entry.path().filename().u8string();
            if (Lower(name) == want) {
                found = name;
                break;
            }
        }
        if (found.empty())
            return exact;
        current = current.empty() ? found : current + "/" + found;
    }
    return current;
#endif
}

std::string GameFile(const std::string& relative)
{
    return ResolvePathNoCase(GameDir(), relative);
}

} // namespace iex

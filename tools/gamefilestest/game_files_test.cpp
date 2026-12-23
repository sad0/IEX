// Host test: ResolvePathNoCase finds game files whatever their case on a case-sensitive file system
// (IEX-releases #6: native Linux on btrfs). Linux only: Windows file names already ignore case.
#include "game_files.h"

#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <string>

namespace iex {
const std::string& GameDir()
{
    static std::string dir;
    return dir;
}
} // namespace iex

namespace fs = std::filesystem;
int g_failed = 0;

void Expect(const std::string& got, const std::string& want, const char* what)
{
    if (got != want) {
        std::printf("FAIL %s: got %s, want %s\n", what, got.c_str(), want.c_str());
        ++g_failed;
    }
}

int main()
{
#if defined(_WIN32)
    return 0;
#else
    const fs::path root = fs::temp_directory_path() / "iex game files test" / "Baldur's Gate II Enhanced Edition";
    fs::remove_all(root.parent_path());
    fs::create_directories(root / "iex" / "engine");
    fs::create_directories(root / "override");
    std::ofstream(root / "iex" / "engine" / "linux64-bg2ee-2.7.3.iexd") << "x";
    std::ofstream(root / "iex" / "IEX_Main.lua") << "x";
    std::ofstream(root / "override" / "iexhaste.2da") << "x";
    std::ofstream(root / "override" / "EEex_Modules.LUA") << "x";
    std::ofstream(root / "override" / "STATS.IDS") << "x";
    const std::string base = root.string();

    Expect(iex::ResolvePathNoCase(base, "IEX/engine"), base + "/iex/engine", "folder in lower case");
    Expect(iex::ResolvePathNoCase(base, "IEX/IEX_Main.lua"), base + "/iex/IEX_Main.lua", "file in a lower-case folder");
    Expect(iex::ResolvePathNoCase(base, "override/IEXHASTE.2DA"), base + "/override/iexhaste.2da", "lower-case file");
    Expect(iex::ResolvePathNoCase(base, "override/EEex_Modules.lua"), base + "/override/EEex_Modules.LUA", "mixed case");
    Expect(iex::ResolvePathNoCase(base, "override/STATS.IDS"), base + "/override/STATS.IDS", "exact name");
    Expect(iex::ResolvePathNoCase(base, "override/X-STATS.2DA"), base + "/override/X-STATS.2DA", "missing file");
    Expect(iex::ResolvePathNoCase(base, "Missing/IEX_Main.lua"), base + "/Missing/IEX_Main.lua", "missing folder");

    fs::remove_all(root.parent_path());
    if (g_failed)
        return EXIT_FAILURE;
    std::printf("game files: all passed\n");
    return 0;
#endif
}

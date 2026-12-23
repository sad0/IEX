#pragma once
// Files of the game folder, found the way the engine finds them. Windows file names ignore case; on Linux the
// engine itself looks a name up without case when the exact one is missing (CFile::Open scandir), and WeiDU / mod
// managers write the same file as `override/IEXHASTE.2DA`, `override/iexhaste.2da` or `IEX/...` vs `iex/...`
// depending on the mod and the platform (case-sensitive btrfs / ext4: IEX-releases #6). IEX reads its own files
// through these helpers so that a different case never turns a feature off.
#include <string>

namespace iex {

// `relative` (forward slashes, e.g. "override/IEXHASTE.2DA" or "IEX/engine") under `base`: the exact path when it
// exists, else on Linux each missing part matched without case against its folder's entries. Returns the exact
// joined path when nothing matches (callers then fail to open it, as before).
std::string ResolvePathNoCase(const std::string& base, const std::string& relative);

// Same, under the game folder (GameDir()).
std::string GameFile(const std::string& relative);

} // namespace iex

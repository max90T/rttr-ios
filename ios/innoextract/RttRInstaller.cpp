// C interface to innoextract's extraction code (src/cli/extract.cpp), so the Swift app can unpack an Inno Setup installer.
// Does what `innoextract --silent -d <outputDir> -I <pattern> ... <installer>` does.

#include "RttRInstaller.h"

#include <cstdio>
#include <exception>
#include <mutex>
#include <string>

#include "cli/extract.hpp"
#include "setup/version.hpp"
#include "util/console.hpp"
#include "util/log.hpp"

namespace {
void setMessage(char* message, size_t size, const char* text)
{
    if(message && size)
        std::snprintf(message, size, "%s", text);
}
} // namespace

extern "C" RttRInstallerResult RttRExtractInstaller(const char* installerPath, const char* outputDir,
                                                    const char* const* includes, int includeCount, char* message,
                                                    size_t messageSize)
{
    // innoextract keeps global state (log settings, warning buffers), so only one extraction may run at a time
    static std::mutex extractionMutex;
    std::lock_guard<std::mutex> lock(extractionMutex);

    setMessage(message, messageSize, "");
    if(!installerPath || !outputDir)
    {
        setMessage(message, messageSize, "Missing path");
        return RttRInstallerFailed;
    }

    // No console output (the app has no terminal), no progress bar
    color::init(color::disable, color::disable);
    logger::quiet = true;

    extract_options options;
    options.extract = true;
    options.silent = true;
    options.quiet = true;
    options.codepage = 0; // detect from the installer
    // The GOG data files are flagged as temporary, innoextract skips those unless asked
    options.extract_temp = true;
    // The game files of GOG installers are not Inno Setup files but GOG Galaxy chunks (described in the installer's
    // goggame-*.hashdb) that innoextract puts back together
    options.gog_galaxy = true;
    options.filenames.set_expand(true);
    options.output_dir = outputDir;
    for(int i = 0; i < includeCount; ++i)
        options.include.push_back(includes[i]);

    try
    {
        process_file(installerPath, options);
    } catch(const format_error& e)
    {
        setMessage(message, messageSize, e.what());
        return RttRInstallerBadFormat;
    } catch(const setup::version_error&)
    {
        // Thrown for files without the Inno Setup signature and for unknown versions
        setMessage(message, messageSize, "Not an Inno Setup installer or unsupported version");
        return RttRInstallerBadFormat;
    } catch(const std::exception& e)
    {
        setMessage(message, messageSize, e.what());
        return RttRInstallerFailed;
    } catch(...)
    {
        setMessage(message, messageSize, "Unknown error");
        return RttRInstallerFailed;
    }
    return RttRInstallerOK;
}

#ifndef RTTRINSTALLER_H
#define RTTRINSTALLER_H

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Result of RttRExtractInstaller.
typedef enum {
    RttRInstallerOK = 0,
    /// Not an Inno Setup installer, or a version innoextract does not know
    RttRInstallerBadFormat = 1,
    /// Any other failure (file cannot be opened, disk full, installer needs more slice files ...)
    RttRInstallerFailed = 2,
} RttRInstallerResult;

/// Extracts the files of an Inno Setup installer (e.g. the GOG setup_*.exe) that match one of `includes` into
/// `outputDir` (created if needed). Matching is done on the installation path without case, a pattern like "DATA"
/// takes the folder DATA and everything below it. Names keep the case of the installer.
/// Blocks until done. On failure `message` (if not NULL) receives an English description for the log.
RttRInstallerResult RttRExtractInstaller(const char* installerPath, const char* outputDir, const char* const* includes,
                                         int includeCount, char* message, size_t messageSize);

#ifdef __cplusplus
}
#endif

#endif

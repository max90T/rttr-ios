import Foundation

/// Calls into the C++ game (see Bridge/RttRLauncher.h).
nonisolated enum GameLauncher {
    private static let supportedLanguages: Set<String> = [
        "cs", "de", "en", "en_GB", "es", "et", "fi", "fr", "he", "hu",
        "it", "ka", "ko", "la", "lo", "lt", "nb", "nds", "nl", "pl",
        "pt", "pt_BR", "ru", "sk", "sl", "sv", "tr", "zh_CN",
    ]

    /// Runs the game until it quits and returns its exit code.
    static func run(userDataDirectory: URL? = nil) -> Int32 {
        // Game files imported by ImportView, unless RTTR_GAME_DIR is already set
        setenv("RTTR_GAME_DIR", GameData.directory.path(percentEncoded: false), 0)
        // User data (saves, maps, config, etc.) in iCloud Drive or local fallback, unless overridden
        if let userDataDirectory {
            setenv("RTTR_USERDATA_DIR", userDataDirectory.path(percentEncoded: false), 0)
        }
        // Pass the OS preferred language so "System language" works on iOS without altering POSIX LANG/LC_ALL
        setenv("RTTR_SYSTEM_LANGUAGE", preferredGameLanguage(), 0)

        let arguments = gameArguments(from: CommandLine.arguments)
        var argv = arguments.map { strdup($0) } + [nil]
        defer { argv.forEach { free($0) } }
        return RttRRunGame(Int32(arguments.count), &argv)
    }

    /// Maps the ordered system languages to the best matching RttR language code.
    static func preferredGameLanguage(from preferredLanguages: [String] = Locale.preferredLanguages) -> String {
        for identifier in preferredLanguages {
            if let match = matchGameLanguage(for: identifier) {
                return match
            }
        }
        return "en"
    }

    private static func matchGameLanguage(for identifier: String) -> String? {
        let components = Locale.Components(identifier: identifier)
        guard let language = components.languageComponents.languageCode?.identifier.lowercased() else {
            return nil
        }
        let script = components.languageComponents.script?.identifier
        let region = components.languageComponents.region?.identifier.uppercased()

        if language == "zh" {
            if script == "Hant" || ["TW", "HK", "MO"].contains(region) {
                return nil
            }
            if script == "Hans" || ["CN", "SG", "MY"].contains(region) || (script == nil && region == nil) {
                return "zh_CN"
            }
            return nil
        }

        if language == "nb" || language == "no" {
            return "nb"
        }
        if language == "iw" {
            return "he"
        }

        if let region {
            let regionalCode = "\(language)_\(region)"
            if supportedLanguages.contains(regionalCode) {
                return regionalCode
            }
        }

        return supportedLanguages.contains(language) ? language : nil
    }

    /// Drops system arguments like `-NSFoo value` or `-AppleLanguages (de)`, which the game's
    /// option parser would reject. Game options use `--name` or a single letter (`-m`).
    private static func gameArguments(from arguments: [String]) -> [String] {
        var result = Array(arguments.prefix(1))
        var index = 1
        while index < arguments.count {
            let argument = arguments[index]
            if argument.hasPrefix("-"), !argument.hasPrefix("--"), argument.count > 2 {
                index += 2  // system option and its value
            } else {
                result.append(argument)
                index += 1
            }
        }
        return result
    }
}

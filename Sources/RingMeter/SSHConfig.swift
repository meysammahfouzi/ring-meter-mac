import Foundation

/// Reads the `Host` aliases from the user's `~/.ssh/config`. Only the names are read.
enum SSHConfig {
    static func hostAliases() -> [String] {
        let path = NSHomeDirectory() + "/.ssh/config"
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return [] }
        return hostAliases(in: text)
    }

    /// Plain aliases from `Host` lines: patterns (`*`, `?`, `!`) and names ssh could read as options are skipped.
    /// `Include` lines are not followed.
    static func hostAliases(in text: String) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            // The keyword ends at the first space, tab or "="; the rest are space-separated names.
            guard let split = line.firstIndex(where: { $0 == " " || $0 == "\t" || $0 == "=" }),
                  line[..<split].lowercased() == "host" else { continue }
            let names = line[line.index(after: split)...]
                .split(whereSeparator: { $0 == " " || $0 == "\t" })
            for alias in names {
                let name = String(alias)
                if name.contains(where: { "*?!".contains($0) }) { continue }
                guard RemoteSampler.isSafeAlias(name), seen.insert(name).inserted else { continue }
                result.append(name)
            }
        }
        return result
    }
}

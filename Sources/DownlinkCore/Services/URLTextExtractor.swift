import Foundation

public enum URLTextExtractor {
    private static let explicitURLRegex = try! NSRegularExpression(
        pattern: ##"(?i)https?://[A-Za-z0-9\-._~:/?#\[\]@!$&'()*+,;=%]+"##
    )
    private static let bareURLRegex = try! NSRegularExpression(
        pattern: ##"(?i)(?<![A-Za-z0-9@._/:-])(?:www\.)?(?:[A-Za-z0-9-]+\.)+[A-Za-z]{2,}(?:/[A-Za-z0-9\-._~:/?#\[\]@!$&'()*+,;=%]*)?"##
    )

    /// Extracts the first valid HTTP(S) URL from a pasted link or share text.
    ///
    /// Share text commonly contains a title, a share code and an escaped URL such
    /// as `https\://v.douyin.com/...`. Only HTTP(S) URLs with a non-empty host
    /// are returned; email addresses and bare share codes are ignored.
    public static func extract(from text: String) -> URL? {
        let normalized = normalize(text)
        if let url = firstURL(in: normalized, regex: explicitURLRegex, prependScheme: false) {
            return url
        }
        return firstURL(in: normalized, regex: bareURLRegex, prependScheme: true)
    }

    private static func normalize(_ text: String) -> String {
        var value = text
            .replacingOccurrences(of: "\u{200B}", with: "")
            .replacingOccurrences(of: "\u{FEFF}", with: "")

        // Handle JSON-style escapes and the backslash copied by some share sheets.
        value = value.replacingOccurrences(of: "\\\\", with: "\\")
        value = value.replacingOccurrences(of: "\\/", with: "/")
        value = value.replacingOccurrences(of: "\\:", with: ":")

        return value
            .replacingOccurrences(of: "：", with: ":")
            .replacingOccurrences(of: "／", with: "/")
            .replacingOccurrences(of: "．", with: ".")
    }

    private static func firstURL(
        in text: String,
        regex: NSRegularExpression,
        prependScheme: Bool
    ) -> URL? {
        let fullRange = NSRange(text.startIndex..<text.endIndex, in: text)
        for match in regex.matches(in: text, range: fullRange) {
            guard let range = Range(match.range, in: text) else { continue }
            let raw = trimTrailingPunctuation(String(text[range]))
            guard let url = makeURL(from: raw, prependScheme: prependScheme) else {
                continue
            }
            return url
        }
        return nil
    }

    private static func makeURL(from raw: String, prependScheme: Bool) -> URL? {
        guard !raw.isEmpty else { return nil }

        let lowercased = raw.lowercased()
        let candidate = prependScheme
            && !lowercased.hasPrefix("http://")
            && !lowercased.hasPrefix("https://")
            ? "https://\(raw)"
            : raw

        guard let components = URLComponents(string: candidate),
              let scheme = components.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              let host = components.host,
              !host.isEmpty,
              components.url != nil else {
            return nil
        }
        return components.url
    }

    private static func trimTrailingPunctuation(_ value: String) -> String {
        var result = value
        var changed = true
        let simplePunctuation = Set(".,;:!?\"'#>")
        let chinesePunctuation = Set("，。；：！？、）】》」』")

        while changed, let last = result.last {
            changed = false

            if simplePunctuation.contains(last) {
                result.removeLast()
                changed = true
                continue
            }
            if chinesePunctuation.contains(last) {
                result.removeLast()
                changed = true
                continue
            }
            if last == ")" || last == "]" || last == "}" {
                let opening: Character = last == ")" ? "(" : (last == "]" ? "[" : "{")
                let opens = result.filter { $0 == opening }.count
                let closes = result.filter { $0 == last }.count
                if closes > opens {
                    result.removeLast()
                    changed = true
                }
            }
        }
        return result
    }
}

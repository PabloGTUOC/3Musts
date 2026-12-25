import Foundation

/// Extracts an invite code from a universal link (`https://.../invite/{code}`),
/// a custom scheme URL (`threemusts://invite/{code}`), or a raw code string.
public enum InviteCodeParser {
    public static func extractCode(from url: URL) -> String? {
        let scheme = url.scheme?.lowercased()

        if scheme == "threemusts" {
            let host = url.host?.lowercased()
            let parts = url.pathComponents.filter { $0 != "/" }
            if host == "invite", let first = parts.first, !first.isEmpty {
                return cleanCode(first)
            }
            if parts.count >= 2 && parts[0].lowercased() == "invite" {
                return cleanCode(parts[1])
            }
            if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
               let queryCode = comps.queryItems?.first(where: { $0.name == "code" })?.value {
                return cleanCode(queryCode)
            }
            return nil
        }

        if scheme == "http" || scheme == "https" {
            let parts = url.pathComponents.filter { $0 != "/" }
            if let idx = parts.firstIndex(where: { $0.lowercased() == "invite" }),
               idx + 1 < parts.count {
                return cleanCode(parts[idx + 1])
            }
            return nil
        }

        return nil
    }

    public static func extractCode(from rawInput: String) -> String? {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let url = URL(string: trimmed), url.scheme != nil {
            return extractCode(from: url)
        }

        // Handle domain/invite/CODE pasted without a scheme
        if let range = trimmed.range(of: "/invite/", options: [.caseInsensitive]) {
            let after = String(trimmed[range.upperBound...])
            let firstSegment = after.split(whereSeparator: { $0 == "/" || $0 == "?" || $0 == "#" }).first
            return firstSegment.flatMap { cleanCode(String($0)) }
        }

        // Bare code: single non-whitespace token
        if trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) != nil {
            return nil
        }
        return cleanCode(trimmed)
    }

    private static func cleanCode(_ raw: String) -> String? {
        let cleaned = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .removingPercentEncoding ?? raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let final = cleaned.trimmingCharacters(in: CharacterSet(charactersIn: "/ \t\r\n"))
        guard !final.isEmpty else { return nil }
        return final
    }
}

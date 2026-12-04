import Foundation

/// Small terminal helpers: colors (only on a real terminal, and never with NO_COLOR) and prompts.
enum Term {
    static let interactive = isatty(STDIN_FILENO) != 0 && isatty(STDOUT_FILENO) != 0
    static let color = isatty(STDOUT_FILENO) != 0 && ProcessInfo.processInfo.environment["NO_COLOR"] == nil

    private static func wrap(_ code: String, _ s: String) -> String {
        color ? "\u{1B}[\(code)m\(s)\u{1B}[0m" : s
    }
    static func bold(_ s: String) -> String { wrap("1", s) }
    static func dim(_ s: String) -> String { wrap("2", s) }
    static func green(_ s: String) -> String { wrap("32", s) }
    static func yellow(_ s: String) -> String { wrap("33", s) }
    static func cyan(_ s: String) -> String { wrap("36", s) }
    /// A command the user can type, e.g. `screentag setup`.
    static func cmd(_ s: String) -> String { color ? cyan(s) : "`\(s)`" }

    /// Asks a question. Enter keeps the default; returns nil at end of input (Ctrl-D).
    static func ask(_ question: String, default value: String? = nil) -> String? {
        let hint = value.map { $0.isEmpty ? "" : dim(" [\($0)]") } ?? ""
        print("\(question)\(hint): ", terminator: "")
        fflush(stdout)
        guard let line = readLine() else { print(""); return nil }
        let answer = line.trimmingCharacters(in: .whitespaces)
        return answer.isEmpty ? (value ?? "") : answer
    }

    /// Yes/no question. Returns nil at end of input.
    static func confirm(_ question: String, default yes: Bool) -> Bool? {
        while true {
            print("\(question) \(dim(yes ? "[Y/n]" : "[y/N]")) ", terminator: "")
            fflush(stdout)
            guard let line = readLine() else { print(""); return nil }
            switch line.trimmingCharacters(in: .whitespaces).lowercased() {
            case "": return yes
            case "y", "yes": return true
            case "n", "no": return false
            default: print("  Please answer y or n.")
            }
        }
    }

    static func heading(_ s: String) { print("\n" + bold(s)) }
}

import Foundation
import MinaCore

/// What kind of thing a task is, for its icon in the briefing: from its pull request, its session, its repetition,
/// its steps and the first word of its title (English and German).
public enum TaskKind: String, Sendable, CaseIterable {
    case review, session, call, mail, write, buy, meet, repeating, steps, plain

    public init(_ task: TaskItem, pullRequest: String? = nil, hasSession: Bool = false) {
        if case .some = PullRequestLink.first(in: [task.source?.url, pullRequest, task.title, task.body]) {
            self = .review
        } else if let kind = Self.byWord(task.title) {
            self = kind
        } else if hasSession {
            self = .session
        } else if task.repeatRule != nil {
            self = .repeating
        } else if task.steps.count >= 2 {
            self = .steps
        } else {
            self = .plain
        }
    }

    /// An SF Symbol.
    public var symbol: String {
        switch self {
        case .review: "arrow.triangle.pull"
        case .session: "terminal"
        case .call: "phone"
        case .mail: "envelope"
        case .write: "pencil.line"
        case .buy: "cart"
        case .meet: "person.2"
        case .repeating: "repeat"
        case .steps: "checklist"
        case .plain: "circle"
        }
    }

    private static let words: [(TaskKind, [String])] = [
        (.review, ["review", "reviewen", "prüfen", "check"]),
        (.call, ["call", "phone", "ring", "anrufen", "telefonieren", "telefon"]),
        (.mail, ["mail", "email", "e-mail", "answer", "reply", "respond", "antworten", "beantworten"]),
        (.write, ["write", "draft", "document", "explain", "schreiben", "entwerfen", "dokumentieren", "erklären"]),
        (.buy, ["buy", "order", "kaufen", "bestellen", "besorgen", "einkaufen"]),
        (.meet, ["meet", "visit", "treffen", "besuchen", "termin"]),
    ]

    /// The kind its title's first word names ("Answer Alex"), else its last ("Alex anrufen").
    static func byWord(_ title: String) -> TaskKind? {
        let words = title.lowercased().split { !$0.isLetter && $0 != "-" }.map(String.init)
        for word in [words.first, words.last].compactMap(\.self) {
            if let kind = Self.words.first(where: { $0.1.contains(word) })?.0 { return kind }
        }
        return nil
    }
}

import Foundation
import MinaCore

/// Pure edits and texts behind the context views.
enum ContextEditing {
    /// One entry per non-empty line, trimmed.
    static func lines(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Adds a repository unless one with the same id is there; the first one becomes the working repository.
    static func adding(_ repository: RepositoryRef, to repositories: [RepositoryRef]) -> [RepositoryRef] {
        guard !repositories.contains(where: { $0.id == repository.id }) else { return repositories }
        var repository = repository
        repository.working = repositories.allSatisfy { !$0.working }
        return repositories + [repository]
    }

    /// Makes `id` the working repository (at most one); choosing the working one again clears it.
    static func togglingWorking(_ id: String, in repositories: [RepositoryRef]) -> [RepositoryRef] {
        let wasWorking = repositories.first { $0.id == id }?.working ?? false
        return repositories.map { repository in
            var repository = repository
            repository.working = !wasWorking && repository.id == id
            return repository
        }
    }

    /// The summary line of a context in the list: working repository, number of topics, host.
    static func summary(of context: ContextItem, hostNames: [String: String]) -> String {
        var parts: [String] = []
        if let working = context.workingRepository { parts.append(working.displayName) }
        switch context.knowledge.count {
        case 0: break
        case 1: parts.append(String(localized: "1 topic"))
        case let count: parts.append(String(localized: "\(count) topics"))
        }
        if let host = context.host { parts.append(hostNames[host] ?? host) }
        if parts.isEmpty, context.workingRepository == nil, let repository = context.repositories.first {
            parts.append(repository.displayName)
        }
        if !context.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            parts.append(String(localized: "notes", comment: "A context has notes"))
        }
        return parts.isEmpty ? String(localized: "Nothing set yet") : parts.joined(separator: " · ")
    }
}

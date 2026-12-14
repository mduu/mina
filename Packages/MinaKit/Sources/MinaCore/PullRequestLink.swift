import Foundation

/// A GitHub pull request a task is about: the first `https://github.com/<owner>/<repo>/pull/<number>` link in its
/// texts (source, linked pull request, notes), for *Review in Sylvra*.
public struct PullRequestLink: Hashable, Sendable {
    public var url: URL
    public var repository: String
    public var number: Int

    public init?(_ url: URL) {
        guard url.scheme == "https", url.host()?.lowercased() == "github.com" else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard parts.count >= 4, parts[2] == "pull", let number = Int(parts[3]), number > 0 else { return nil }
        repository = "\(parts[0])/\(parts[1])"
        self.number = number
        guard let clean = URL(string: "https://github.com/\(repository)/pull/\(number)") else { return nil }
        self.url = clean
    }

    /// The first pull request link in the texts, in their order.
    public static func first(in texts: [String?]) -> PullRequestLink? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return nil
        }
        for text in texts.compactMap(\.self) {
            let range = NSRange(text.startIndex..., in: text)
            for match in detector.matches(in: text, range: range) {
                if let url = match.url, let link = PullRequestLink(url) { return link }
            }
        }
        return nil
    }
}

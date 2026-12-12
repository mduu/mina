/// Widths of side columns beside a main column (Today's meetings and briefing, pure): each keeps the width the user
/// dragged while it fits; when the space is short they give way, in proportion to what they have above `minimum`.
public enum SideColumns {
    public static func widths(_ wanted: [Double], available: Double, main: Double, minimum: Double) -> [Double] {
        let excess = wanted.reduce(0, +) + main - available
        let slack = wanted.map { max($0 - minimum, 0) }
        let totalSlack = slack.reduce(0, +)
        guard excess > 0, totalSlack > 0 else { return wanted }
        let cut = min(excess, totalSlack)
        return zip(wanted, slack).map { width, part in width - cut * part / totalSlack }
    }
}

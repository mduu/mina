/// The payload of a dragged task, as a plain string, shared by the slices that drag tasks (task lists) and those
/// that take them (the sidebar's lists, the week calendar's days).
public enum TaskDrag {
    public static func payload(_ id: ItemID) -> String { "task:\(id.rawValue)" }

    /// The task ids among dropped payloads; other payloads (lists, groups) are ignored.
    public static func taskIDs(_ payloads: [String]) -> [ItemID] {
        payloads.compactMap { payload in
            guard payload.hasPrefix("task:") else { return nil }
            return ItemID(String(payload.dropFirst("task:".count)))
        }
    }
}

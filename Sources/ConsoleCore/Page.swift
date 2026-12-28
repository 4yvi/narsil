/// A few rows of a longer list. A page past the end is the last one, so the list may shrink under it.
public struct Page: Equatable, Sendable {
    public let index: Int
    public let total: Int
    private let size: Int

    public init(_ index: Int, of total: Int, size: Int) {
        self.total = total
        self.size = size
        self.index = max(0, min(index, (total - 1) / size))
    }

    public var range: Range<Int> { index * size..<min(total, (index + 1) * size) }
    public var isFirst: Bool { index == 0 }
    public var isLast: Bool { range.upperBound == total }

    /// "6–10 of 71", "71 of 71", or only "3" when there is nothing to turn to.
    public var title: String { title(to: "–") }
    /// The same to be read aloud.
    public var spokenTitle: String { title(to: " to ") }

    private func title(to dash: String) -> String {
        if isFirst, isLast { return "\(total)" }
        let first = range.lowerBound + 1
        return (range.count == 1 ? "\(first)" : "\(first)\(dash)\(range.upperBound)") + " of \(total)"
    }
}

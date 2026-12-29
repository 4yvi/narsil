import Foundation
import Testing
@testable import ConsoleCore

@Test func linkNamesAProcess() throws {
    func pid(_ link: String) throws -> Int32? { TabLink.pid(from: try #require(URL(string: link))) }
    #expect(try pid("narsil://tab?pid=4321") == 4321)
    #expect(try pid("narsil://tab?from=x&pid=4321") == 4321)
    for wrong in ["narsil://tab", "narsil://tab?pid=", "narsil://tab?pid=1", "narsil://tab?pid=-5", "narsil://tab?pid=12a",
                  "narsil://tab?pid=2147483648", "narsil://window?pid=4321", "narsil://tab/x?pid=4321", "https://tab?pid=4321"] {
        #expect(try pid(wrong) == nil, "\(wrong)")
    }
}

@Test func tabIsFoundAboveTheProcess() {
    let outer = UUID(), inner = UUID()
    let parents: [Int32: Int32] = [50: 40, 40: 30, 30: 20, 20: 1, 60: 1]
    let shells = [20: outer, 40: inner] as [Int32: UUID]
    #expect(TabLink.tab(of: 50, shells: shells) { parents[$0] } == inner)
    #expect(TabLink.tab(of: 20, shells: shells) { parents[$0] } == outer)
    // Up to the first process, and a process that is gone.
    #expect(TabLink.tab(of: 60, shells: shells) { parents[$0] } == nil)
    #expect(TabLink.tab(of: 70, shells: shells) { parents[$0] } == nil)
}

@Test func searchForATabHasAnEnd() {
    let tab = UUID(), start: Int32 = 1000
    let last = start - Int32(TabLink.mostSteps) + 1
    #expect(TabLink.tab(of: start, shells: [last: tab]) { $0 - 1 } == tab)
    #expect(TabLink.tab(of: start, shells: [last - 1: tab]) { $0 - 1 } == nil)
}

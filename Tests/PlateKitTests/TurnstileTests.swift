import Testing
@testable import PlateKit

@Suite struct TurnstileTests {
    private actor Counter {
        var inside = 0, most = 0, total = 0
        func enter() { inside += 1; most = max(most, inside); total += 1 }
        func leave() { inside -= 1 }
    }

    private struct Refused: Error {}

    @Test func oneAtATimeAndEveryoneGetsThrough() async throws {
        let turnstile = Turnstile(), counter = Counter()
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<40 {
                group.addTask {
                    try await turnstile.alone {
                        await counter.enter()
                        await Task.yield()
                        await counter.leave()
                    }
                }
            }
            try await group.waitForAll()
        }
        #expect(await counter.most == 1)
        #expect(await counter.total == 40)
    }

    @Test func workThatThrowsStillLetsTheNextCallerIn() async throws {
        let turnstile = Turnstile()
        await #expect(throws: Refused.self) { try await turnstile.alone { throw Refused() } }
        #expect(try await turnstile.alone { 7 } == 7)
    }

    @Test func aCallerCancelledWhileWaitingGivesUpAndTheQueueMovesOn() async throws {
        let turnstile = Turnstile()
        #expect(await turnstile.enter())
        let waiter = Task { try await turnstile.alone { 1 } }
        // Long enough for the waiter to be standing in line.
        try await Task.sleep(for: .milliseconds(100))
        waiter.cancel()
        await #expect(throws: CancellationError.self) { try await waiter.value }
        await turnstile.leave()
        #expect(try await turnstile.alone { 2 } == 2)
    }
}

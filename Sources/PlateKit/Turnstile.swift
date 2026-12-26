/// Lets one caller through at a time; the rest wait their turn without holding a thread.
///
/// Why it exists: on the phone, six plates in view meant six verifier requests at once, one for each of the six
/// threads Swift's tasks share. None of the six came back (the app's own stall record showed six open and nothing
/// else moving), and the app stood still for good. One request at a time cannot do that.
///
/// Not re-entrant: work run through `alone` must not call `alone` on the same turnstile, or it waits for itself.
actor Turnstile {
    private var busy = false
    private var waiting: [(id: Int, resume: CheckedContinuation<Bool, Never>)] = []
    private var nextID = 0

    /// Waits for a turn. False when the task was cancelled while waiting: the caller has no turn and must not leave.
    func enter() async -> Bool {
        guard busy else {
            busy = true
            return true
        }
        nextID += 1
        let id = nextID
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                // Cancelled before it could queue: the handler below has already run and found nothing to remove.
                if Task.isCancelled { continuation.resume(returning: false) } else { waiting.append((id, continuation)) }
            }
        } onCancel: {
            Task { await self.abandon(id) }
        }
    }

    func leave() {
        if waiting.isEmpty { busy = false } else { waiting.removeFirst().resume.resume(returning: true) }
    }

    private func abandon(_ id: Int) {
        guard let index = waiting.firstIndex(where: { $0.id == id }) else { return }
        waiting.remove(at: index).resume.resume(returning: false)
    }

    /// Runs the work with the turnstile held, and lets the next caller in whether it returns or throws.
    nonisolated func alone<T: Sendable>(_ work: @Sendable () async throws -> T) async throws -> T {
        guard await enter() else { throw CancellationError() }
        do {
            let value = try await work()
            await leave()
            return value
        } catch {
            await leave()
            throw error
        }
    }

    /// For the small models run on cut-outs (the verifier, and the state and character models the bench tries):
    /// any of them, called for several plates at once, could stop the app the way the verifier did.
    static let cutOutModels = Turnstile()

    /// For text recognition outside the frame loop (a departed plate's pictures, the name of its state): one at a time,
    /// so that however many plates have just left, the frames find threads free.
    static let offLoopText = Turnstile()
}

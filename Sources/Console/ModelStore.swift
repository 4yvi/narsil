import Observation
import SpeechCore

/// The one place that brings a model and knows how far it is, for everything on screen that shows it.
@MainActor @Observable
final class ModelStore {
    enum State: Equatable {
        case missing, ready
        /// In percent.
        case downloading(Int)
        case failed(String)
    }

    private(set) var state: State
    let files: [ModelSpec]
    @ObservationIgnored private var task: Task<Void, Never>?
    /// Counts the downloads: what a cancelled one still tells is dropped.
    @ObservationIgnored private var run = 0

    init(_ files: [ModelSpec]) {
        self.files = files
        state = ModelDownloader.isComplete(files) ? .ready : .missing
    }

    /// Safe at any moment: there is never a second download beside the first.
    func download() {
        switch state {
        case .ready, .downloading: return
        case .missing, .failed: state = .downloading(0)
        }
        run += 1
        task = Task { [files, run] in
            do {
                try await ModelDownloader.bringMissing(files) { percent in
                    Task { @MainActor in self.reached(percent, in: run) }
                }
                if run == self.run { look() }
            } catch {
                if run == self.run { state = .failed(error.localizedDescription) }
            }
        }
    }

    private func reached(_ percent: Int, in run: Int) {
        if run == self.run, case .downloading(let last) = state, percent > last { state = .downloading(percent) }
    }

    func cancel() {
        task?.cancel()
        run += 1
        look()
    }

    func remove() {
        ModelDownloader.remove(files)
        look()
    }

    /// The files may have been taken away by hand.
    func look() { state = ModelDownloader.isComplete(files) ? .ready : .missing }
}

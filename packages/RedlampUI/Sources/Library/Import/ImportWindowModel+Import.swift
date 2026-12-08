import Foundation
import RedlampLibrary
import Synchronization

extension ImportWindowModel {
    /// Why Import can't start now, as a sentence; nil when it can.
    var importBlocker: String? {
        if let entry = interrupted.first {
            return entry.state == .rollingBack
                ? "A rollback that was interrupted has to be finished first: Resume finishes it."
                : "An import that was interrupted has to be resumed or rolled back first."
        }
        if phase == .planning || phase == .copying {
            return "An import is running."
        }
        if phase == .rollingBack {
            return "An import is being rolled back."
        }
        if let folderError {
            return "The folder template has an error: \(folderError)"
        }
        if let namesError {
            return "The name template has an error: \(namesError)"
        }
        let destination = LibraryService.path(settings.destination)
        if hasDestination, let backup = settings.backup.map(LibraryService.path), backup == destination {
            return "The backup has to be somewhere other than the destination."
        }
        if hasDestination, let source = sources.first(where: { source in
            source.isIncluded && Self.isWithin(destination, LibraryService.path(source.source.url))
        }) {
            return "The destination is on \(source.source.name), which is being imported from."
        }
        if chosen.photos == 0 {
            return sources.isEmpty ? "Insert a card, or add a folder." : "No photos are chosen."
        }
        return nil
    }

    private static func isWithin(_ path: String, _ folder: String) -> Bool {
        path == folder || path.hasPrefix(folder == "/" ? "/" : folder + "/")
    }

    /// Import: the chosen photos of every source included, planned together and copied, as the type says. Not before
    /// the destination is chosen, which Import asks for first (`ImportWindowController`).
    func startImport() {
        guard hasDestination, importBlocker == nil else { return }
        let included = sources.filter { $0.isIncluded && $0.problem == nil }
        let settings = settings
        let destinationFileSystem = destinationFileSystem
        failure = nil
        outcome = nil
        rollback = nil
        progress = nil
        for index in sources.indices {
            sources[index].progress = nil
            sources[index].outcome = nil
        }
        phase = .planning
        notify(.status)
        notify(.sources)
        let together = ImportSession(
            sources: included.map(\.source), library: library, fileSystem: fileSystem, volumes: volumes,
            makesPreviews: false,
        )
        together.add(included.flatMap(\.session.photos).filter { !copied.contains($0.id) })
        let importer = importer
        importing = Task { [weak self] in
            do {
                let planned = await self?.withPreset(settings) ?? settings
                let plan = try await together.plan(planned, destinationFileSystem: destinationFileSystem)
                try Task.checkCancellation()
                guard let self else { return }
                self.plan = plan
                guard !plan.items.isEmpty else {
                    phase = .finished
                    failure = "Nothing was copied: every photo chosen is in the library or at the destination already."
                    notify(.status)
                    return
                }
                phase = .copying
                notify(.status)
                let latest = ImportLatest<ImportProgress>()
                let interval = Self.progressInterval
                let outcome = try await importer.run(plan) { progress in
                    guard latest.set(progress) else { return }
                    Task { @MainActor [weak self] in
                        try? await Task.sleep(for: interval)
                        if let progress = latest.take() {
                            self?.progressed(progress)
                        }
                    }
                }
                if let last = latest.take() {
                    progressed(last)
                }
                await finished(outcome, plan: plan)
            } catch {
                guard let self else { return }
                phase = .finished
                failure = error is CancellationError ? "The import was cancelled before anything was copied."
                    : "The import couldn't start: \(String(describing: error))"
                notify(.status)
            }
            self?.importing = nil
        }
    }

    /// Cancel: stops the import once the photos being copied are in place, so nothing is left half copied; or
    /// stops a rollback between batches of photos, for Resume to finish.
    func cancel() {
        importing?.cancel()
    }

    /// Returns once the import running is over.
    func imported() async {
        await importing?.value
    }

    func progressed(_ progress: ImportProgress) {
        guard phase == .copying else { return }
        self.progress = progress
        for index in sources.indices {
            sources[index].progress = progress.sources[sources[index].id]
        }
        notify(.status)
        notify(.sources)
    }

    private func finished(_ outcome: ImportOutcome, plan: ImportPlan) async {
        let cleanupFailure = deletesAfterImport ? await deleteImportedCardPhotos(outcome, plan: plan) : nil
        self.outcome = outcome
        phase = .finished
        preferences.update { $0.counters = plan.counters }
        for index in sources.indices {
            sources[index].progress = nil
            sources[index].outcome = outcome.sources.first { $0.id == sources[index].id }
        }
        let failed = Set(outcome.failures.map(\.photo))
        let destinationFileSystem = destinationFileSystem
        let placed = await Task.detached(priority: .userInitiated) {
            plan.items.filter { !failed.contains($0.photo) }.compactMap { item -> (String, URL)? in
                guard let copy = item.photos.first, let target = plan.targets(of: copy).first,
                      destinationFileSystem.exists(target)
                else { return nil }
                return (item.photo, target)
            }
        }.value
        copied.formUnion(placed.map(\.0))
        failure = outcome.state == .stopped
            ? "The import was cancelled: the photos copied so far are in place, the others are still where they were; "
            + "Roll Back moves those copied to the Trash."
            : cleanupFailure
        notify(.status)
        notify(.sources)
        notify(.photos(ids: nil))
        if !placed.isEmpty {
            showInLibrary(placed.map(\.1))
        }
        if preferences.ejectsAfterImport, cleanupFailure == nil {
            for source in sources where source.isCard && source.outcome?.isSafeToErase == true {
                await eject(source.id)
            }
        }
    }

    /// Never erases a card or a folder: only this run's photo files, rechecked against every verified copy.
    func deleteImportedCardPhotos(_ outcome: ImportOutcome, plan: ImportPlan) async -> String? {
        guard !Task.isCancelled, outcome.id == plan.id, outcome.state == .finished,
              outcome.failures.isEmpty, outcome.sidecarsFailed.isEmpty,
              outcome.verified == plan.items.count else { return nil }
        let cards = sources.filter { card in
            card.isCard && !card.source.medium.isReadOnly && !card.source.medium.isInternal
                && !card.source.medium.isRootFileSystem
                && outcome.sources.first(where: { $0.id == card.id })?.isSafeToErase == true
        }.map(\.source)
        let (fileSystem, destinationFileSystem) = (fileSystem, destinationFileSystem)
        let stopped = Mutex(false)
        let cleanup: @Sendable () -> String? = {
            do {
                for card in cards {
                    for item in plan.items where item.source == card.id {
                        for copy in item.photos {
                            if stopped.withLock({ $0 }) {
                                throw CancellationError()
                            }
                            let source = URL(fileURLWithPath: copy.source)
                            let root = card.photosFolder.standardizedFileURL.resolvingSymlinksInPath().path + "/"
                            guard !copy.isDirectory,
                                  source.standardizedFileURL.resolvingSymlinksInPath().path.hasPrefix(root),
                                  let uuid = card.volume.uuid,
                                  try fileSystem.volume(of: source).uuid == uuid else {
                                throw CocoaError(.fileReadUnknown)
                            }
                            let attributes = try fileSystem.attributes(of: source)
                            guard !attributes.isDirectory, attributes.size == copy.size,
                                  attributes.modified == copy.modified else {
                                throw CocoaError(.fileReadUnknown)
                            }
                            let original = try FileDigest(of: source, in: fileSystem)
                            for target in plan.targets(of: copy) {
                                guard source.resolvingSymlinksInPath() != target.resolvingSymlinksInPath(),
                                      try FileDigest(of: target, in: destinationFileSystem) == original else {
                                    throw CocoaError(.fileReadCorruptFile)
                                }
                            }
                            guard try fileSystem.attributes(of: source) == attributes else {
                                throw CocoaError(.fileReadUnknown)
                            }
                            try fileSystem.removeItem(at: source)
                        }
                    }
                }
                return nil
            } catch {
                return "The import is safe, but card cleanup stopped: \(error.localizedDescription) "
                    + "The remaining originals were left on the card."
            }
        }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    continuation.resume(returning: cleanup())
                }
            }
        } onCancel: {
            stopped.withLock { $0 = true }
        }
    }

    /// Resume: finishes the imports a forced quit cut short, copying the rest from their sources, which
    /// have to be there, then shows their photos in Library as an import that ran straight through does;
    /// or finishes a rollback that was stopped or cut short.
    func resume() {
        guard let entry = interrupted.first, importing == nil else { return }
        if entry.state == .rollingBack {
            rollBack(entry.id)
            return
        }
        phase = .copying
        failure = nil
        rollback = nil
        notify(.status)
        let importer = importer
        importing = Task { [weak self] in
            guard let self else { return }
            let latest = ImportLatest<ImportProgress>()
            let interval = Self.progressInterval
            do {
                let outcomes = try await importer.recover { [weak self] progress in
                    guard latest.set(progress) else { return }
                    Task { @MainActor [weak self] in
                        try? await Task.sleep(for: interval)
                        if let progress = latest.take() {
                            self?.progressed(progress)
                        }
                    }
                }
                if let last = latest.take() {
                    progressed(last)
                }
                interrupted = await (try? importer.unfinishedEntries()) ?? []
                for outcome in outcomes {
                    if let plan = try? await importer.plan(of: outcome.id) {
                        self.plan = plan
                        await finished(outcome, plan: plan)
                    } else {
                        self.outcome = outcome
                    }
                }
                phase = .finished
                let verified = outcomes.reduce(0) { $0 + $1.verified }
                let photos = outcomes.reduce(0) { $0 + $1.photos }
                if !outcomes.contains(where: { $0.state == .stopped }) {
                    failure = verified == photos ? nil
                        : "\(photos - verified) of the interrupted import's photos weren't copied: their card or "
                        + "folder wasn't there, or changed."
                }
            } catch {
                phase = .finished
                failure = "The interrupted import couldn't be resumed: \(String(describing: error))"
            }
            notify(.status)
            importing = nil
        }
    }

    /// The import Roll Back takes back: one a forced quit cut short while it copied, else the import this
    /// window ran when it was cancelled with photos copied, until it's rolled back. A rollback waiting to be
    /// finished is Resume's.
    var rollBackTarget: UUID? {
        if let entry = interrupted.first {
            return entry.state == .rollingBack ? nil : entry.id
        }
        guard let outcome, outcome.state == .stopped, outcome.verified > 0, rollback?.id != outcome.id else {
            return nil
        }
        return outcome.id
    }

    /// Roll Back: takes back the import `rollBackTarget` names, as `Importer.rollBack` does.
    func rollBack() {
        guard let id = rollBackTarget, importing == nil, !isBusy else { return }
        rollBack(id)
    }

    private func rollBack(_ id: UUID) {
        phase = .rollingBack
        failure = nil
        rollbackProgress = nil
        notify(.status)
        let importer = importer
        importing = Task { [weak self] in
            guard let self else { return }
            let latest = ImportLatest<ImportRollback.Progress>()
            let interval = Self.progressInterval
            do {
                let rollback = try await importer.rollBack(id) { [weak self] progress in
                    guard latest.set(progress) else { return }
                    Task { @MainActor [weak self] in
                        try? await Task.sleep(for: interval)
                        if let progress = latest.take() {
                            self?.rollingBack(progress)
                        }
                    }
                }
                interrupted = await (try? importer.unfinishedEntries()) ?? []
                rolledBack(rollback)
            } catch {
                interrupted = await (try? importer.unfinishedEntries()) ?? []
                phase = .finished
                failure = "The import couldn't be rolled back: \(String(describing: error))"
            }
            notify(.status)
            notify(.sources)
            notify(.photos(ids: nil))
            importing = nil
        }
    }

    func rollingBack(_ progress: ImportRollback.Progress) {
        guard phase == .rollingBack else { return }
        rollbackProgress = progress
        notify(.status)
    }

    /// The photos taken back can be chosen again; the sources no longer say what the import made of them.
    private func rolledBack(_ rollback: ImportRollback) {
        self.rollback = rollback
        rollbackProgress = nil
        phase = .finished
        copied.subtract(rollback.rolledBack)
        if rollback.state == .rolledBack, outcome?.id == rollback.id {
            for index in sources.indices {
                sources[index].outcome = nil
            }
        }
    }

    /// Ejects the card, once its photos are copied or it's left out.
    func eject(_ id: String) async {
        guard let index = sources.firstIndex(where: { $0.id == id }), sources[index].isCard,
              sources[index].source.medium.isEjectable, phase != .copying
        else { return }
        let card = sources[index].source
        do {
            try await ejector(card)
            if let index = sources.firstIndex(where: { $0.id == id }) {
                sources[index].isEjected = true
                sources[index].isIncluded = false
            }
        } catch {
            failure = "\(card.name) couldn't be ejected: \(error.localizedDescription)"
        }
        notify(.sources)
        notify(.status)
    }

    /// Each destination's line while copying and after: the destination and the backup get every
    /// photo at once, and a photo counts once it's verified at both.
    var destinationLines: [String] {
        let roots = [settings.destination] + (settings.backup.map { [$0] } ?? [])
        let verified = progress?.done ?? outcome?.verified
        let total = progress?.photos ?? outcome?.photos
        guard let verified, let total, phase == .copying || phase == .finished, rollback == nil else { return [] }
        return roots.map { "\($0.lastPathComponent): \(verified) of \(Self.count(total, "photo")) verified" }
    }
}

/// The latest of something told often from other threads, taken on the main thread now and then.
final class ImportLatest<Value: Sendable>: Sendable {
    private let state = Mutex<(value: Value?, waiting: Bool)>((nil, false))

    /// Keeps `value`; true when nothing waits to take it yet, so it's to be taken.
    func set(_ value: Value) -> Bool {
        state.withLock { state in
            state.value = value
            defer { state.waiting = true }
            return !state.waiting
        }
    }

    func take() -> Value? {
        state.withLock { state in
            defer { state = (nil, false) }
            return state.value
        }
    }
}

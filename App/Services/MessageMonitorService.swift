import Foundation

actor MessageMonitorService {
    private let reader: MessagesDatabaseReader
    private var watcher: FSEventsWatcher?
    private var pendingTask: Task<Void, Never>?
    // nil means the database has not been baselined yet (e.g. before Full Disk Access is granted).
    private var lastRowID: Int64?
    private var config: AppConfig
    private let onCodeDetected: @Sendable (VerificationCodeEvent) -> Void

    private static let watchedFilenames: Set<String> = ["chat.db", "chat.db-wal", "chat.db-shm"]
    private static let batchSize = 20
    private static let maxBatchesPerCheck = 10

    init(
        config: AppConfig,
        reader: MessagesDatabaseReader = MessagesDatabaseReader(),
        onCodeDetected: @escaping @Sendable (VerificationCodeEvent) -> Void
    ) {
        self.config = config
        self.reader = reader
        self.onCodeDetected = onCodeDetected
    }

    func updateConfig(_ newConfig: AppConfig) {
        config = newConfig
    }

    func refreshBaselineIfNeeded() {
        guard lastRowID == nil else { return }
        do {
            let latest = try reader.latestRowID()
            lastRowID = latest
            AppLogger.shared.info("Messages monitor baselined at ROWID \(latest)")
        } catch {
            AppLogger.shared.warning("Messages monitor could not baseline ROWID: \(error.localizedDescription)")
        }
    }

    func start() {
        guard watcher == nil else { return }

        refreshBaselineIfNeeded()

        let messagesDir = reader.databaseURL.deletingLastPathComponent().path
        let newWatcher = FSEventsWatcher(
            paths: [messagesDir],
            latency: 0.35,
            queueLabel: "com.slippinstudio.Sesame.messages.fsevents"
        ) { [weak self] paths in
            let relevant = paths.contains { path in
                let name = (path as NSString).lastPathComponent
                return Self.watchedFilenames.contains(name)
            }
            if relevant {
                Task { await self?.scheduleCheck() }
            }
        }

        if newWatcher.start() {
            watcher = newWatcher
            AppLogger.shared.info("Messages monitor watching \(messagesDir)")
        } else {
            AppLogger.shared.error("Failed to start FSEvents watcher for \(messagesDir)")
        }
    }

    func stop() {
        pendingTask?.cancel()
        pendingTask = nil
        watcher?.stop()
        watcher = nil
    }

    private func scheduleCheck() {
        pendingTask?.cancel()
        pendingTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            await self?.checkForNewMessages()
        }
    }

    private func checkForNewMessages() {
        guard var cursor = lastRowID else {
            refreshBaselineIfNeeded()
            return
        }

        do {
            for _ in 0..<Self.maxBatchesPerCheck {
                let batch = try reader.fetchMessages(afterRowID: cursor, limit: Self.batchSize)
                if batch.maxScannedRowID > cursor {
                    cursor = batch.maxScannedRowID
                    lastRowID = cursor
                }

                for message in batch.messages {
                    guard let code = VerificationCodeParser.extractCode(
                        from: message.text,
                        sender: message.sender,
                        config: config
                    ) else {
                        continue
                    }

                    let preview = String(message.text.prefix(120))
                    let sender = message.sender.isEmpty ? "SMS" : message.sender
                    let event = VerificationCodeEvent(
                        code: code,
                        source: .messages,
                        sender: sender,
                        preview: preview,
                        receivedAt: message.date
                    )
                    onCodeDetected(event)
                }

                if !batch.hasMore {
                    break
                }
            }
        } catch {
            AppLogger.shared.warning("Messages monitor query failed: \(error.localizedDescription)")
        }
    }
}

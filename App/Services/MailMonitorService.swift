import Foundation

actor MailMonitorService {
    private struct FileFingerprint: Equatable {
        let size: UInt64
        let modifiedAt: Date
        let processedAt: Date
    }

    private var watcher: FSEventsWatcher?
    private var isStarted = false
    private var processedFiles: [String: FileFingerprint] = [:]
    private var config: AppConfig
    private let onCodeDetected: @Sendable (VerificationCodeEvent) -> Void

    private static let maxFileAgeSeconds: TimeInterval = 90
    private static let dedupeRetentionSeconds: TimeInterval = 600
    private static let maxEmailFileSizeBytes: UInt64 = 5 * 1024 * 1024 // 5 MB
    private static let excludedMailboxFragments: [String] = [
        "/Sent Messages.mbox/",
        "/Sent.mbox/",
        "/Drafts.mbox/",
        "/Trash.mbox/",
        "/Junk.mbox/",
        "/Deleted Messages.mbox/",
    ]

    init(
        config: AppConfig,
        onCodeDetected: @escaping @Sendable (VerificationCodeEvent) -> Void
    ) {
        self.config = config
        self.onCodeDetected = onCodeDetected
    }

    func updateConfig(_ newConfig: AppConfig) {
        let previousPath = config.effectiveMailDirectory.path
        config = newConfig
        let newPath = newConfig.effectiveMailDirectory.path
        if isStarted && (watcher == nil || previousPath != newPath) {
            restart()
        }
    }

    func start() {
        isStarted = true
        restart()
    }

    func stop() {
        isStarted = false
        stopWatcher()
    }

    private func stopWatcher() {
        watcher?.stop()
        watcher = nil
    }

    private func restart() {
        stopWatcher()
        let mailDir = config.effectiveMailDirectory.path
        let fm = FileManager.default
        guard fm.fileExists(atPath: mailDir) else {
            AppLogger.shared.warning("Mail directory does not exist: \(mailDir)")
            return
        }

        let newWatcher = FSEventsWatcher(
            paths: [mailDir],
            latency: 0.5,
            queueLabel: "com.slippinstudio.Sesame.mail.fsevents"
        ) { [weak self] paths in
            Task { await self?.handlePaths(paths) }
        }

        if newWatcher.start() {
            watcher = newWatcher
            AppLogger.shared.info("Mail monitor watching \(mailDir)")
        } else {
            AppLogger.shared.error("Failed to start FSEvents watcher for mail directory \(mailDir)")
        }
    }

    private func handlePaths(_ paths: [String]) {
        let now = Date()
        pruneProcessedFiles(now: now)

        let fm = FileManager.default
        var candidateFiles = Set<String>()

        for path in paths {
            if path.hasSuffix(".emlx") && !path.hasSuffix(".partial.emlx") {
                if !Self.isExcludedMailboxPath(path) {
                    candidateFiles.insert(path)
                }
                continue
            }

            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else {
                continue
            }
            let dirPathWithSlash = path.hasSuffix("/") ? path : path + "/"
            if Self.isExcludedMailboxPath(dirPathWithSlash) {
                continue
            }

            let enumerator = fm.enumerator(
                at: URL(fileURLWithPath: path, isDirectory: true),
                includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles]
            )
            while let fileURL = enumerator?.nextObject() as? URL {
                guard let values = try? fileURL.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey]) else {
                    continue
                }
                if values.isDirectory == true {
                    if Self.isExcludedMailboxPath(fileURL.path + "/") {
                        enumerator?.skipDescendants()
                    }
                    continue
                }
                let filePath = fileURL.path
                guard filePath.hasSuffix(".emlx"), !filePath.hasSuffix(".partial.emlx") else {
                    continue
                }
                if let modDate = values.contentModificationDate,
                   now.timeIntervalSince(modDate) <= Self.maxFileAgeSeconds {
                    candidateFiles.insert(filePath)
                }
            }
        }

        for path in candidateFiles {
            if Self.isExcludedMailboxPath(path) {
                continue
            }
            let url = URL(fileURLWithPath: path)
            guard fm.fileExists(atPath: path) else { continue }
            guard let attrs = try? fm.attributesOfItem(atPath: path),
                  let modDate = attrs[.modificationDate] as? Date,
                  let size = attrs[.size] as? UInt64 else {
                continue
            }

            if now.timeIntervalSince(modDate) > Self.maxFileAgeSeconds {
                continue
            }
            if size > Self.maxEmailFileSizeBytes {
                AppLogger.shared.info("Skipping oversized email file (\(size) bytes): \(url.lastPathComponent)")
                continue
            }
            if let existing = processedFiles[path], existing.size == size && existing.modifiedAt == modDate {
                continue
            }

            if processEmailFile(at: url) {
                processedFiles[path] = FileFingerprint(size: size, modifiedAt: modDate, processedAt: now)
            }
        }
    }

    private static func isExcludedMailboxPath(_ path: String) -> Bool {
        excludedMailboxFragments.contains(where: { path.contains($0) })
    }

    private func processEmailFile(at url: URL) -> Bool {
        do {
            let parsed = try EmailParser.parseEMLX(at: url)
            let combined = parsed.combinedText
            guard !combined.isEmpty else { return false }

            let extracted = VerificationCodeParser.extractCode(
                from: combined,
                sender: parsed.from,
                config: config
            ) ?? parsed.fallbackCombinedText.flatMap {
                VerificationCodeParser.extractCode(
                    from: $0,
                    sender: parsed.from,
                    config: config
                )
            }

            if let code = extracted {
                let sender = parsed.from.isEmpty ? "Mail" : parsed.from
                let previewSource = parsed.subject.isEmpty ? parsed.body : parsed.subject
                let event = VerificationCodeEvent(
                    code: code,
                    source: .mail,
                    sender: sender,
                    preview: String(previewSource.prefix(120)),
                    receivedAt: Date()
                )
                onCodeDetected(event)
            }
            return true
        } catch {
            AppLogger.shared.warning("Failed to parse email \(url.lastPathComponent): \(error.localizedDescription)")
            return false
        }
    }

    private func pruneProcessedFiles(now: Date) {
        processedFiles = processedFiles.filter { now.timeIntervalSince($0.value.processedAt) < Self.dedupeRetentionSeconds }
    }
}

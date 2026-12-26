import CoreServices
import Foundation
import os

private final class FSEventsCallbackBox: Sendable {
    let callback: FSEventsWatcher.Callback
    let rootPaths: [String]

    init(callback: @escaping FSEventsWatcher.Callback, rootPaths: [String]) {
        self.callback = callback
        self.rootPaths = rootPaths
    }
}

final class FSEventsWatcher: Sendable {
    typealias Callback = @Sendable ([String]) -> Void

    private let paths: [String]
    private let latency: CFTimeInterval
    private let queue: DispatchQueue
    private let callback: Callback
    // Store the opaque FSEventStreamRef as UInt bit pattern so this type remains strictly Sendable.
    private let streamAddress = OSAllocatedUnfairLock<UInt>(initialState: 0)

    init(
        paths: [String],
        latency: CFTimeInterval = 0.35,
        queueLabel: String,
        callback: @escaping Callback
    ) {
        self.paths = paths
        self.latency = latency
        self.queue = DispatchQueue(label: queueLabel, qos: .utility)
        self.callback = callback
    }

    deinit {
        stop()
    }

    func start() -> Bool {
        guard !paths.isEmpty else { return false }
        let alreadyRunning = streamAddress.withLock { $0 != 0 }
        guard !alreadyRunning else { return true }

        let box = FSEventsCallbackBox(callback: callback, rootPaths: paths)
        let boxPointer = Unmanaged.passRetained(box).toOpaque()
        var context = FSEventStreamContext(
            version: 0,
            info: boxPointer,
            retain: { pointer in
                guard let pointer else { return nil }
                _ = Unmanaged<FSEventsCallbackBox>.fromOpaque(pointer).retain()
                return pointer
            },
            release: { pointer in
                guard let pointer else { return }
                Unmanaged<FSEventsCallbackBox>.fromOpaque(pointer).release()
            },
            copyDescription: nil
        )

        let handler: FSEventStreamCallback = { _, info, numEvents, eventPaths, eventFlags, _ in
            guard let info else { return }
            let box = Unmanaged<FSEventsCallbackBox>.fromOpaque(info).takeUnretainedValue()
            let cfPaths = unsafeBitCast(eventPaths, to: CFArray.self)
            var paths: [String] = []
            paths.reserveCapacity(numEvents)
            var requiresRescan = false
            let rescanFlags = FSEventStreamEventFlags(
                kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagHistoryDone
            )
            for idx in 0..<numEvents {
                if (eventFlags[idx] & rescanFlags) != 0 {
                    requiresRescan = true
                }
                if let ptr = CFArrayGetValueAtIndex(cfPaths, idx) {
                    let cfStr = unsafeBitCast(ptr, to: CFString.self)
                    paths.append(cfStr as String)
                }
            }
            if requiresRescan {
                paths.append(contentsOf: box.rootPaths)
            }
            if !paths.isEmpty {
                box.callback(paths)
            }
        }

        let flags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagUseCFTypes
                | kFSEventStreamCreateFlagFileEvents
                | kFSEventStreamCreateFlagNoDefer
        )

        let createdStream = FSEventStreamCreate(
            kCFAllocatorDefault,
            handler,
            &context,
            paths as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            latency,
            flags
        )
        // CoreServices retains the context box for the stream lifetime, so balance our initial retain.
        Unmanaged<FSEventsCallbackBox>.fromOpaque(boxPointer).release()

        guard let createdStream else {
            return false
        }

        FSEventStreamSetDispatchQueue(createdStream, queue)
        let started = FSEventStreamStart(createdStream)
        if !started {
            FSEventStreamInvalidate(createdStream)
            FSEventStreamRelease(createdStream)
            return false
        }

        let address = UInt(bitPattern: createdStream)
        let claimed = streamAddress.withLock { current -> Bool in
            guard current == 0 else { return false }
            current = address
            return true
        }
        guard claimed else {
            FSEventStreamStop(createdStream)
            FSEventStreamInvalidate(createdStream)
            FSEventStreamRelease(createdStream)
            return true
        }
        return true
    }

    func stop() {
        let rawAddress = streamAddress.withLock { current -> UInt in
            let saved = current
            current = 0
            return saved
        }
        guard rawAddress != 0, let existingStream = FSEventStreamRef(bitPattern: rawAddress) else {
            return
        }
        FSEventStreamStop(existingStream)
        FSEventStreamInvalidate(existingStream)
        FSEventStreamRelease(existingStream)
    }
}

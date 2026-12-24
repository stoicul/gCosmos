import CoreServices
import Foundation

/// Low-overhead kernel FSEvents watcher for configured Space folders.
/// Emits coalesced directory paths while filtering out build/dependency caches and git object storms.
public final class WorkspaceFSEventsWatcher {
    private let queue = DispatchQueue(label: "dev.gcosmos.fsevents", qos: .utility)
    private var stream: FSEventStreamRef?
    private var watchedPaths: [String] = []
    private let onEvents: @Sendable (_ paths: [String], _ needsRescanHint: Bool) -> Void

    public init(onEvents: @escaping @Sendable (_ paths: [String], _ needsRescanHint: Bool) -> Void) {
        self.onEvents = onEvents
    }

    deinit {
        stopSync()
    }

    public func updateWatchedPaths(_ rawPaths: [String]) {
        let normalized = Self.deduplicateRootPaths(rawPaths)
        queue.async { [weak self] in
            guard let self else { return }
            guard normalized != self.watchedPaths else { return }
            self.stopOnQueue()
            self.watchedPaths = normalized
            if !normalized.isEmpty {
                self.startOnQueue(paths: normalized)
            }
        }
    }

    public func stop() {
        queue.async { [weak self] in
            self?.stopOnQueue()
            self?.watchedPaths = []
        }
    }

    private func stopSync() {
        queue.sync {
            stopOnQueue()
            watchedPaths = []
        }
    }

    private func startOnQueue(paths: [String]) {
        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: { ptr in
                guard let ptr else { return nil }
                _ = Unmanaged<WorkspaceFSEventsWatcher>.fromOpaque(ptr).retain()
                return ptr
            },
            release: { ptr in
                guard let ptr else { return }
                Unmanaged<WorkspaceFSEventsWatcher>.fromOpaque(ptr).release()
            },
            copyDescription: nil
        )

        let callback: FSEventStreamCallback = { _, clientCallBackInfo, numEvents, eventPaths, eventFlags, _ in
            guard let clientCallBackInfo, numEvents > 0 else { return }
            let watcher = Unmanaged<WorkspaceFSEventsWatcher>.fromOpaque(clientCallBackInfo).takeUnretainedValue()
            guard let cfArray = unsafeBitCast(eventPaths, to: NSArray.self) as? [String] else { return }

            let count = min(numEvents, cfArray.count)
            var relevant: [String] = []
            relevant.reserveCapacity(count)
            var needsRescanHint = false

            for idx in 0..<count {
                let path = cfArray[idx]
                let flags = eventFlags[idx]
                if (flags & FSEventStreamEventFlags(kFSEventStreamEventFlagRootChanged)) != 0
                    || (flags & FSEventStreamEventFlags(kFSEventStreamEventFlagMount)) != 0
                    || (flags & FSEventStreamEventFlags(kFSEventStreamEventFlagUnmount)) != 0
                {
                    needsRescanHint = true
                    relevant.append(path)
                    continue
                }
                if WorkspaceFSEventsWatcher.shouldIgnoreEventPath(path) {
                    continue
                }
                if (flags & FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs)) != 0 {
                    needsRescanHint = true
                }
                relevant.append(path)
            }

            if !relevant.isEmpty || needsRescanHint {
                watcher.onEvents(relevant, needsRescanHint)
            }
        }

        let flags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagUseCFTypes
                | kFSEventStreamCreateFlagNoDefer
        )
        guard let created = FSEventStreamCreate(
            kCFAllocatorDefault,
            callback,
            &context,
            paths as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.85,
            flags
        ) else {
            return
        }

        stream = created
        FSEventStreamSetDispatchQueue(created, queue)
        FSEventStreamStart(created)
    }

    private func stopOnQueue() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    /// Deduplicates and removes child paths already covered by an existing ancestor directory.
    public static func deduplicateRootPaths(_ rawPaths: [String]) -> [String] {
        let fm = FileManager.default
        var cleaned: [String] = []
        var seen = Set<String>()
        for raw in rawPaths {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let std = URL(fileURLWithPath: trimmed).standardizedFileURL.path
            guard fm.fileExists(atPath: std) else { continue }
            if seen.insert(std).inserted {
                cleaned.append(std)
            }
        }
        let sorted = cleaned.sorted { $0.count < $1.count }
        var roots: [String] = []
        for path in sorted {
            let covered = roots.contains { parent in
                path == parent || path.hasPrefix(parent == "/" ? "/" : parent + "/")
            }
            if !covered {
                roots.append(path)
            }
        }
        return roots
    }

    private static let noisyPathSegments: [String] = [
        "/node_modules/", "/node_modules",
        "/.build/", "/.build",
        "/target/", "/target",
        "/DerivedData/", "/DerivedData",
        "/Pods/", "/Pods",
        "/__pycache__/", "/__pycache__",
        "/.venv/", "/.venv",
        "/venv/", "/venv",
        "/.next/", "/.next",
        "/.nuxt/", "/.nuxt",
        "/.turbo/", "/.turbo",
        "/.cache/", "/.cache",
        "/.Trash/", "/.Trash",
        "/.git/objects/", "/.git/objects",
        "/.git/logs/refs/", "/.git/logs/refs",
    ]

    /// Returns true for high-volume build/dependency/git-object paths that should not wake Git polling.
    public static func shouldIgnoreEventPath(_ path: String) -> Bool {
        for seg in noisyPathSegments {
            if seg.hasSuffix("/") {
                if path.contains(seg) { return true }
            } else if path.hasSuffix(seg) {
                return true
            }
        }
        return false
    }
}

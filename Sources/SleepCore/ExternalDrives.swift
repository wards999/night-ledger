#if os(macOS)
import DiskArbitration
import Foundation

/// Disconnects external drives and brings them back. Never forced: a drive in use stays put.
public enum ExternalDrives {
    public struct Volume: Hashable, Codable, Sendable {
        public let name: String
        public let uuid: String
        let path: String
    }

    /// Mounted external volumes that can be found again by their own ID. Empty if the Mac
    /// started up from an external drive.
    public static func mounted(includingDiskImages: Bool = false) -> [Volume] {
        guard let session = DASessionCreate(kCFAllocatorDefault) else { return [] }
        func details(_ url: URL) -> [String: Any]? {
            DADiskCreateFromVolumePath(kCFAllocatorDefault, session, url as CFURL)
                .flatMap { DADiskCopyDescription($0) as? [String: Any] }
        }
        func isExternal(_ details: [String: Any]) -> Bool {
            details[kDADiskDescriptionDeviceInternalKey as String] as? Bool == false
        }
        func isDiskImage(_ details: [String: Any]) -> Bool {
            let kind = details[kDADiskDescriptionDeviceProtocolKey as String] as? String
            return kind == "Virtual Interface" || kind == "Disk Image"
                || details[kDADiskDescriptionDeviceModelKey as String] as? String == "Disk Image"
        }
        if let startup = details(URL(fileURLWithPath: "/")), isExternal(startup), !includingDiskImages { return [] }

        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: [.skipHiddenVolumes]) ?? []
        return urls.compactMap { url in
            guard url.path.hasPrefix("/Volumes/"), let details = details(url),
                  details[kDADiskDescriptionVolumeNetworkKey as String] as? Bool != true,
                  isDiskImage(details) ? includingDiskImages : isExternal(details),
                  let id = details[kDADiskDescriptionVolumeUUIDKey as String] else { return nil }
            let uuid = CFUUIDCreateString(kCFAllocatorDefault, (id as! CFUUID)) as String
            return Volume(name: url.lastPathComponent, uuid: uuid, path: url.path)
        }
    }

    /// Returns false if the drive is still in use after a few seconds. macOS can refuse at first
    /// while it finishes something of its own, so this keeps asking.
    public static func unmount(_ volume: Volume) -> Bool {
        let deadline = Date().addingTimeInterval(6)
        while true {
            let left = deadline.timeIntervalSinceNow
            guard left > 0 else { return false }
            if diskutil(["unmount", volume.path], limit: left) { return true }
            Thread.sleep(forTimeInterval: 0.5)
        }
    }
    public static func mount(_ volume: Volume) -> Bool { diskutil(["mount", volume.uuid], limit: 15) }

    private static func diskutil(_ arguments: [String], limit: TimeInterval) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return false }
        let deadline = Date().addingTimeInterval(limit)
        while process.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
        if process.isRunning {
            process.terminate()
            return false
        }
        return process.terminationStatus == 0
    }
}
#endif

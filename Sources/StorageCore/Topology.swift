import Foundation
import DiskArbitration

public struct VolumeRecord: Identifiable, Codable, Sendable {
    public var id: String { mountURL.path }
    public let mountURL: URL
    public let name: String?
    public let filesystem: String?
    public let bsdName: String?
    public let wholeDiskBSDName: String?
    public let local: Bool?
    public let readOnly: Bool?
    public let removable: Bool?
    public let volumeCapacity: Int64?
    public let physicalMediaCapacity: Int64?
    public let apfsContainerCapacity: Int64?
    public let optimizationEligible: Bool
    public let reason: String
}
extension StorageTopologyEngine {
    public func inventory(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [VolumeRecord] {
        let session = DASessionCreate(kCFAllocatorDefault)
        let homeID = (try? FileFingerprint.read(home))?.device
        return mountedVolumes().map { url in
            let v = try? url.resourceValues(forKeys: [.volumeNameKey, .volumeTotalCapacityKey, .volumeIsLocalKey, .volumeIsReadOnlyKey, .volumeIsRemovableKey])
            var description: NSDictionary?
            var bsd: String?
            var wholeBSD: String?
            if let session, let disk = DADiskCreateFromVolumePath(kCFAllocatorDefault, session, url as CFURL) {
                description = DADiskCopyDescription(disk) as NSDictionary?
                if let name = DADiskGetBSDName(disk) { bsd = String(cString: name) }
                if let whole = DADiskCopyWholeDisk(disk) {
                    if let name = DADiskGetBSDName(whole) { wholeBSD = String(cString: name) }
                }
            }
            let eligible = homeID != nil && (try? FileFingerprint.read(url))?.device == homeID && v?.volumeIsLocal == true && v?.volumeIsReadOnly == false && v?.volumeIsRemovable != true
            return VolumeRecord(mountURL: url, name: v?.volumeName, filesystem: description?[kDADiskDescriptionVolumeKindKey] as? String, bsdName: bsd, wholeDiskBSDName: wholeBSD, local: v?.volumeIsLocal, readOnly: v?.volumeIsReadOnly, removable: v?.volumeIsRemovable, volumeCapacity: v?.volumeTotalCapacity.map(Int64.init), physicalMediaCapacity: nil, apfsContainerCapacity: nil, optimizationEligible: eligible, reason: eligible ? "Volumen Data del usuario" : "Solo información: no se optimiza este volumen")
        }
    }
    // Capacity is queried once for the user's Data volume. Never sum shared APFS volume capacities.
}

import Foundation
import Darwin

private final class RuleBundleMarker {}
enum RuleResources {
    static func data(named name: String) throws -> Data {
        var locations: [URL?] = [Bundle.main.resourceURL, Bundle(for: RuleBundleMarker.self).resourceURL, Bundle.main.bundleURL, Bundle(for: RuleBundleMarker.self).bundleURL.deletingLastPathComponent()]
        #if DEBUG
        if let override = ProcessInfo.processInfo.environment["PACKAGE_RESOURCE_BUNDLE_PATH"] ?? ProcessInfo.processInfo.environment["PACKAGE_RESOURCE_BUNDLE_URL"] { locations.insert(URL(fileURLWithPath: override), at: 0) }
        #endif
        for location in locations.compactMap({ $0 }) {
            let bundleURL = location.resolvingSymlinksInPath().appendingPathComponent("StorageAutopilot_StorageCore.bundle")
            if let bundle = Bundle(url: bundleURL), let found = bundle.url(forResource: name, withExtension: "json") {
                let parent = found.deletingLastPathComponent()
                guard let resolved = parent.withUnsafeFileSystemRepresentation({ path in path.flatMap { realpath($0, nil) } }) else { continue }
                let canonicalParent = String(cString: resolved); free(resolved)
                let url = URL(fileURLWithPath: canonicalParent).appendingPathComponent(found.lastPathComponent)
                let link = PathPolicy.hasSymlinkAncestor(url)
                let fingerprint = try? FileFingerprint.read(url)
                guard !link, let f = fingerprint, f.size > 0, f.size < 2_000_000 else {
                    throw NSError(domain: "StorageAutopilot.RuleResources", code: 1, userInfo: [NSLocalizedDescriptionKey: "Regla no verificable: \(url.path); enlace=\(link), tamaño=\(fingerprint?.size ?? -1)"])
                }
                return try Data(contentsOf: url)
            }
        }
        // A missing resource downgrades the engine; it must not call Bundle.module's fatalError.
        throw CocoaError(.fileNoSuchFile)
    }
}

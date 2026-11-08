import Foundation

public struct RuleVersionPolicy: Codable, Sendable {
    public let schemaVersion: Int
    public let databaseVersion: String
    public let neverTouchRuleSet: String
    public let validatedAutomaticMacOSVersions: [String]
    public let validatedApplicationVersions: [String: [String]]
    public let safeCleaningRules: [String]
    public let cloudRules: [String]
    public let developerRules: [String]
    public func validates(osVersion: String, applicationID: String?, version: String?) -> Bool {
        guard schemaVersion == 1, validatedAutomaticMacOSVersions.contains(osVersion) else { return false }
        if let applicationID {
            guard let version, let versions = validatedApplicationVersions[applicationID], versions.contains(version) else { return false }
        }
        return true
    }
    public static func load() throws -> Self {
        return try JSONDecoder().decode(Self.self, from: RuleResources.data(named: "Policy"))
    }
    public static func bundled() -> Self? { try? load() }
}
public struct DecisionSafetyValidator: Sendable {
    public init() {}
    public func sanitize(_ input: StorageCandidate, home: URL) -> StorageCandidate {
        var c = input
        if c.recommendedAction == .protected || NeverTouchEngine().reason(for: c.canonicalURL, home: home) != nil || c.projectContext != nil {
            c.recommendedAction = .protected; c.estimatedRecoverableBytes = 0; c.expectedRecovery = nil; return c
        }
        let mutations: Set<Action> = [.deleteRegenerable, .deleteVerifiedJunk, .deleteExactRedundantCopy, .removeObsoleteInstaller, .removeBuildCache, .moveToTrash, .emptyTrash, .evictLocalCloudCopy, .archiveToICloud, .archiveToSupportedCloud, .uninstallUsingSupportedMethod, .compressWhenAppropriate]
        guard mutations.contains(c.recommendedAction) else { return c }
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let os = "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
        guard c.confidence == .verified, let rule = c.ruleIdentifier, RuleVersionPolicy.bundled()?.safeCleaningRules.contains(rule) == true, !c.evidence.isEmpty, [.none, .minimal].contains(c.risk),
              [.disposable, .low].contains(c.importance), c.fingerprint != nil,
              c.volumeIsLocal == true, c.volumeIsReadOnly == false, !c.isSymlink, !c.isAlias, !c.isLocked,
              c.recoverability != .unknown, RuleVersionPolicy.bundled()?.validates(osVersion: os, applicationID: c.bundleIdentifier, version: nil) == true else {
            c.recommendedAction = .deferAction; c.estimatedRecoverableBytes = 0
            c.decisionReason = "No se cumplen las pruebas, evidencia o versiones validadas para ejecutar esta acción."
            return c
        }
        return c
    }
}

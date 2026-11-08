import Foundation
import XCTest
@testable import StorageCore

final class ScanLocationNameTests: XCTestCase {
    let home = URL(fileURLWithPath: "/Users/example")
    func testSpecificAreasTakePrecedenceOverLibrary() {
        for (path, expected) in [("Library/Logs/Adobe", "Registros de aplicaciones"), ("Library/Caches/com.apple.test", "Caché de aplicaciones"), ("Library/Developer/Xcode/DerivedData/project/Build", "Compilaciones de Xcode"), (".npm/_cacache/content-v2", "Caché de npm"), ("Library/CloudStorage/provider", "Archivos en la nube")] {
            XCTAssertEqual(ScanLocationName.name(for: home.appendingPathComponent(path), home: home), expected)
        }
    }
    func testPersonalFoldersAndPrivateFallbacks() {
        XCTAssertEqual(ScanLocationName.name(for: home, home: home), "Carpeta personal")
        XCTAssertEqual(ScanLocationName.name(for: home.appendingPathComponent("Documents/private/123"), home: home), "Documentos")
        XCTAssertEqual(ScanLocationName.name(for: home.appendingPathComponent(".secret/id"), home: home), "Archivos personales")
        XCTAssertEqual(ScanLocationName.name(for: URL(fileURLWithPath: "/Users/example-other/private"), home: home), "Archivos del disco")
    }
}

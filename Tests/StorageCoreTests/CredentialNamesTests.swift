import Testing
@testable import StorageCore

@Test func filesThatLookLikeCredentialsAreNeverSuggested() {
    for name in ["github-recovery-codes.txt", "Contraseñas.csv", "client_secret.zip", "Códigos de recuperación.pdf"] {
        #expect(ReviewedCleaningEngine.looksLikeCredentials(name), "\(name)")
    }
    for name in ["informe.pdf", "vacaciones.zip", "presupuesto.xlsx"] {
        #expect(!ReviewedCleaningEngine.looksLikeCredentials(name), "\(name)")
    }
}

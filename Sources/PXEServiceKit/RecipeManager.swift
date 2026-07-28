import Foundation
import PXECore

/// Manages loading and providing access to the verified boot recipe manifest.
public actor RecipeManager {
    public static let shared = RecipeManager()
    
    private var _manifest: BootRecipeManifest?
    private var isLoaded: Bool = false
    
    private init() {}
    
    /// Returns the currently active recipe manifest. Throws if not loaded or verified.
    public func manifest() throws -> BootRecipeManifest {
        if !isLoaded {
            try loadDefaultManifest()
        }
        guard let current = _manifest else {
            throw RecipeVerifierError.invalidSignature // Or another specific error
        }
        return current
    }
    
    private func loadDefaultManifest() throws {
        // Look for custom recipes in Application Support, or fallback to the built-in module resource.
        let fileManager = FileManager.default
        let appSupportDir = try fileManager.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true).appendingPathComponent("PXEStudio")
        let customManifestURL = appSupportDir.appendingPathComponent("recipes.json.signed")
        
        let manifestData: Data
        
        if fileManager.fileExists(atPath: customManifestURL.path) {
            manifestData = try Data(contentsOf: customManifestURL)
        } else {
            // Fallback to embedded resource
            guard let embeddedURL = Bundle.module.url(forResource: "recipes.json", withExtension: "signed") else {
                throw NSError(domain: "RecipeManager", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to locate default signed recipes in module bundle."])
            }
            manifestData = try Data(contentsOf: embeddedURL)
        }
        
        let decoder = JSONDecoder()
        let pack = try decoder.decode(SignedRecipePack.self, from: manifestData)
        let verifiedManifest = try RecipeVerifier.verify(pack: pack)
        
        self._manifest = verifiedManifest
        self.isLoaded = true
    }
}

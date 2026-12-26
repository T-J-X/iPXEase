import Foundation
import Testing
@testable import PXECore

@Suite("Local recipe signing review and predecessor foundation")
struct LocalRecipeSigningFoundationTests {
    @Test("Compiler includes the exact predecessor while retaining schema1 drafts and unsigned reviews")
    func exactPredecessorAndOldDraftCompatibility() throws {
        let draft = try fixtureDraft(version: "1.1.0")
        let encodedDraft = try CustomRecipeDraft.encode(draft)
        let decodedDraft = try CustomRecipeDraft.decode(encodedDraft)
        #expect(decodedDraft == draft && decodedDraft.schemaVersion == 1)
        let object = try #require(JSONSerialization.jsonObject(with: encodedDraft) as? [String: Any])
        #expect(object["supersedes"] == nil)
        let predecessor = RecipePackVersionReference(packID: draft.packID,
            version: try #require(SemanticVersion("1.0.0")))
        let candidate = try LocalRecipeAuthoringCompiler.prepare(draft, createdAt: fixtureTime,
            context: context, supersedes: predecessor)
        let manifest = try RecipePackCanonicalizer.decode(candidate.canonicalManifest)
        #expect(manifest.supersedes == predecessor)
        #expect(candidate.manifest.supersedes == predecessor)
        #expect(candidate.manifest.recipes.last?.readinessTier == .experimental)
        let noPredecessor = try LocalRecipeAuthoringCompiler.prepare(draft, createdAt: fixtureTime, context: context)
        #expect(noPredecessor.manifest.supersedes == nil)
        #expect(candidate.manifestSHA256 != noPredecessor.manifestSHA256)
        let review = try LocalRecipeReviewBundle(draft: draft, candidate: candidate).encode()
        #expect(throws: (any Error).self) { try JSONDecoder().decode(RecipePackArchive.self, from: review) }
    }

    @Test("An update cannot name another pack, an equal version or a newer version", arguments: [
        ("org.ipxease.local.other", "1.0.0"), ("org.ipxease.local.signing-test", "1.1.0"),
        ("org.ipxease.local.signing-test", "2.0.0"),
    ])
    func rejectsWrongPredecessor(packID: String, version: String) throws {
        let draft = try fixtureDraft(version: "1.1.0")
        let predecessor = RecipePackVersionReference(packID: packID, version: try #require(SemanticVersion(version)))
        #expect(throws: LocalRecipeAuthoringError.self) {
            try LocalRecipeAuthoringCompiler.prepare(draft, createdAt: fixtureTime,
                context: context, supersedes: predecessor)
        }
    }

    @Test("Public identity metadata has no private key or trust-grant field")
    func publicMetadataOnly() throws {
        let identity = publicIdentity()
        try identity.validate()
        let bytes = try JSONEncoder().encode(identity)
        let object = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        #expect(Set(object.keys) == ["schemaVersion", "id", "revision", "name", "createdAt", "publicKey"])
        #expect(try JSONDecoder().decode(LocalRecipeSigningIdentity.self, from: bytes) == identity)
        #expect(identity.keyID == "local-ed25519-7cebb40f-0536-43af-990d-61675b29c0c3")
        #expect(identity.publicKeyFingerprintSHA256.count == 64)
        #expect(LocalRecipeSigningIdentity.publisherID == "org.ipxease.local.authoring")
    }

    @Test("Identity labels remain bounded and control-free", arguments: ["", " ", "name\nnext", String(repeating: "界", count: 43)])
    func invalidName(name: String) {
        #expect(throws: LocalRecipeSigningError.invalidIdentity) { try LocalRecipeSigningIdentity.validateName(name) }
    }

    @Test("A review cannot omit or substitute the current same-pack predecessor")
    func reviewedPredecessorMustBeCurrent() throws {
        let draft = try fixtureDraft(version: "1.1.0")
        let predecessor = RecipePackVersionReference(packID: draft.packID, version: try #require(SemanticVersion("1.0.0")))
        let candidate = try LocalRecipeAuthoringCompiler.prepare(draft, createdAt: fixtureTime,
            context: context, supersedes: predecessor)
        let state = try actionState(draft: draft, activePack: predecessor)
        let current = LocalRecipeSigningReviewSnapshot(identity: publicIdentity(),
            pack: .init(packID: draft.packID, version: draft.version),
            manifestSHA256: candidate.manifestSHA256, predecessor: predecessor, actionState: state)
        try current.validate()
        let missing = LocalRecipeSigningReviewSnapshot(identity: current.identity, pack: current.pack,
            manifestSHA256: current.manifestSHA256, predecessor: nil, actionState: state)
        #expect(throws: LocalRecipeSigningError.self) { try missing.validate() }
        let wrong = LocalRecipeSigningReviewSnapshot(identity: current.identity, pack: current.pack,
            manifestSHA256: current.manifestSHA256,
            predecessor: .init(packID: predecessor.packID, version: try #require(SemanticVersion("0.9.0"))),
            actionState: state)
        #expect(throws: LocalRecipeSigningError.self) { try wrong.validate() }
    }

    @Test("Review state rejects invalid hashes and overflowing catalog revisions")
    func stateBounds() throws {
        let draft = try fixtureDraft(version: "1.0.0")
        let valid = try actionState(draft: draft, activePack: nil)
        let invalidDigest = LocalRecipeSigningActionState(draftSHA256: "filename-only", basePack: valid.basePack,
            baseManifestSHA256: valid.baseManifestSHA256, activePack: nil, recipePackRevision: 0, trustRevision: 0)
        #expect(throws: LocalRecipeSigningError.self) { try invalidDigest.validate() }
        let overflow = LocalRecipeSigningActionState(draftSHA256: valid.draftSHA256, basePack: valid.basePack,
            baseManifestSHA256: valid.baseManifestSHA256, activePack: nil,
            recipePackRevision: UInt64.max, trustRevision: 0)
        #expect(throws: LocalRecipeSigningError.self) { try overflow.validate() }
    }

    private var context: RecipePackVerificationContext {
        .init(appVersion: SemanticVersion("0.1.0")!)
    }
    private var fixtureTime: Date { Date(timeIntervalSince1970: 1_800_000_000) }

    private func fixtureDraft(version: String) throws -> CustomRecipeDraft {
        .init(packSlug: "signing-test", version: try #require(SemanticVersion(version)),
            menuTitle: "Local signing fixture", family: .debian, firmware: [.uefiX64],
            exactVolumeLabel: "LOCAL_SIGNING_TEST", exactRelease: "local-2026.10",
            kernelPath: try ManagedRelativePath("local/vmlinuz"),
            initrdPaths: [try ManagedRelativePath("local/initrd.img")], options: [.dhcp],
            isoSourceArgument: .url, releaseNotes: "Synthetic signing foundation fixture.")
    }

    private func actionState(draft: CustomRecipeDraft,
                             activePack: RecipePackVersionReference?) throws -> LocalRecipeSigningActionState {
        let base = RecipePackManifest.builtInCore
        let archive = try RecipePackArchive.bundled(base)
        return .init(draftSHA256: RecipePackVerifier.sha256(try CustomRecipeDraft.encode(draft)),
            basePack: .init(packID: base.packID, version: base.version), baseManifestSHA256: archive.manifestSHA256,
            activePack: activePack, recipePackRevision: 4, trustRevision: 2)
    }

    private func publicIdentity() -> LocalRecipeSigningIdentity {
        .init(id: UUID(uuidString: "7CEBB40F-0536-43AF-990D-61675B29C0C3")!,
            revision: UUID(uuidString: "F3CE1427-055B-467A-AC5E-98BAF1B0896C")!,
            name: "Public-only fixture", createdAt: fixtureTime,
            publicKey: Data([0xd7, 0x5a, 0x98, 0x01, 0x82, 0xb1, 0x0a, 0xb7,
                0xd5, 0x4b, 0xfe, 0xd3, 0xc9, 0x64, 0x07, 0x3a,
                0x0e, 0xe1, 0x72, 0xf3, 0xda, 0xa6, 0x23, 0x25,
                0xaf, 0x02, 0x1a, 0x68, 0xf7, 0x07, 0x51, 0x1a]))
    }
}

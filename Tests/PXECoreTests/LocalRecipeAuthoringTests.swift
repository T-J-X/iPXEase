import Foundation
import Testing
@testable import PXECore

@Suite("Bounded local recipe authoring")
struct LocalRecipeAuthoringTests {
    @Test("preview retains the core and renders only managed Linux paths")
    func retainsBaseAndRendersTypedPreview() throws {
        let value = try candidate()
        #expect(Array(value.manifest.recipes.dropLast()) == RecipePackManifest.builtInCore.recipes)
        #expect(value.manifest.supportAssets == RecipePackManifest.builtInCore.supportAssets)
        #expect(value.manifest.recipes.last?.readinessTier == .experimental)
        #expect(value.manifest.recipes.last?.secureBootPolicy == .unsupported)
        #expect(value.preview.contains("http://192.0.2.1:8080/assets/00000000-0000-0000-0000-000000000000/local/vmlinuz"))
        #expect(value.preview.contains("url=http://192.0.2.1:8080/assets/00000000-0000-0000-0000-000000000000/source.iso"))
        #expect(!value.preview.contains("shell"))
        try LocalRecipePackScope.validate(value.manifest)
        try RecipePackVerifier.lintContents(value.manifest, assets: value.assets, context: context())
    }

    @Test("Local recipes keep exact ISO paths when differently cased files appear first")
    func exactRecipePaths() throws {
        let draft = try fixtureDraft()
        let recipe = LocalRecipeAuthoringCompiler.makeRecipe(draft)
        #expect(recipe.pathCasePolicy == .exact)
        var inspection = LocalRecipeAuthoringCompiler.makeFixture(draft, recipe: recipe).inspection
        let otherKernel = try ManagedRelativePath("LOCAL/Vmlinuz")
        inspection.relativePaths.insert(otherKernel, at: 0)
        let match = try #require(RecipeMatcher.match(recipe: recipe, inspection: inspection))
        #expect(match.resolvedAssets["kernel"] == draft.kernelPath)
        #expect(match.matchedEvidence.contains("path:\(draft.kernelPath.rawValue)"))
        inspection.relativePaths = [otherKernel] + draft.initrdPaths
        #expect(RecipeMatcher.match(recipe: recipe, inspection: inspection) == nil)
    }

    @Test("deterministic preview and canonical bytes bind the same materialized draft")
    func deterministicPreparation() throws {
        let first = try candidate()
        let second = try candidate()
        #expect(first.canonicalManifest == second.canonicalManifest)
        #expect(first.manifestSHA256 == second.manifestSHA256)
        #expect(first.preview == second.preview)
        #expect(first.draftSHA256 == second.draftSHA256)
    }

    @Test("variables, script delimiters, wildcard releases and path URLs fail closed", arguments: [
        "${net0/ip}", "release;reboot", "release*", "release?", "release\\next", "release\nnext",
    ])
    func rejectsUnsafeExactText(_ value: String) throws {
        var draft = try fixtureDraft()
        draft.exactRelease = value
        #expect(throws: LocalRecipeAuthoringError.self) { try draft.validate() }
    }

    @Test("managed paths still reject literal URL, whitespace and wildcard injection")
    func rejectsNonEditorPathVocabulary() throws {
        for path in ["local/https:vmlinuz", "local/vmlinuz file", "local/vmlinuz*", "local/vmlinuz%2fboot"] {
            var draft = try fixtureDraft()
            draft.kernelPath = try ManagedRelativePath(path)
            #expect(throws: LocalRecipeAuthoringError.self) { try draft.validate() }
        }
        #expect(throws: ContentPathError.self) { _ = try ManagedRelativePath("../vmlinuz") }
    }

    @Test("duplicate initrds and oversized notes do not materialize a candidate")
    func rejectsBounds() throws {
        var draft = try fixtureDraft()
        draft.initrdPaths.append(draft.initrdPaths[0])
        #expect(throws: LocalRecipeAuthoringError.self) { try draft.validate() }
        draft = try fixtureDraft()
        draft.releaseNotes = String(repeating: "x", count: 2_049)
        #expect(throws: LocalRecipeAuthoringError.self) { try draft.validate() }
        #expect(throws: LocalRecipeAuthoringError.self) {
            _ = try CustomRecipeDraft.decode(Data(repeating: 32, count: CustomRecipeDraft.maximumEncodedBytes + 1))
        }
    }

    @Test("unknown raw kernel options cannot be decoded as a typed draft")
    func rejectsRawArguments() throws {
        let data = try CustomRecipeDraft.encode(fixtureDraft())
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["options"] = ["init=/bin/sh"]
        #expect(throws: (any Error).self) {
            _ = try CustomRecipeDraft.decode(JSONSerialization.data(withJSONObject: object))
        }
        object["options"] = []
        object["inherits"] = ["self"]
        object["customIPXE"] = "chain https://unapproved.example/boot.ipxe"
        #expect(throws: LocalRecipeAuthoringError.self) {
            _ = try CustomRecipeDraft.decode(JSONSerialization.data(withJSONObject: object))
        }
    }

    @Test("editor policy mutations do not pass bounded authoring validation")
    func rejectsBaseAndPolicyChanges() throws {
        let value = try candidate()
        var changed = value.manifest
        changed.recipes[changed.recipes.count - 1].readinessTier = .ready
        #expect(throws: LocalRecipeAuthoringError.self) { try LocalRecipePackScope.validate(changed) }
        changed = value.manifest
        changed.recipes[changed.recipes.count - 1].detection.requiredMetadataPatterns = ["custom": ["*"]]
        #expect(throws: LocalRecipeAuthoringError.self) { try LocalRecipePackScope.validate(changed) }
    }

    @Test("duplicate embedded assets throw a bounded validation error instead of trapping")
    func rejectsDuplicateEmbeddedAssets() throws {
        var archive = try RecipePackArchive.bundled(.builtInCore)
        archive.assets[1] = archive.assets[0]
        #expect(throws: RecipePackError.supportAssetInvalid("count or duplicate path")) {
            _ = try RecipePackVerifier.verify(archive, trustStore: .init(), context: .init(
                appVersion: context().appVersion,
                bundledManifestDigests: [RecipePackManifest.builtInCore.packID: archive.manifestSHA256]))
        }
    }

    @Test("review bundles bind the validated draft and cannot decode as signed archives")
    func reviewBundleIsUnsignedAndBound() throws {
        let draft = try fixtureDraft()
        let value = try candidate()
        let bundle = try LocalRecipeReviewBundle(draft: draft, candidate: value)
        let bytes = try bundle.encode()
        #expect(throws: (any Error).self) { try JSONDecoder().decode(RecipePackArchive.self, from: bytes) }
        var changed = draft
        changed.exactRelease = "different-release"
        #expect(throws: LocalRecipeAuthoringError.self) { try LocalRecipeReviewBundle(draft: changed, candidate: value) }
        #expect(try CustomRecipeDraft.decode(CustomRecipeDraft.encode(draft)) == draft)
    }

    @Test("unsupported schema and malformed semantic version remain invalid after decoding")
    func rejectsMalformedVersionAndSchema() throws {
        var draft = try fixtureDraft()
        draft.schemaVersion = 2
        #expect(throws: LocalRecipeAuthoringError.self) { try CustomRecipeDraft.decode(CustomRecipeDraft.encode(draft)) }
        var object = try #require(JSONSerialization.jsonObject(with: CustomRecipeDraft.encode(fixtureDraft())) as? [String: Any])
        // SemanticVersion's wire format is a single validated string.
        #expect(object["version"] as? String == "1.0.0")
        object["version"] = "-1.0.0"
        #expect(throws: DecodingError.self) {
            try CustomRecipeDraft.decode(JSONSerialization.data(withJSONObject: object))
        }
        object["version"] = ["major": -1, "minor": 0, "patch": 0]
        #expect(throws: DecodingError.self) {
            try CustomRecipeDraft.decode(JSONSerialization.data(withJSONObject: object))
        }
    }

    private func fixtureDraft() throws -> CustomRecipeDraft {
        .init(packSlug: "authoring-test", version: try #require(SemanticVersion("1.0.0")),
            menuTitle: "Local Linux test", family: .debian, firmware: [.legacyBIOS, .uefiX64],
            exactVolumeLabel: "LOCAL_AUTHORING_TEST", exactRelease: "local-2026.09",
            kernelPath: try ManagedRelativePath("local/vmlinuz"),
            initrdPaths: [try ManagedRelativePath("local/initrd.img")],
            options: [.dhcp, .quiet], isoSourceArgument: .url, releaseNotes: "Experimental test draft.")
    }

    private func context() -> RecipePackVerificationContext { .init(appVersion: SemanticVersion("0.1.0")!) }

    private func candidate() throws -> LocalRecipeCandidate {
        try LocalRecipeAuthoringCompiler.prepare(fixtureDraft(), createdAt: Date(timeIntervalSince1970: 1_800_000_000), context: context())
    }
}

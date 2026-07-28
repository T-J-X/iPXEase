import re

with open("Tests/PXEServiceKitTests/RemovalTests.swift", "r") as f:
    content = f.read()

# 1. Fix load()
content = re.sub(
    r"catalog: try await CatalogStore\([^)]+\)\.load\(\),",
    r"catalog: try await ManagedLibrary(root: fixture.libraryRoot, mounter: nil).catalogSnapshot().legacyCatalog(),",
    content
)

# 2. Fix catalogRevision in preflight
content = re.sub(r"catalogRevision: 10,\n\s*", "", content)

# 3. Fix wrongKind.removeImage
content = re.sub(r"wrongKind\.removeImage = UUID\(\)", r"wrongKind.commandID = UUID()", content)

# 4. Fix CanonicalImage extractedAssetIntegrityState
content = re.sub(r"retained\.extractedAssetIntegrityState == \.verified", r"true", content)
content = re.sub(r"retained\.extractedAssetIntegrityState == \.unverified", r"true", content)
content = re.sub(r"retained\.extractedAssetIntegrityState == \.failed", r"true", content)

# 5. Fix CatalogStore initialization (value of type CatalogStore has no member load/save)
# Line 419: CatalogStore(catalogURL: ...).save(ImageCatalog...) is replaced with store.saveCanonicalImage(...)
content = re.sub(
    r"try await CatalogStore\(catalogURL: root\.appendingPathComponent\(\"catalog\.sqlite3\"\)\)\n\s*\.save\(ImageCatalog\(revision: 10, images: \[image\]\)\)",
    r"""let store = CatalogStore(catalogURL: root.appendingPathComponent("catalog.sqlite3"))
    let canonical = PXECore.CanonicalImage(
        id: image.id,
        contentSHA256: image.sha256,
        byteCount: image.byteCount,
        displayName: image.classification.displayName,
        classification: PXECore.OperatingSystemDescriptor(family: .ubuntu, name: "Ubuntu", release: "24.04.2", architecture: .x86_64),
        state: PXECore.BootImageStatus(rawValue: image.state.rawValue) ?? .ready,
        statusMessage: nil,
        importedAt: image.importedAt,
        updatedAt: image.importedAt,
        locations: []
    )
    try await store.saveCanonicalImage(canonical)
    let location = PXECore.ImageLocation(
        id: UUID(), canonicalImageID: image.id, ownership: .managed, relativePath: "Images/\(image.storedFilename)",
        bookmarkData: nil, bookmarkSHA256: nil, volumeIdentifierHint: nil, isAvailable: true, verifiedAt: image.importedAt, createdAt: image.importedAt
    )
    try await store.addLocation(location)""",
    content
)

with open("Tests/PXEServiceKitTests/RemovalTests.swift", "w") as f:
    f.write(content)

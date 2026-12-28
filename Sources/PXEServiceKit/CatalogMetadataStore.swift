import Foundation
import PXECore
import SQLite3

extension CatalogStore {
    private func emptyPageValues(for kind: PXECore.CatalogMetadataKind) -> PXECore.CatalogMetadataPageValues {
        switch kind {
        case .operations: .operations([])
        case .profiles: .profiles([])
        case .sessions: .sessions([])
        case .sessionEvents: .sessionEvents([])
        case .recipes: .recipes([])
        case .providers: .providers([])
        case .evidence: .evidence([])
        case .categories: .categories([])
        case .tags: .tags([])
        case .categoryMemberships: .categoryMemberships([])
        case .tagMemberships: .tagMemberships([])
        case .windowsDriverSources: .windowsDriverSources([])
        }
    }

    private func readPageValues(
        kind: PXECore.CatalogMetadataKind,
        scopeID: UUID?,
        limit: Int,
        offset: Int,
        database: OpaquePointer
    ) throws -> PXECore.CatalogMetadataPageValues {
        switch kind {
        case .operations:
            .operations(try readOperations(from: database, limit: limit, offset: offset))
        case .profiles:
            .profiles(try readProfiles(from: database, limit: limit, offset: offset))
        case .sessions:
            .sessions(try readSessions(
                from: database,
                includeEvents: false,
                limit: limit,
                offset: offset
            ).map(PXECore.ClientSessionSummary.init(session:)))
        case .sessionEvents:
            if let scopeID {
                .sessionEvents(try readSessionEvents(
                    sessionID: scopeID,
                    database: database,
                    limit: limit,
                    offset: offset
                ))
            } else {
                throw ServiceError.invalidConfiguration("A session event page requires a session identifier.")
            }
        case .recipes:
            .recipes(try readRecipes(from: database, limit: limit, offset: offset))
        case .providers:
            .providers(try readProviders(from: database, limit: limit, offset: offset))
        case .evidence:
            .evidence(try readEvidence(from: database, limit: limit, offset: offset))
        case .categories:
            .categories(try readCategories(from: database, limit: limit, offset: offset))
        case .tags:
            .tags(try readTags(from: database, limit: limit, offset: offset))
        case .categoryMemberships:
            .categoryMemberships(try readCategoryMemberships(from: database, limit: limit, offset: offset))
        case .tagMemberships:
            .tagMemberships(try readTagMemberships(from: database, limit: limit, offset: offset))
        case .windowsDriverSources:
            .windowsDriverSources(try readWindowsDriverSources(from: database, limit: limit, offset: offset))
        }
    }

    private static var maximumMetadataMembershipsPerImage: Int { 4_096 }
    private static var maximumMetadataRecords: Int64 { 250_000 }
    private static var maximumProfileRevision: UInt64 { UInt64(Int64.max) }

    public func catalogMetadataSnapshot() throws -> PXECore.CatalogMetadataSnapshot {
        guard FileManager.default.fileExists(atPath: catalogURL.path) else { return .init() }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .read)
            return try readCatalogMetadataSnapshot(from: database)
        }
    }

    public func catalogOperation(id: UUID) throws -> PXECore.CatalogOperation? {
        guard FileManager.default.fileExists(atPath: catalogURL.path) else { return nil }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .read)
            try validateMetadataBounds(in: database, operation: .read)
            return try readOperation(id: id, from: database)
        }
    }

    /// Reads operation summaries from one freshly validated connection. The
    /// reconciliation caller supplies the bounded durable journal's identifiers.
    func catalogOperations(ids: [UUID]) throws -> [UUID: PXECore.CatalogOperation] {
        guard Int64(ids.count) <= Self.maximumMetadataRecords else {
            throw ServiceError.invalidConfiguration("The operation lookup exceeds the catalog metadata safety limit.")
        }
        let uniqueIDs = Set(ids)
        guard !uniqueIDs.isEmpty,
              FileManager.default.fileExists(atPath: catalogURL.path) else { return [:] }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .read)
            try execute("BEGIN DEFERRED", on: database, operation: .read)
            var committed = false
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .read) } }
            try validateMetadataBounds(in: database, operation: .read)
            var operations: [UUID: PXECore.CatalogOperation] = [:]
            for id in uniqueIDs {
                if let operation = try readOperation(id: id, from: database) {
                    operations[id] = operation
                }
            }
            try execute("COMMIT", on: database, operation: .read)
            committed = true
            return operations
        }
    }

    public func recentClientSessions(limit: Int) throws -> [PXECore.ClientSession] {
        let boundedLimit = max(1, min(limit, 256))
        guard FileManager.default.fileExists(atPath: catalogURL.path) else { return [] }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .read)
            try validateMetadataBounds(in: database, operation: .read)
            return try readSessions(
                from: database,
                includeEvents: true,
                limit: boundedLimit,
                offset: 0
            )
        }
    }

    public func catalogMetadataPage(
        _ request: PXECore.CatalogMetadataListingRequest
    ) throws -> PXECore.CatalogMetadataPage {
        try request.validate()
        guard FileManager.default.fileExists(atPath: catalogURL.path) else {
            if let cursor = request.cursor, cursor.revision != 0 {
                throw ServiceError.invalidConfiguration("The catalog changed while metadata pages were being read.")
            }
            return PXECore.CatalogMetadataPage(
                revision: 0,
                values: emptyPageValues(for: request.kind)
            )
        }
        return try withDatabase(allowCreate: false) { database in
            try configureAndMigrate(database, operation: .read)
            try validateMetadataBounds(in: database, operation: .read)
            let revision = try catalogRevision(in: database)
            if let cursor = request.cursor, cursor.revision != revision {
                throw ServiceError.invalidConfiguration("The catalog changed while metadata pages were being read.")
            }
            let offset = request.cursor?.offset ?? 0
            let fetched = try readPageValues(
                kind: request.kind,
                scopeID: request.scopeID,
                limit: request.limit + 1,
                offset: offset,
                database: database
            )
            let hasMore = fetched.count > request.limit
            let values = fetched.prefix(request.limit)
            let nextCursor = hasMore ? PXECore.CatalogMetadataCursor(
                kind: request.kind,
                revision: revision,
                offset: offset + request.limit,
                scopeID: request.scopeID
            ) : nil
            return PXECore.CatalogMetadataPage(
                revision: revision,
                values: values,
                nextCursor: nextCursor
            )
        }
    }

    @discardableResult
    public func applyCatalogMetadataMutation(
        _ mutation: PXECore.CatalogMetadataMutation
    ) throws -> PXECore.CatalogMetadataMutationReceipt {
        try validateMutationContract(mutation)
        try prepareForRelationalMutation()
        return try withDatabase(allowCreate: true) { database in
            try configureAndMigrate(database, operation: .write)
            var committed = false
            try execute("BEGIN IMMEDIATE", on: database, operation: .write)
            defer { if !committed { try? execute("ROLLBACK", on: database, operation: .write) } }
            try apply(mutation, to: database)
            try validateMetadataBounds(in: database, operation: .write)
            let revision = try bumpCatalogRevision(in: database)
            try execute("COMMIT", on: database, operation: .write)
            committed = true
            let identity = mutation.receiptIdentity
            return PXECore.CatalogMetadataMutationReceipt(
                revision: revision,
                kind: identity.kind,
                recordIdentifier: identity.identifier,
                action: identity.action
            )
        }
    }

    public func applyImageMetadataBulk(
        _ request: PXECore.ImageMetadataBulkRequest,
        commandID: UUID
    ) throws -> PXECore.ImageMetadataBulkResult {
        try request.validate()
        try prepareForRelationalMutation()
        return try withDatabase(allowCreate: true) { database in
            try configureAndMigrate(database, operation: .write)
            var outcomes: [PXECore.ImageMetadataBulkTargetResult] = []
            outcomes.reserveCapacity(request.imageIDs.count)

            for imageID in request.imageIDs {
                try execute("SAVEPOINT image_metadata_target", on: database, operation: .write)
                do {
                    try requireRecord(
                        imageID.uuidString,
                        table: "canonical_image",
                        field: "bulk metadata image",
                        database: database
                    )
                    if let mode = request.categoryMode, let requested = request.categoryIDs {
                        let current = try membershipIDs(
                            imageID: imageID,
                            table: "image_category_membership",
                            relatedColumn: "category_id",
                            database: database
                        )
                        try replaceMemberships(
                            imageID: imageID,
                            relatedIDs: apply(mode, requested: requested, current: current),
                            table: "image_category_membership",
                            relatedTable: "image_category",
                            relatedColumn: "category_id",
                            database: database
                        )
                    }
                    if let mode = request.tagMode, let requested = request.tagIDs {
                        let current = try membershipIDs(
                            imageID: imageID,
                            table: "image_tag_membership",
                            relatedColumn: "tag_id",
                            database: database
                        )
                        try replaceMemberships(
                            imageID: imageID,
                            relatedIDs: apply(mode, requested: requested, current: current),
                            table: "image_tag_membership",
                            relatedTable: "image_tag",
                            relatedColumn: "tag_id",
                            database: database
                        )
                    }
                    try validateMetadataBounds(in: database, operation: .write)
                    _ = try bumpCatalogRevision(in: database)
                    let categoryCount = try membershipIDs(
                        imageID: imageID,
                        table: "image_category_membership",
                        relatedColumn: "category_id",
                        database: database
                    ).count
                    let tagCount = try membershipIDs(
                        imageID: imageID,
                        table: "image_tag_membership",
                        relatedColumn: "tag_id",
                        database: database
                    ).count
                    try execute("RELEASE image_metadata_target", on: database, operation: .write)
                    outcomes.append(.init(
                        imageID: imageID,
                        status: .succeeded,
                        categoryCount: categoryCount,
                        tagCount: tagCount
                    ))
                } catch ServiceError.invalidConfiguration(let message) {
                    try execute("ROLLBACK TO image_metadata_target", on: database, operation: .write)
                    try execute("RELEASE image_metadata_target", on: database, operation: .write)
                    outcomes.append(.init(
                        imageID: imageID,
                        status: .failed,
                        message: String(message.prefix(1_024))
                    ))
                } catch {
                    try? execute("ROLLBACK TO image_metadata_target", on: database, operation: .write)
                    try? execute("RELEASE image_metadata_target", on: database, operation: .write)
                    throw error
                }
            }

            let result = PXECore.ImageMetadataBulkResult(
                commandID: commandID,
                catalogRevision: try catalogRevision(in: database),
                outcomes: outcomes
            )
            try result.validate(for: request)
            return result
        }
    }

    private func apply(
        _ mode: PXECore.ImageMetadataBulkMode,
        requested: [UUID],
        current: [UUID]
    ) -> [UUID] {
        let requestedSet = Set(requested)
        let currentSet = Set(current)
        let result: Set<UUID> = switch mode {
        case .add: currentSet.union(requestedSet)
        case .remove: currentSet.subtracting(requestedSet)
        case .replace: requestedSet
        }
        return result.sorted { $0.uuidString < $1.uuidString }
    }

    private func membershipIDs(
        imageID: UUID,
        table: String,
        relatedColumn: String,
        database: OpaquePointer
    ) throws -> [UUID] {
        let allowed = [
            "image_category_membership": "category_id",
            "image_tag_membership": "tag_id",
        ]
        guard allowed[table] == relatedColumn else {
            throw ServiceError.invalidConfiguration("An invalid image membership table was requested.")
        }
        let sql = "SELECT \(relatedColumn) FROM \(table) WHERE canonical_image_id = ? ORDER BY \(relatedColumn)"
        var result: [UUID] = []
        try withStatement(sql, database: database, context: "read image memberships", operation: .read) { statement in
            guard sqlite3_bind_text(statement, 1, imageID.uuidString, -1, sqliteTransient) == SQLITE_OK else {
                throw currentSQLiteError(database, context: "bind image memberships", operation: .read)
            }
            while true {
                switch sqlite3_step(statement) {
                case SQLITE_ROW:
                    guard let value = text(at: 0, from: statement), let id = UUID(uuidString: value) else {
                        throw ServiceError.catalogCorrupt("An image membership identifier is invalid.")
                    }
                    result.append(id)
                case SQLITE_DONE:
                    return
                default:
                    throw currentSQLiteError(database, context: "read image memberships", operation: .read)
                }
            }
        }
        return result
    }

    func bumpCatalogRevision(in database: OpaquePointer) throws -> UInt64 {
        let currentText = try recordText(
            "SELECT revision FROM catalog_metadata WHERE singleton = ?",
            value: "1",
            database: database,
            field: "catalog revision"
        )
        guard let current = UInt64(currentText), String(current) == currentText else {
            throw ServiceError.catalogCorrupt("The catalog revision is invalid.")
        }
        let (next, overflow) = current.addingReportingOverflow(1)
        guard !overflow, next <= UInt64(Int64.max) else {
            throw ServiceError.invalidConfiguration("The catalog revision cannot advance further.")
        }
        let sql = "UPDATE catalog_metadata SET revision = ?, updated_at = ? WHERE singleton = 1"
        try withStatement(sql, database: database, context: "advance the catalog revision", operation: .write) { statement in
            guard sqlite3_bind_text(statement, 1, String(next), -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_double(statement, 2, Date().timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE,
                  sqlite3_changes(database) == 1 else {
                throw currentSQLiteError(database, context: "advance the catalog revision", operation: .write)
            }
        }
        return next
    }

    func catalogRevision(in database: OpaquePointer) throws -> UInt64 {
        let text = try recordText(
            "SELECT revision FROM catalog_metadata WHERE singleton = ?",
            value: "1",
            database: database,
            field: "catalog revision"
        )
        guard let revision = UInt64(text), String(revision) == text else {
            throw ServiceError.catalogCorrupt("The catalog revision is invalid.")
        }
        return revision
    }

    private func validateMutationContract(_ mutation: PXECore.CatalogMetadataMutation) throws {
        try mutation.validateForPersistence()
    }

    private func apply(
        _ mutation: PXECore.CatalogMetadataMutation,
        to database: OpaquePointer
    ) throws {
        switch mutation {
        case .upsertOperation(let record): try upsertOperation(record, into: database)
        case .removeOperation(let id): try deleteID(id.uuidString, from: "catalog_operation", database: database)
        case .upsertProfile(let profile): try upsertProfile(profile, into: database)
        case .removeProfile(let deletion): try removeProfile(deletion, from: database)
        case .reorderProfiles(let order): try reorderProfiles(order, in: database)
        case .upsertSession(let session): try upsertSession(session, into: database)
        case .removeSession(let id): try deleteID(id.uuidString, from: "client_session", database: database)
        case .upsertRecipe(let recipe): try upsertRecipe(recipe, into: database)
        case .removeRecipe(let id): try deleteID(id, from: "boot_recipe", database: database)
        case .upsertProvider(let provider): try upsertProvider(provider, into: database)
        case .removeProvider(let id): try removeProvider(id, from: database)
        case .upsertEvidence(let evidence): try upsertEvidence(evidence, into: database)
        case .removeEvidence(let id): try deleteID(id.uuidString, from: "compatibility_evidence", database: database)
        case .upsertCategory(let category): try upsertCategory(category, into: database)
        case .removeCategory(let id): try removeCategory(id, from: database)
        case .setImageCategories(let imageID, let categoryIDs):
            try replaceMemberships(
                imageID: imageID,
                relatedIDs: categoryIDs,
                table: "image_category_membership",
                relatedTable: "image_category",
                relatedColumn: "category_id",
                database: database
            )
        case .upsertTag(let tag): try upsertTag(tag, into: database)
        case .removeTag(let id): try deleteID(id.uuidString, from: "image_tag", database: database)
        case .setImageTags(let imageID, let tagIDs):
            try replaceMemberships(
                imageID: imageID,
                relatedIDs: tagIDs,
                table: "image_tag_membership",
                relatedTable: "image_tag",
                relatedColumn: "tag_id",
                database: database
            )
        case .upsertWindowsDriverSource(let record):
            try upsertWindowsDriverSource(record, into: database)
        case .removeWindowsDriverSource(let deletion):
            try removeWindowsDriverSource(deletion, from: database)
        }
    }
}

extension CatalogStore {
    private func upsertOperation(_ record: PXECore.CatalogOperation, into database: OpaquePointer) throws {
        try requireOptionalRecord(record.imageID?.uuidString, table: "canonical_image", field: "operation image", database: database)
        try enforceInsertCapacity(table: "catalog_operation", id: record.id.uuidString, database: database)
        let sql = """
            INSERT INTO catalog_operation(
                id, kind, phase, canonical_image_id, requested_at, updated_at, completed_at,
                progress_completed, progress_total, message, failure_code, retryable
            ) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                kind = excluded.kind, phase = excluded.phase,
                canonical_image_id = excluded.canonical_image_id,
                requested_at = excluded.requested_at, updated_at = excluded.updated_at,
                completed_at = excluded.completed_at,
                progress_completed = excluded.progress_completed,
                progress_total = excluded.progress_total, message = excluded.message,
                failure_code = excluded.failure_code, retryable = excluded.retryable
            """
        try withStatement(sql, database: database, context: "write a catalog operation", operation: .write) { statement in
            guard sqlite3_bind_text(statement, 1, record.id.uuidString, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 2, record.kind.rawValue, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 3, record.phase.rawValue, -1, sqliteTransient) == SQLITE_OK,
                  bind(record.imageID?.uuidString, at: 4, to: statement) == SQLITE_OK,
                  sqlite3_bind_double(statement, 5, record.requestedAt.timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_bind_double(statement, 6, record.updatedAt.timeIntervalSince1970) == SQLITE_OK,
                  bind(record.completedAt, at: 7, to: statement) == SQLITE_OK,
                  sqlite3_bind_int64(statement, 8, record.progressCompleted) == SQLITE_OK,
                  bind(record.progressTotal, at: 9, to: statement) == SQLITE_OK,
                  bind(record.message, at: 10, to: statement) == SQLITE_OK,
                  bind(record.failureCode, at: 11, to: statement) == SQLITE_OK,
                  sqlite3_bind_int(statement, 12, record.isRetryable ? 1 : 0) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "write a catalog operation", operation: .write)
            }
        }
    }

    private func upsertProfile(_ profile: PXECore.BootProfile, into database: OpaquePointer) throws {
        try profile.validateForPersistence()
        try requireRecord(profile.imageID.uuidString, table: "canonical_image", field: "profile image", database: database)
        try validateAutomatedInstallConfiguration(profile, database: database)
        try validateEnabledProfilePublicationPolicy(profile, database: database)
        try enforceInsertCapacity(table: "boot_profile", id: profile.id.uuidString, database: database)
        let currentRevision = try profileRevision(profile.id, database: database)
        let storedRevision: UInt64
        if let currentRevision {
            guard currentRevision == profile.revision else {
                throw ServiceError.invalidConfiguration(
                    "The boot profile changed before this edit was committed. Refresh and try again."
                )
            }
            guard currentRevision < Self.maximumProfileRevision else {
                throw ServiceError.invalidConfiguration("The boot profile revision cannot advance further.")
            }
            storedRevision = currentRevision + 1
        } else {
            guard profile.revision == 1 else {
                throw ServiceError.invalidConfiguration("A new boot profile must begin at revision 1.")
            }
            storedRevision = 1
        }
        if profile.isDefault {
            if let previousDefaultID = try defaultProfileID(excluding: profile.id, database: database),
               let previousDefaultRevision = try profileRevision(previousDefaultID, database: database),
               previousDefaultRevision >= Self.maximumProfileRevision {
                throw ServiceError.invalidConfiguration("The previous default profile revision cannot advance further.")
            }
            try withStatement(
                """
                UPDATE boot_profile
                SET is_default = 0,
                    updated_at = MAX(updated_at, ?),
                    revision = CAST(CAST(revision AS INTEGER) + 1 AS TEXT)
                WHERE is_default = 1 AND id <> ?
                """,
                database: database,
                context: "clear the previous default profile",
                operation: .write
            ) { statement in
                guard sqlite3_bind_double(statement, 1, profile.updatedAt.timeIntervalSince1970) == SQLITE_OK,
                      sqlite3_bind_text(statement, 2, profile.id.uuidString, -1, sqliteTransient) == SQLITE_OK,
                      sqlite3_step(statement) == SQLITE_DONE else {
                    throw currentSQLiteError(database, context: "clear the previous default profile", operation: .write)
                }
            }
        }
        let customizationJSON: String?
        if let customization = profile.customization {
            let data = try JSONEncoder().encode(customization)
            guard data.count <= 262_144 else {
                throw ServiceError.invalidConfiguration("The customization draft exceeds its storage bound.")
            }
            customizationJSON = String(decoding: data, as: UTF8.self)
        } else {
            customizationJSON = nil
        }
        let unattendedPayloadJSON: String?
        if let unattendedPayload = profile.unattendedPayload {
            let data = try JSONEncoder().encode(unattendedPayload)
            guard !data.isEmpty, data.count <= 262_144 else {
                throw ServiceError.invalidConfiguration("The setup payload exceeds its storage bound.")
            }
            unattendedPayloadJSON = String(decoding: data, as: UTF8.self)
        } else {
            unattendedPayloadJSON = nil
        }
        let sql = """
            INSERT INTO boot_profile(
                id, canonical_image_id, name, enabled, is_default, custom_script, customization_json, created_at, updated_at,
                sort_order, timeout_seconds, revision, install_mode, automation_adapter,
                automation_pack_id, automation_pack_version, automation_pack_manifest_sha256,
                automation_bundle_path, automation_bundle_byte_count, automation_bundle_sha256, windows_smb_mode,
                unattended_payload_json
            ) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                canonical_image_id = excluded.canonical_image_id, name = excluded.name,
                enabled = excluded.enabled, is_default = excluded.is_default,
                custom_script = excluded.custom_script, customization_json = excluded.customization_json,
                updated_at = excluded.updated_at, sort_order = excluded.sort_order,
                timeout_seconds = excluded.timeout_seconds, revision = excluded.revision,
                install_mode = excluded.install_mode,
                automation_adapter = excluded.automation_adapter,
                automation_pack_id = excluded.automation_pack_id,
                automation_pack_version = excluded.automation_pack_version,
                automation_pack_manifest_sha256 = excluded.automation_pack_manifest_sha256,
                automation_bundle_path = excluded.automation_bundle_path,
                automation_bundle_byte_count = excluded.automation_bundle_byte_count,
                automation_bundle_sha256 = excluded.automation_bundle_sha256,
                windows_smb_mode = excluded.windows_smb_mode,
                unattended_payload_json = excluded.unattended_payload_json
            """
        let automated = profile.automatedInstall
        try withStatement(sql, database: database, context: "write a boot profile", operation: .write) { statement in
            guard sqlite3_bind_text(statement, 1, profile.id.uuidString, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 2, profile.imageID.uuidString, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 3, profile.name, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_int(statement, 4, profile.isEnabled ? 1 : 0) == SQLITE_OK,
                  sqlite3_bind_int(statement, 5, profile.isDefault ? 1 : 0) == SQLITE_OK,
                  bind(profile.customScript, at: 6, to: statement) == SQLITE_OK,
                  bind(customizationJSON, at: 7, to: statement) == SQLITE_OK,
                  sqlite3_bind_double(statement, 8, profile.createdAt.timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_bind_double(statement, 9, profile.updatedAt.timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_bind_int64(statement, 10, Int64(profile.sortOrder)) == SQLITE_OK,
                  sqlite3_bind_int64(statement, 11, Int64(profile.timeoutSeconds)) == SQLITE_OK,
                  sqlite3_bind_text(statement, 12, String(storedRevision), -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 13, profile.installMode.rawValue, -1, sqliteTransient) == SQLITE_OK,
                  bind(automated?.adapter.rawValue, at: 14, to: statement) == SQLITE_OK,
                  bind(automated?.recipePack.packID, at: 15, to: statement) == SQLITE_OK,
                  bind(automated?.recipePack.version.description, at: 16, to: statement) == SQLITE_OK,
                  bind(automated?.recipePackManifestSHA256, at: 17, to: statement) == SQLITE_OK,
                  bind(automated?.bundleAsset.relativePath.rawValue, at: 18, to: statement) == SQLITE_OK,
                  bind(automated?.bundleAsset.byteCount, at: 19, to: statement) == SQLITE_OK,
                  bind(automated?.bundleAsset.sha256, at: 20, to: statement) == SQLITE_OK,
                  sqlite3_bind_text(statement, 21, profile.windowsSMBMode.rawValue, -1, sqliteTransient) == SQLITE_OK,
                  bind(unattendedPayloadJSON, at: 22, to: statement) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "write a boot profile", operation: .write)
            }
        }
        try replaceProfileFirmware(profile.allowedFirmware, profileID: profile.id, database: database)
        try replaceProfileArguments(profile.kernelArguments, profileID: profile.id, database: database)
        try normalizeProfileOrder(in: database)
        try normalizeProfileDefault(in: database)
    }

    private func validateEnabledProfilePublicationPolicy(
        _ profile: PXECore.BootProfile,
        database: OpaquePointer
    ) throws {
        guard profile.isEnabled else { return }
        if let reason = BootInstallPublicationPolicy.configurationBlockReason(for: profile) {
            throw ServiceError.invalidConfiguration(reason.serviceMessage)
        }
        guard profile.customScript == nil else {
            throw ServiceError.invalidConfiguration(
                "Custom iPXE profile scripts are not enabled in the production publisher."
            )
        }
        var imageState: ManagedImageState?
        try withBoundStatement(
            "SELECT state FROM canonical_image WHERE id = ?",
            value: profile.imageID.uuidString,
            database: database,
            context: "read the boot profile image state"
        ) { statement in
            guard sqlite3_step(statement) == SQLITE_ROW,
                  let rawState = text(at: 0, from: statement),
                  let state = ManagedImageState(rawValue: rawState),
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw corrupt("The boot profile image state is invalid.")
            }
            imageState = state
        }
        guard imageState == .ready else {
            throw ServiceError.invalidConfiguration("An enabled boot profile must reference a Ready image.")
        }

        var supported: Set<PXECore.FirmwareMode> = []
        try withBoundStatement(
            "SELECT firmware FROM image_firmware WHERE canonical_image_id = ? ORDER BY firmware",
            value: profile.imageID.uuidString,
            database: database,
            context: "read boot profile image firmware"
        ) { statement in
            try readRows(from: statement, database: database, context: "read boot profile image firmware") {
                guard let rawFirmware = text(at: 0, from: statement),
                      let firmware = FirmwareKind(rawValue: rawFirmware) else {
                    throw corrupt("The boot profile image firmware is invalid.")
                }
                switch firmware {
                case .bios: supported.insert(.legacyBIOS)
                case .uefiX64, .secureBootX64: supported.insert(.uefiX64)
                }
            }
        }
        guard Set(profile.allowedFirmware).isSubset(of: supported) else {
            throw ServiceError.invalidConfiguration(
                "An enabled boot profile cannot advertise firmware its image has not validated."
            )
        }
        // A package reviewed in the editor may outlive the image facts it
        // was reviewed against. Check the current row inside this write.
        guard let reference = profile.customization?.windowsDriverPayload else { return }
        if let sourceID = profile.customization?.driverSourceID, sourceID != reference.sourceID {
            throw ServiceError.invalidConfiguration(
                "The driver package and inventory selection differ. Remove the package, then choose its folder again."
            )
        }
        guard profile.windowsSMBMode == .authenticatedSession else {
            throw ServiceError.invalidConfiguration(
                "Driver delivery requires the protected network installer. Change Windows source access or remove this package."
            )
        }
        try withBoundStatement(
            "SELECT os_family, windows_media_json FROM canonical_image WHERE id = ?",
            value: profile.imageID.uuidString,
            database: database,
            context: "read Windows Setup driver capability"
        ) { statement in
            guard sqlite3_step(statement) == SQLITE_ROW,
                  let rawFamily = text(at: 0, from: statement),
                  let family = OperatingSystemFamily(rawValue: rawFamily) else {
                throw corrupt("The boot profile image family is invalid.")
            }
            let media = try decodeWindowsMediaMetadata(data(at: 1, from: statement), family: family)
            guard sqlite3_step(statement) == SQLITE_DONE else { throw corrupt("The boot profile image is ambiguous.") }
            let unsupported = ServiceError.invalidConfiguration(
                "Driver delivery requires Windows 11 and inspected Windows PE 24H2 or later. Review Windows Setup information or remove the package before enabling this profile."
            )
            guard family == .windows11, let media,
                  (22_000...Int(UInt32.max)).contains(media.build),
                  media.supportsSetupDriverDelivery else {
                throw unsupported
            }
        }
    }

    private func validateAutomatedInstallConfiguration(
        _ profile: PXECore.BootProfile,
        database: OpaquePointer
    ) throws {
        guard let reference = profile.automatedInstall else { return }

        var imageFamily: PXECore.OperatingSystemFamily?
        var imagePackID: String?
        var imagePackVersion: String?
        var imagePackManifestSHA256: String?
        try withBoundStatement(
            "SELECT os_family, recipe_pack_id, recipe_pack_version, recipe_pack_manifest_sha256 FROM canonical_image WHERE id = ?",
            value: profile.imageID.uuidString,
            database: database,
            context: "read automated-install image binding"
        ) { statement in
            guard sqlite3_step(statement) == SQLITE_ROW,
                  let rawFamily = text(at: 0, from: statement),
                  let family = OperatingSystemFamily(rawValue: rawFamily) else {
                throw corrupt("The automated-install image binding is invalid.")
            }
            let packID = text(at: 1, from: statement)
            let packVersion = text(at: 2, from: statement)
            let packManifestSHA256 = text(at: 3, from: statement)
            guard sqlite3_step(statement) == SQLITE_DONE else {
                throw corrupt("The automated-install image binding is duplicated.")
            }
            imageFamily = family.coreFamily
            imagePackID = packID
            imagePackVersion = packVersion
            imagePackManifestSHA256 = packManifestSHA256
        }

        guard let imageFamily,
              reference.adapter.supports(imageFamily) else {
            throw ServiceError.invalidConfiguration(
                "The selected automated-install adapter does not support this image's operating-system family."
            )
        }
        guard imagePackID == reference.recipePack.packID,
              imagePackVersion == reference.recipePack.version.description,
              imagePackManifestSHA256 == reference.recipePackManifestSHA256 else {
            throw ServiceError.invalidConfiguration(
                "The automated-install configuration bundle is not bound to the image's exact verified recipe pack."
            )
        }

        let sql = """
            SELECT count(*)
            FROM recipe_pack AS pack
            JOIN recipe_pack_asset AS asset
              ON asset.pack_id = pack.pack_id AND asset.version = pack.version
            WHERE pack.pack_id = ? AND pack.version = ?
              AND pack.manifest_sha256 = ? AND pack.lifecycle_state = 'active'
              AND asset.relative_path = ? AND asset.byte_count = ? AND asset.sha256 = ?
            """
        try withStatement(
            sql,
            database: database,
            context: "validate an automated-install configuration bundle",
            operation: .read
        ) { statement in
            guard bind(reference.recipePack.packID, at: 1, to: statement) == SQLITE_OK,
                  bind(reference.recipePack.version.description, at: 2, to: statement) == SQLITE_OK,
                  bind(reference.recipePackManifestSHA256, at: 3, to: statement) == SQLITE_OK,
                  bind(reference.bundleAsset.relativePath.rawValue, at: 4, to: statement) == SQLITE_OK,
                  bind(reference.bundleAsset.byteCount, at: 5, to: statement) == SQLITE_OK,
                  bind(reference.bundleAsset.sha256, at: 6, to: statement) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_ROW,
                  sqlite3_column_int64(statement, 0) == 1,
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw ServiceError.invalidConfiguration(
                    "The automated-install configuration bundle is missing, inactive, or no longer matches its signed digest."
                )
            }
        }
    }

    func ensureInitialProfile(for image: ManagedBootImage, in database: OpaquePointer) throws {
        guard image.state == .ready else { return }
        let firmware = Set(image.classification.supportedFirmware.compactMap { value -> PXECore.FirmwareMode? in
            switch value {
            case .bios: .legacyBIOS
            case .uefiX64, .secureBootX64: .uefiX64
            }
        }).sorted { $0.rawValue < $1.rawValue }
        guard !firmware.isEmpty else {
            throw ServiceError.invalidConfiguration("A ready image requires firmware evidence before profile creation.")
        }
        let existingCount = try boundScalarInt64(
            "SELECT count(*) FROM boot_profile WHERE canonical_image_id = ?",
            value: image.id.uuidString,
            database: database
        )
        guard existingCount == 0 else { return }
        let baseName = boundedUTF8Prefix(image.classification.displayName, maximumBytes: 100)
        let nameCount = try boundScalarInt64(
            "SELECT count(*) FROM boot_profile WHERE name = ? COLLATE NOCASE",
            value: baseName,
            database: database
        )
        let name = nameCount == 0
            ? baseName
            : "\(baseName) \(image.id.uuidString.prefix(8))"
        let defaultCount = try scalarInt64(
            "SELECT count(*) FROM boot_profile WHERE is_default = 1",
            on: database,
            operation: .write
        )
        let nextSortOrder = try scalarInt64(
            "SELECT COALESCE(MAX(sort_order), -1) + 1 FROM boot_profile",
            on: database,
            operation: .write
        )
        guard nextSortOrder >= 0, nextSortOrder < 10_000 else {
            throw ServiceError.invalidConfiguration("The boot profile order exceeds its supported bound.")
        }
        try upsertProfile(
            PXECore.BootProfile(
                name: name,
                imageID: image.id,
                isDefault: defaultCount == 0,
                sortOrder: Int(nextSortOrder),
                allowedFirmware: firmware,
                kernelArguments: image.classification.kernelArguments ?? [],
                createdAt: image.importedAt,
                updatedAt: image.importedAt
            ),
            into: database
        )
    }

    /// Schema 2 -> 3 migration helper. Schema 3 profiles predate durable policy
    /// columns, so this insert must remain limited to the original table shape;
    /// schema 3 -> 4 backfills order, timeout, and revision immediately after.
    func ensureSchemaThreeInitialProfile(
        for image: ManagedBootImage,
        in database: OpaquePointer
    ) throws {
        guard image.state == .ready else { return }
        let firmware = Set(image.classification.supportedFirmware.compactMap { value -> PXECore.FirmwareMode? in
            switch value {
            case .bios: .legacyBIOS
            case .uefiX64, .secureBootX64: .uefiX64
            }
        }).sorted { $0.rawValue < $1.rawValue }
        guard !firmware.isEmpty else {
            throw ServiceError.invalidConfiguration("A ready image requires firmware evidence before profile creation.")
        }
        let existingCount = try boundScalarInt64(
            "SELECT count(*) FROM boot_profile WHERE canonical_image_id = ?",
            value: image.id.uuidString,
            database: database
        )
        guard existingCount == 0 else { return }
        let baseName = boundedUTF8Prefix(image.classification.displayName, maximumBytes: 100)
        let nameCount = try boundScalarInt64(
            "SELECT count(*) FROM boot_profile WHERE name = ? COLLATE NOCASE",
            value: baseName,
            database: database
        )
        let name = nameCount == 0 ? baseName : "\(baseName) \(image.id.uuidString.prefix(8))"
        let defaultCount = try scalarInt64(
            "SELECT count(*) FROM boot_profile WHERE is_default = 1",
            on: database,
            operation: .write
        )
        let profile = PXECore.BootProfile(
            name: name,
            imageID: image.id,
            isDefault: defaultCount == 0,
            allowedFirmware: firmware,
            kernelArguments: image.classification.kernelArguments ?? [],
            createdAt: image.importedAt,
            updatedAt: image.importedAt
        )
        try enforceInsertCapacity(table: "boot_profile", id: profile.id.uuidString, database: database)
        let sql = """
            INSERT INTO boot_profile(
                id, canonical_image_id, name, enabled, is_default, custom_script, created_at, updated_at
            ) VALUES(?, ?, ?, ?, ?, ?, ?, ?)
            """
        try withStatement(sql, database: database, context: "write a schema 3 boot profile", operation: .write) { statement in
            guard sqlite3_bind_text(statement, 1, profile.id.uuidString, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 2, profile.imageID.uuidString, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 3, profile.name, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_int(statement, 4, profile.isEnabled ? 1 : 0) == SQLITE_OK,
                  sqlite3_bind_int(statement, 5, profile.isDefault ? 1 : 0) == SQLITE_OK,
                  bind(profile.customScript, at: 6, to: statement) == SQLITE_OK,
                  sqlite3_bind_double(statement, 7, profile.createdAt.timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_bind_double(statement, 8, profile.updatedAt.timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "write a schema 3 boot profile", operation: .write)
            }
        }
        try replaceProfileFirmware(profile.allowedFirmware, profileID: profile.id, database: database)
        try replaceProfileArguments(profile.kernelArguments, profileID: profile.id, database: database)
    }

    private func removeProfile(
        _ deletion: PXECore.BootProfileDeletion,
        from database: OpaquePointer
    ) throws {
        guard let revision = try profileRevision(deletion.id, database: database) else {
            throw ServiceError.invalidConfiguration("The selected boot profile no longer exists.")
        }
        guard revision == deletion.expectedRevision else {
            throw ServiceError.invalidConfiguration(
                "The boot profile changed before it was removed. Refresh and try again."
            )
        }
        try deleteID(deletion.id.uuidString, from: "boot_profile", database: database)
        try normalizeProfileOrder(in: database)
        try normalizeProfileDefault(in: database)
    }

    private func reorderProfiles(
        _ order: PXECore.BootProfileOrder,
        in database: OpaquePointer
    ) throws {
        let storedCount = try scalarInt64(
            "SELECT count(*) FROM boot_profile",
            on: database,
            operation: .write
        )
        guard storedCount == Int64(order.entries.count) else {
            throw ServiceError.invalidConfiguration(
                "The boot profile list changed before it was reordered. Refresh and try again."
            )
        }
        for entry in order.entries {
            guard let storedRevision = try profileRevision(entry.id, database: database),
                  storedRevision == entry.expectedRevision else {
                throw ServiceError.invalidConfiguration(
                    "A boot profile changed before the order was committed. Refresh and try again."
                )
            }
            guard storedRevision < Self.maximumProfileRevision else {
                throw ServiceError.invalidConfiguration("A boot profile revision cannot advance further.")
            }
        }
        let sql = """
            UPDATE boot_profile
            SET sort_order = ?, updated_at = ?,
                revision = CAST(CAST(revision AS INTEGER) + 1 AS TEXT)
            WHERE id = ?
            """
        let timestamp = Date().timeIntervalSince1970
        try withStatement(sql, database: database, context: "reorder boot profiles", operation: .write) { statement in
            for (sortOrder, entry) in order.entries.enumerated() {
                sqlite3_reset(statement)
                sqlite3_clear_bindings(statement)
                guard sqlite3_bind_int64(statement, 1, Int64(sortOrder)) == SQLITE_OK,
                      sqlite3_bind_double(statement, 2, timestamp) == SQLITE_OK,
                      sqlite3_bind_text(statement, 3, entry.id.uuidString, -1, sqliteTransient) == SQLITE_OK,
                      sqlite3_step(statement) == SQLITE_DONE,
                      sqlite3_changes(database) == 1 else {
                    throw currentSQLiteError(database, context: "reorder boot profiles", operation: .write)
                }
            }
        }
    }

    private func normalizeProfileOrder(in database: OpaquePointer) throws {
        let profiles = try profilesInOrder(database: database)
        let timestamp = Date().timeIntervalSince1970
        let sql = """
            UPDATE boot_profile
            SET sort_order = ?, updated_at = MAX(updated_at, ?),
                revision = CAST(CAST(revision AS INTEGER) + 1 AS TEXT)
            WHERE id = ? AND sort_order <> ?
            """
        try withStatement(sql, database: database, context: "normalize boot profile order", operation: .write) { statement in
            for (sortOrder, profile) in profiles.enumerated() {
                guard profile.sortOrder == sortOrder || profile.revision < Self.maximumProfileRevision else {
                    throw ServiceError.invalidConfiguration("A boot profile revision cannot advance further.")
                }
                sqlite3_reset(statement)
                sqlite3_clear_bindings(statement)
                guard sqlite3_bind_int64(statement, 1, Int64(sortOrder)) == SQLITE_OK,
                      sqlite3_bind_double(statement, 2, timestamp) == SQLITE_OK,
                      sqlite3_bind_text(statement, 3, profile.id.uuidString, -1, sqliteTransient) == SQLITE_OK,
                      sqlite3_bind_int64(statement, 4, Int64(sortOrder)) == SQLITE_OK,
                      sqlite3_step(statement) == SQLITE_DONE,
                      sqlite3_changes(database) <= 1 else {
                    throw currentSQLiteError(database, context: "normalize boot profile order", operation: .write)
                }
            }
        }
    }

    private func normalizeProfileDefault(in database: OpaquePointer) throws {
        let enabledCount = try scalarInt64(
            "SELECT count(*) FROM boot_profile WHERE enabled = 1",
            on: database,
            operation: .write
        )
        if enabledCount == 0 {
            if let currentDefaultID = try defaultProfileID(excluding: nil, database: database) {
                guard let revision = try profileRevision(currentDefaultID, database: database),
                      revision < Self.maximumProfileRevision else {
                    throw ServiceError.invalidConfiguration("The default profile revision cannot advance further.")
                }
                try withStatement(
                    """
                    UPDATE boot_profile
                    SET is_default = 0, updated_at = MAX(updated_at, ?),
                        revision = CAST(CAST(revision AS INTEGER) + 1 AS TEXT)
                    WHERE id = ?
                    """,
                    database: database,
                    context: "clear the disabled default boot profile",
                    operation: .write
                ) { statement in
                    guard sqlite3_bind_double(statement, 1, Date().timeIntervalSince1970) == SQLITE_OK,
                          sqlite3_bind_text(statement, 2, currentDefaultID.uuidString, -1, sqliteTransient) == SQLITE_OK,
                          sqlite3_step(statement) == SQLITE_DONE,
                          sqlite3_changes(database) == 1 else {
                        throw currentSQLiteError(database, context: "clear the disabled default boot profile", operation: .write)
                    }
                }
            }
            return
        }
        let defaultCount = try scalarInt64(
            "SELECT count(*) FROM boot_profile WHERE enabled = 1 AND is_default = 1",
            on: database,
            operation: .write
        )
        guard defaultCount <= 1 else {
            throw ServiceError.catalogCorrupt("The boot profile catalog contains multiple defaults.")
        }
        guard defaultCount == 0 else { return }
        guard let replacementID = try firstEnabledProfileID(database: database),
              let replacementRevision = try profileRevision(replacementID, database: database),
              replacementRevision < Self.maximumProfileRevision else {
            throw ServiceError.invalidConfiguration("The replacement default profile revision cannot advance further.")
        }
        let sql = """
            UPDATE boot_profile
            SET is_default = 1,
                updated_at = MAX(updated_at, ?),
                revision = CAST(CAST(revision AS INTEGER) + 1 AS TEXT)
            WHERE id = ?
            """
        try withStatement(sql, database: database, context: "select the default boot profile", operation: .write) { statement in
            guard sqlite3_bind_double(statement, 1, Date().timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_bind_text(statement, 2, replacementID.uuidString, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE,
                  sqlite3_changes(database) == 1 else {
                throw currentSQLiteError(database, context: "select the default boot profile", operation: .write)
            }
        }
    }

    private func profilesInOrder(
        database: OpaquePointer
    ) throws -> [(id: UUID, sortOrder: Int, revision: UInt64)] {
        var result: [(id: UUID, sortOrder: Int, revision: UInt64)] = []
        try withStatement(
            "SELECT id, sort_order, revision FROM boot_profile ORDER BY sort_order, name COLLATE NOCASE, id",
            database: database,
            context: "read boot profile order",
            operation: .read
        ) { statement in
            try readRows(from: statement, database: database, context: "read boot profile order") {
                guard let id = requiredUUID(at: 0, from: statement),
                      let revisionText = text(at: 2, from: statement),
                      let revision = UInt64(revisionText),
                      (1...Self.maximumProfileRevision).contains(revision),
                      String(revision) == revisionText else {
                    throw corrupt("A boot profile order row is invalid.")
                }
                result.append((id, Int(sqlite3_column_int64(statement, 1)), revision))
            }
        }
        return result
    }

    private func defaultProfileID(
        excluding excludedID: UUID?,
        database: OpaquePointer
    ) throws -> UUID? {
        let sql = excludedID == nil
            ? "SELECT id FROM boot_profile WHERE is_default = 1 LIMIT 1"
            : "SELECT id FROM boot_profile WHERE is_default = 1 AND id <> ? LIMIT 1"
        var result: UUID?
        try withStatement(sql, database: database, context: "read the default boot profile", operation: .read) { statement in
            if let excludedID {
                guard sqlite3_bind_text(statement, 1, excludedID.uuidString, -1, sqliteTransient) == SQLITE_OK else {
                    throw currentSQLiteError(database, context: "bind the excluded default boot profile", operation: .read)
                }
            }
            let status = sqlite3_step(statement)
            if status == SQLITE_DONE { return }
            guard status == SQLITE_ROW,
                  let id = requiredUUID(at: 0, from: statement),
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw corrupt("The default boot profile identifier is invalid.")
            }
            result = id
        }
        return result
    }

    private func firstEnabledProfileID(database: OpaquePointer) throws -> UUID? {
        var result: UUID?
        try withStatement(
            "SELECT id FROM boot_profile WHERE enabled = 1 ORDER BY sort_order, name COLLATE NOCASE, id LIMIT 1",
            database: database,
            context: "read the first enabled boot profile",
            operation: .read
        ) { statement in
            let status = sqlite3_step(statement)
            if status == SQLITE_DONE { return }
            guard status == SQLITE_ROW,
                  let id = requiredUUID(at: 0, from: statement),
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw corrupt("The first enabled boot profile identifier is invalid.")
            }
            result = id
        }
        return result
    }

    private func profileRevision(_ id: UUID, database: OpaquePointer) throws -> UInt64? {
        var result: UInt64?
        try withBoundStatement(
            "SELECT revision FROM boot_profile WHERE id = ?",
            value: id.uuidString,
            database: database,
            context: "read boot profile revision"
        ) { statement in
            let status = sqlite3_step(statement)
            if status == SQLITE_DONE { return }
            guard status == SQLITE_ROW,
                  let revisionText = text(at: 0, from: statement),
                  let revision = UInt64(revisionText),
                  (1...Self.maximumProfileRevision).contains(revision),
                  String(revision) == revisionText,
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw corrupt("A boot profile revision is invalid.")
            }
            result = revision
        }
        return result
    }

    private func boundedUTF8Prefix(_ value: String, maximumBytes: Int) -> String {
        var result = ""
        result.reserveCapacity(min(value.count, maximumBytes))
        for character in value {
            let candidate = result + String(character)
            guard candidate.utf8.count <= maximumBytes else { break }
            result = candidate
        }
        return result.isEmpty ? "Boot profile" : result
    }

    private func replaceProfileFirmware(
        _ firmware: [PXECore.FirmwareMode],
        profileID: UUID,
        database: OpaquePointer
    ) throws {
        try deleteChildren(table: "boot_profile_firmware", parentColumn: "profile_id", parentID: profileID.uuidString, database: database)
        let sql = "INSERT INTO boot_profile_firmware(profile_id, firmware) VALUES(?, ?)"
        try withStatement(sql, database: database, context: "write profile firmware", operation: .write) { statement in
            for mode in firmware {
                sqlite3_reset(statement)
                sqlite3_clear_bindings(statement)
                guard sqlite3_bind_text(statement, 1, profileID.uuidString, -1, sqliteTransient) == SQLITE_OK,
                      sqlite3_bind_text(statement, 2, mode.rawValue, -1, sqliteTransient) == SQLITE_OK,
                      sqlite3_step(statement) == SQLITE_DONE else {
                    throw currentSQLiteError(database, context: "write profile firmware", operation: .write)
                }
            }
        }
    }

    private func replaceProfileArguments(
        _ arguments: [String],
        profileID: UUID,
        database: OpaquePointer
    ) throws {
        try deleteChildren(table: "boot_profile_kernel_argument", parentColumn: "profile_id", parentID: profileID.uuidString, database: database)
        let sql = "INSERT INTO boot_profile_kernel_argument(profile_id, ordinal, argument) VALUES(?, ?, ?)"
        try withStatement(sql, database: database, context: "write profile arguments", operation: .write) { statement in
            for (ordinal, argument) in arguments.enumerated() {
                sqlite3_reset(statement)
                sqlite3_clear_bindings(statement)
                guard sqlite3_bind_text(statement, 1, profileID.uuidString, -1, sqliteTransient) == SQLITE_OK,
                      sqlite3_bind_int64(statement, 2, Int64(ordinal)) == SQLITE_OK,
                      sqlite3_bind_text(statement, 3, argument, -1, sqliteTransient) == SQLITE_OK,
                      sqlite3_step(statement) == SQLITE_DONE else {
                    throw currentSQLiteError(database, context: "write profile arguments", operation: .write)
                }
            }
        }
    }

    private func upsertSession(_ session: PXECore.ClientSession, into database: OpaquePointer) throws {
        try requireOptionalRecord(session.imageID?.uuidString, table: "canonical_image", field: "session image", database: database)
        try requireOptionalRecord(session.profileID?.uuidString, table: "boot_profile", field: "session profile", database: database)
        if let profileID = session.profileID {
            guard let imageID = session.imageID else {
                throw ServiceError.invalidConfiguration("A session with a boot profile must identify its image.")
            }
            let profileImage = try recordText(
                "SELECT canonical_image_id FROM boot_profile WHERE id = ?",
                value: profileID.uuidString,
                database: database,
                field: "session profile image"
            )
            guard profileImage == imageID.uuidString else {
                throw ServiceError.invalidConfiguration("The session profile does not belong to the selected image.")
            }
        }
        try ensureSessionInsertCapacity(id: session.id.uuidString, database: database)
        let failureInsightJSON = session.failureInsight.flatMap { verdict -> String? in
            guard let data = try? JSONEncoder().encode(verdict) else { return nil }
            return String(decoding: data, as: UTF8.self)
        }
        let deploymentRunJSON = try session.deploymentRun.map {
            String(decoding: try JSONEncoder().encode($0), as: UTF8.self)
        }
        let sql = """
            INSERT INTO client_session(
                id, mac_address, ip_address, host_name, architecture, firmware, vendor,
                started_at, ended_at, stage, canonical_image_id, profile_id,
                bytes_transferred, error_description, failure_insight, deployment_run_identity
            ) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                mac_address = excluded.mac_address, ip_address = excluded.ip_address,
                host_name = excluded.host_name, architecture = excluded.architecture,
                firmware = excluded.firmware, vendor = excluded.vendor,
                started_at = excluded.started_at, ended_at = excluded.ended_at,
                stage = excluded.stage, canonical_image_id = excluded.canonical_image_id,
                profile_id = excluded.profile_id, bytes_transferred = excluded.bytes_transferred,
                error_description = excluded.error_description,
                failure_insight = excluded.failure_insight,
                deployment_run_identity = excluded.deployment_run_identity
            """
        try withStatement(sql, database: database, context: "write a client session", operation: .write) { statement in
            guard sqlite3_bind_text(statement, 1, session.id.uuidString, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 2, session.client.macAddress.rawValue, -1, sqliteTransient) == SQLITE_OK,
                  bind(session.client.ipAddress?.rawValue, at: 3, to: statement) == SQLITE_OK,
                  bind(session.client.hostName, at: 4, to: statement) == SQLITE_OK,
                  sqlite3_bind_text(statement, 5, session.client.architecture.rawValue, -1, sqliteTransient) == SQLITE_OK,
                  bind(session.client.firmware?.rawValue, at: 6, to: statement) == SQLITE_OK,
                  bind(session.client.vendor, at: 7, to: statement) == SQLITE_OK,
                  sqlite3_bind_double(statement, 8, session.startedAt.timeIntervalSince1970) == SQLITE_OK,
                  bind(session.endedAt, at: 9, to: statement) == SQLITE_OK,
                  sqlite3_bind_text(statement, 10, session.stage.rawValue, -1, sqliteTransient) == SQLITE_OK,
                  bind(session.imageID?.uuidString, at: 11, to: statement) == SQLITE_OK,
                  bind(session.profileID?.uuidString, at: 12, to: statement) == SQLITE_OK,
                  sqlite3_bind_int64(statement, 13, session.bytesTransferred) == SQLITE_OK,
                  bind(session.errorDescription, at: 14, to: statement) == SQLITE_OK,
                  bind(failureInsightJSON, at: 15, to: statement) == SQLITE_OK,
                  bind(deploymentRunJSON, at: 16, to: statement) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "write a client session", operation: .write)
            }
        }
        try deleteChildren(table: "client_session_event", parentColumn: "session_id", parentID: session.id.uuidString, database: database)
        let eventSQL = """
            INSERT INTO client_session_event(id, session_id, sequence, timestamp, stage, message)
            VALUES(?, ?, ?, ?, ?, ?)
            """
        try withStatement(eventSQL, database: database, context: "write client session events", operation: .write) { statement in
            for event in session.events.sorted(by: { $0.sequence < $1.sequence }) {
                sqlite3_reset(statement)
                sqlite3_clear_bindings(statement)
                guard sqlite3_bind_text(statement, 1, event.id.uuidString, -1, sqliteTransient) == SQLITE_OK,
                      sqlite3_bind_text(statement, 2, session.id.uuidString, -1, sqliteTransient) == SQLITE_OK,
                      sqlite3_bind_text(statement, 3, String(event.sequence), -1, sqliteTransient) == SQLITE_OK,
                      sqlite3_bind_double(statement, 4, event.timestamp.timeIntervalSince1970) == SQLITE_OK,
                      sqlite3_bind_text(statement, 5, event.stage.rawValue, -1, sqliteTransient) == SQLITE_OK,
                      sqlite3_bind_text(statement, 6, event.message, -1, sqliteTransient) == SQLITE_OK,
                      sqlite3_step(statement) == SQLITE_DONE else {
                    throw currentSQLiteError(database, context: "write client session events", operation: .write)
                }
            }
        }
    }
}

extension CatalogStore {
    private func upsertProvider(_ provider: PXECore.CatalogProvider, into database: OpaquePointer) throws {
        try enforceInsertCapacity(table: "media_provider", id: provider.id, database: database)
        let sql = """
            INSERT INTO media_provider(
                id, name, kind, manifest_url, manifest_sha256, trust_state, enabled, created_at, updated_at
            ) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                name = excluded.name, kind = excluded.kind,
                manifest_url = excluded.manifest_url, manifest_sha256 = excluded.manifest_sha256,
                trust_state = excluded.trust_state, enabled = excluded.enabled,
                updated_at = excluded.updated_at
            """
        try withStatement(sql, database: database, context: "write a media provider", operation: .write) { statement in
            guard sqlite3_bind_text(statement, 1, provider.id, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 2, provider.name, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 3, provider.kind.rawValue, -1, sqliteTransient) == SQLITE_OK,
                  bind(provider.manifestURL?.absoluteString, at: 4, to: statement) == SQLITE_OK,
                  bind(provider.manifestSHA256, at: 5, to: statement) == SQLITE_OK,
                  sqlite3_bind_text(statement, 6, provider.trustState.rawValue, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_int(statement, 7, provider.isEnabled ? 1 : 0) == SQLITE_OK,
                  sqlite3_bind_double(statement, 8, provider.createdAt.timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_bind_double(statement, 9, provider.updatedAt.timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "write a media provider", operation: .write)
            }
        }
    }

    private func removeProvider(_ id: String, from database: OpaquePointer) throws {
        try withStatement(
            "UPDATE boot_recipe SET provider_id = NULL, updated_at = MAX(updated_at, ?) WHERE provider_id = ?",
            database: database,
            context: "detach provider recipes",
            operation: .write
        ) { statement in
            guard sqlite3_bind_double(statement, 1, Date().timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_bind_text(statement, 2, id, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "detach provider recipes", operation: .write)
            }
        }
        try deleteID(id, from: "media_provider", database: database)
    }

    private func upsertRecipe(_ recipe: PXECore.CatalogRecipe, into database: OpaquePointer) throws {
        try requireOptionalRecord(recipe.providerID, table: "media_provider", field: "recipe provider", database: database)
        try enforceInsertCapacity(table: "boot_recipe", id: recipe.id, database: database)
        let sql = """
            INSERT INTO boot_recipe(
                id, version, display_name, provider_id, os_family, release_constraint,
                architecture, strategy, secure_boot_policy, provenance_url,
                manifest_sha256, trust_state, enabled, installed_at, updated_at
            ) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                version = excluded.version, display_name = excluded.display_name,
                provider_id = excluded.provider_id, os_family = excluded.os_family,
                release_constraint = excluded.release_constraint,
                architecture = excluded.architecture, strategy = excluded.strategy,
                secure_boot_policy = excluded.secure_boot_policy,
                provenance_url = excluded.provenance_url,
                manifest_sha256 = excluded.manifest_sha256,
                trust_state = excluded.trust_state, enabled = excluded.enabled,
                updated_at = excluded.updated_at
            """
        try withStatement(sql, database: database, context: "write a boot recipe", operation: .write) { statement in
            guard sqlite3_bind_text(statement, 1, recipe.id, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 2, recipe.version, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 3, recipe.displayName, -1, sqliteTransient) == SQLITE_OK,
                  bind(recipe.providerID, at: 4, to: statement) == SQLITE_OK,
                  sqlite3_bind_text(statement, 5, recipe.family.rawValue, -1, sqliteTransient) == SQLITE_OK,
                  bind(recipe.releaseConstraint, at: 6, to: statement) == SQLITE_OK,
                  sqlite3_bind_text(statement, 7, recipe.architecture.rawValue, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 8, recipe.strategy.rawValue, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 9, recipe.secureBootPolicy.rawValue, -1, sqliteTransient) == SQLITE_OK,
                  bind(recipe.provenanceURL?.absoluteString, at: 10, to: statement) == SQLITE_OK,
                  sqlite3_bind_text(statement, 11, recipe.manifestSHA256, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 12, recipe.trustState.rawValue, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_int(statement, 13, recipe.isEnabled ? 1 : 0) == SQLITE_OK,
                  sqlite3_bind_double(statement, 14, recipe.installedAt.timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_bind_double(statement, 15, recipe.updatedAt.timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "write a boot recipe", operation: .write)
            }
        }
    }

    private func upsertEvidence(_ evidence: PXECore.CompatibilityEvidence, into database: OpaquePointer) throws {
        guard evidence.imageID != nil || evidence.recipeID != nil || evidence.providerID != nil else {
            throw ServiceError.invalidConfiguration(
                "Compatibility evidence must identify an image, recipe, or provider when written."
            )
        }
        try requireOptionalRecord(evidence.imageID?.uuidString, table: "canonical_image", field: "evidence image", database: database)
        try requireOptionalRecord(evidence.recipeID, table: "boot_recipe", field: "evidence recipe", database: database)
        try requireOptionalRecord(evidence.providerID, table: "media_provider", field: "evidence provider", database: database)
        try enforceInsertCapacity(table: "compatibility_evidence", id: evidence.id.uuidString, database: database)
        let sql = """
            INSERT INTO compatibility_evidence(
                id, canonical_image_id, recipe_id, provider_id, kind, state,
                artifact_path, artifact_sha256, captured_at, expires_at, notes
            ) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                canonical_image_id = excluded.canonical_image_id,
                recipe_id = excluded.recipe_id, provider_id = excluded.provider_id,
                kind = excluded.kind, state = excluded.state,
                artifact_path = excluded.artifact_path, artifact_sha256 = excluded.artifact_sha256,
                captured_at = excluded.captured_at, expires_at = excluded.expires_at,
                notes = excluded.notes
            """
        try withStatement(sql, database: database, context: "write compatibility evidence", operation: .write) { statement in
            guard sqlite3_bind_text(statement, 1, evidence.id.uuidString, -1, sqliteTransient) == SQLITE_OK,
                  bind(evidence.imageID?.uuidString, at: 2, to: statement) == SQLITE_OK,
                  bind(evidence.recipeID, at: 3, to: statement) == SQLITE_OK,
                  bind(evidence.providerID, at: 4, to: statement) == SQLITE_OK,
                  sqlite3_bind_text(statement, 5, evidence.kind.rawValue, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 6, evidence.state.rawValue, -1, sqliteTransient) == SQLITE_OK,
                  bind(evidence.artifactRelativePath, at: 7, to: statement) == SQLITE_OK,
                  bind(evidence.artifactSHA256, at: 8, to: statement) == SQLITE_OK,
                  sqlite3_bind_double(statement, 9, evidence.capturedAt.timeIntervalSince1970) == SQLITE_OK,
                  bind(evidence.expiresAt, at: 10, to: statement) == SQLITE_OK,
                  bind(evidence.notes, at: 11, to: statement) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "write compatibility evidence", operation: .write)
            }
        }
    }

    private func upsertCategory(_ category: PXECore.ImageCategory, into database: OpaquePointer) throws {
        try requireOptionalRecord(category.parentID?.uuidString, table: "image_category", field: "parent category", database: database)
        try rejectCategoryCycle(category, database: database)
        try enforceInsertCapacity(table: "image_category", id: category.id.uuidString, database: database)
        let sql = """
            INSERT INTO image_category(id, parent_id, name, sort_order, created_at, updated_at)
            VALUES(?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                parent_id = excluded.parent_id, name = excluded.name,
                sort_order = excluded.sort_order, updated_at = excluded.updated_at
            """
        try withStatement(sql, database: database, context: "write an image category", operation: .write) { statement in
            guard sqlite3_bind_text(statement, 1, category.id.uuidString, -1, sqliteTransient) == SQLITE_OK,
                  bind(category.parentID?.uuidString, at: 2, to: statement) == SQLITE_OK,
                  sqlite3_bind_text(statement, 3, category.name, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_int64(statement, 4, Int64(category.sortOrder)) == SQLITE_OK,
                  sqlite3_bind_double(statement, 5, category.createdAt.timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_bind_double(statement, 6, category.updatedAt.timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "write an image category", operation: .write)
            }
        }
    }

    private func removeCategory(_ id: UUID, from database: OpaquePointer) throws {
        let conflictSQL = """
            SELECT count(*)
            FROM image_category AS child
            JOIN image_category AS root
              ON root.parent_id IS NULL AND root.name = child.name COLLATE NOCASE
            WHERE child.parent_id = ?
            """
        let conflictCount = try boundScalarInt64(conflictSQL, value: id.uuidString, database: database)
        guard conflictCount == 0 else {
            throw ServiceError.invalidConfiguration(
                "Removing this category would create duplicate root category names."
            )
        }
        try deleteID(id.uuidString, from: "image_category", database: database)
    }

    private func upsertTag(_ tag: PXECore.ImageTag, into database: OpaquePointer) throws {
        try enforceInsertCapacity(table: "image_tag", id: tag.id.uuidString, database: database)
        let sql = """
            INSERT INTO image_tag(id, name, created_at, updated_at) VALUES(?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET name = excluded.name, updated_at = excluded.updated_at
            """
        try withStatement(sql, database: database, context: "write an image tag", operation: .write) { statement in
            guard sqlite3_bind_text(statement, 1, tag.id.uuidString, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 2, tag.name, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_double(statement, 3, tag.createdAt.timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_bind_double(statement, 4, tag.updatedAt.timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "write an image tag", operation: .write)
            }
        }
    }

    private func replaceMemberships(
        imageID: UUID,
        relatedIDs: [UUID],
        table: String,
        relatedTable: String,
        relatedColumn: String,
        database: OpaquePointer
    ) throws {
        try requireRecord(imageID.uuidString, table: "canonical_image", field: "membership image", database: database)
        for id in relatedIDs {
            try requireRecord(id.uuidString, table: relatedTable, field: "membership record", database: database)
        }
        try deleteChildren(table: table, parentColumn: "canonical_image_id", parentID: imageID.uuidString, database: database)
        let sql = "INSERT INTO \(table)(canonical_image_id, \(relatedColumn), created_at) VALUES(?, ?, ?)"
        try withStatement(sql, database: database, context: "write image memberships", operation: .write) { statement in
            let createdAt = Date().timeIntervalSince1970
            for id in relatedIDs {
                sqlite3_reset(statement)
                sqlite3_clear_bindings(statement)
                guard sqlite3_bind_text(statement, 1, imageID.uuidString, -1, sqliteTransient) == SQLITE_OK,
                      sqlite3_bind_text(statement, 2, id.uuidString, -1, sqliteTransient) == SQLITE_OK,
                      sqlite3_bind_double(statement, 3, createdAt) == SQLITE_OK,
                      sqlite3_step(statement) == SQLITE_DONE else {
                    throw currentSQLiteError(database, context: "write image memberships", operation: .write)
                }
            }
        }
    }

    private func upsertWindowsDriverSource(
        _ record: PXECore.WindowsDriverSourceRecord,
        into database: OpaquePointer
    ) throws {
        try record.validateForPersistence()
        try enforceInsertCapacity(table: "windows_driver_source", id: record.id.uuidString, database: database)
        let currentRevision = try boundScalarInt64(
            "SELECT COALESCE((SELECT revision FROM windows_driver_source WHERE id = ?), 0)",
            value: record.id.uuidString,
            database: database
        )
        if currentRevision > 0 {
            guard UInt64(currentRevision) == record.revision else {
                throw ServiceError.invalidConfiguration(
                    "The Windows driver source changed before this edit was committed. Refresh and try again."
                )
            }
            guard currentRevision < Int64.max else {
                throw ServiceError.invalidConfiguration("The Windows driver source revision cannot advance further.")
            }
        } else {
            guard record.revision == 1 else {
                throw ServiceError.invalidConfiguration("A new Windows driver source must begin at revision 1.")
            }
        }
        let storedRevision = currentRevision > 0 ? currentRevision + 1 : 1
        let sql = """
            INSERT INTO windows_driver_source(
                id, source_kind, source_name, display_hint, source_sha256, source_byte_count,
                disposition, inf_record_count, executable_record_count, architecture_count,
                hardware_id_count, inspected_at, created_at, updated_at, revision
            ) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                source_kind = excluded.source_kind, source_name = excluded.source_name,
                display_hint = excluded.display_hint, source_sha256 = excluded.source_sha256,
                source_byte_count = excluded.source_byte_count, disposition = excluded.disposition,
                inf_record_count = excluded.inf_record_count,
                executable_record_count = excluded.executable_record_count,
                architecture_count = excluded.architecture_count,
                hardware_id_count = excluded.hardware_id_count,
                inspected_at = excluded.inspected_at, updated_at = excluded.updated_at,
                revision = excluded.revision
            """
        try withStatement(sql, database: database, context: "write a Windows driver source", operation: .write) { statement in
            guard sqlite3_bind_text(statement, 1, record.id.uuidString, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 2, record.sourceKind.rawValue, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 3, record.sourceName, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 4, record.displayHint, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_text(statement, 5, record.sourceSHA256, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_int64(statement, 6, record.sourceByteCount) == SQLITE_OK,
                  sqlite3_bind_text(statement, 7, record.disposition.rawValue, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_int(statement, 8, Int32(record.infRecordCount)) == SQLITE_OK,
                  sqlite3_bind_int(statement, 9, Int32(record.executableRecordCount)) == SQLITE_OK,
                  sqlite3_bind_int(statement, 10, Int32(record.architectureCount)) == SQLITE_OK,
                  sqlite3_bind_int(statement, 11, Int32(record.hardwareIDCount)) == SQLITE_OK,
                  sqlite3_bind_double(statement, 12, record.inspectedAt.timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_bind_double(statement, 13, record.createdAt.timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_bind_double(statement, 14, record.updatedAt.timeIntervalSince1970) == SQLITE_OK,
                  sqlite3_bind_int64(statement, 15, storedRevision) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "write a Windows driver source", operation: .write)
            }
        }
    }

    private func removeWindowsDriverSource(
        _ deletion: PXECore.WindowsDriverSourceDeletion,
        from database: OpaquePointer
    ) throws {
        try deletion.validateForPersistence()
        let currentRevision = try boundScalarInt64(
            "SELECT COALESCE((SELECT revision FROM windows_driver_source WHERE id = ?), 0)",
            value: deletion.id.uuidString,
            database: database
        )
        guard currentRevision > 0 else {
            throw ServiceError.invalidConfiguration("The Windows driver source no longer exists.")
        }
        guard UInt64(currentRevision) == deletion.expectedRevision else {
            throw ServiceError.invalidConfiguration("The Windows driver source changed before removal. Refresh and try again.")
        }
        // Check inside the same catalog transaction as deletion. A stale UI
        // listing must never orphan a saved profile, including disabled drafts.
        let linkedProfiles = try readProfiles(from: database).filter {
            $0.customization?.driverSourceID == deletion.id
                || $0.customization?.windowsDriverPayload?.sourceID == deletion.id
        }
        guard linkedProfiles.isEmpty else {
            throw ServiceError.invalidConfiguration(
                "This driver source is still linked to a boot profile. Remove its driver selection or reference from the profile before removing the inventory entry."
            )
        }
        try deleteID(deletion.id.uuidString, from: "windows_driver_source", database: database)
    }
}

extension CatalogStore {
    private func readCatalogMetadataSnapshot(
        from database: OpaquePointer
    ) throws -> PXECore.CatalogMetadataSnapshot {
        try validateMetadataBounds(in: database, operation: .read)
        let snapshot = PXECore.CatalogMetadataSnapshot(
            operations: try readOperations(from: database),
            profiles: try readProfiles(from: database),
            sessions: try readSessions(from: database),
            recipes: try readRecipes(from: database),
            providers: try readProviders(from: database),
            evidence: try readEvidence(from: database),
            categories: try readCategories(from: database),
            tags: try readTags(from: database),
            categoryMemberships: try readCategoryMemberships(from: database),
            tagMemberships: try readTagMemberships(from: database),
            windowsDriverSources: try readWindowsDriverSources(from: database)
        )
        let providerIDs = Set(snapshot.providers.map(\.id))
        guard snapshot.recipes.allSatisfy({ $0.providerID.map(providerIDs.contains) ?? true }) else {
            throw corrupt("A boot recipe references a missing media provider.")
        }
        let profiles = Dictionary(uniqueKeysWithValues: snapshot.profiles.map { ($0.id, $0) })
        guard snapshot.sessions.allSatisfy({ session in
            guard let profileID = session.profileID else { return true }
            guard let profile = profiles[profileID], let imageID = session.imageID else { return false }
            return profile.imageID == imageID
        }) else {
            throw corrupt("A client session has inconsistent profile and image references.")
        }
        return snapshot
    }

    private func readOperations(
        from database: OpaquePointer,
        limit: Int? = nil,
        offset: Int = 0
    ) throws -> [PXECore.CatalogOperation] {
        let sql = """
            SELECT id, kind, phase, canonical_image_id, requested_at, updated_at,
                   completed_at, progress_completed, progress_total, message, failure_code, retryable
            FROM catalog_operation ORDER BY requested_at DESC, id
            """
        var result: [PXECore.CatalogOperation] = []
        try withPageStatement(sql, limit: limit, offset: offset, database: database, context: "read catalog operations") { statement in
            try readRows(from: statement, database: database, context: "read catalog operations") {
                result.append(try decodeOperation(from: statement))
            }
        }
        return result
    }

    private func readOperation(
        id: UUID,
        from database: OpaquePointer
    ) throws -> PXECore.CatalogOperation? {
        let sql = """
            SELECT id, kind, phase, canonical_image_id, requested_at, updated_at,
                   completed_at, progress_completed, progress_total, message, failure_code, retryable
            FROM catalog_operation WHERE id = ?
            """
        return try withBoundStatement(
            sql,
            value: id.uuidString,
            database: database,
            context: "read a catalog operation"
        ) { statement in
            switch sqlite3_step(statement) {
            case SQLITE_DONE:
                return nil
            case SQLITE_ROW:
                let record = try decodeOperation(from: statement)
                guard sqlite3_step(statement) == SQLITE_DONE else {
                    throw currentSQLiteError(database, context: "read a catalog operation", operation: .read)
                }
                return record
            default:
                throw currentSQLiteError(database, context: "read a catalog operation", operation: .read)
            }
        }
    }

    private func decodeOperation(from statement: OpaquePointer) throws -> PXECore.CatalogOperation {
        guard let id = requiredUUID(at: 0, from: statement),
              let kindText = text(at: 1, from: statement),
              let kind = PXECore.CatalogOperationKind(rawValue: kindText),
              let phaseText = text(at: 2, from: statement),
              let phase = PXECore.CatalogOperationPhase(rawValue: phaseText),
              let imageID = optionalUUID(at: 3, from: statement),
              let requestedAt = requiredDate(at: 4, from: statement),
              let updatedAt = requiredDate(at: 5, from: statement),
              let completedAt = optionalDate(at: 6, from: statement),
              let progressTotal = optionalInt64(at: 8, from: statement),
              let retryable = requiredBool(at: 11, from: statement) else {
            throw corrupt("A catalog operation row is invalid.")
        }
        let record = PXECore.CatalogOperation(
            id: id,
            kind: kind,
            phase: phase,
            imageID: imageID,
            requestedAt: requestedAt,
            updatedAt: updatedAt,
            completedAt: completedAt,
            progressCompleted: sqlite3_column_int64(statement, 7),
            progressTotal: progressTotal,
            message: text(at: 9, from: statement),
            failureCode: text(at: 10, from: statement),
            isRetryable: retryable
        )
        try validateDecoded(record)
        return record
    }

    private func readProfiles(
        from database: OpaquePointer,
        limit: Int? = nil,
        offset: Int = 0
    ) throws -> [PXECore.BootProfile] {
        let sql = """
            SELECT id, canonical_image_id, name, enabled, is_default, custom_script, customization_json, created_at, updated_at,
                   sort_order, timeout_seconds, revision, install_mode, automation_adapter,
                   automation_pack_id, automation_pack_version, automation_pack_manifest_sha256,
                   automation_bundle_path, automation_bundle_byte_count, automation_bundle_sha256, windows_smb_mode,
                   unattended_payload_json
            FROM boot_profile ORDER BY sort_order, name COLLATE NOCASE, id
            """
        var result: [PXECore.BootProfile] = []
        try withPageStatement(sql, limit: limit, offset: offset, database: database, context: "read boot profiles") { statement in
            try readRows(from: statement, database: database, context: "read boot profiles") {
                guard let id = requiredUUID(at: 0, from: statement),
                      let imageID = requiredUUID(at: 1, from: statement),
                      let name = text(at: 2, from: statement),
                      let enabled = requiredBool(at: 3, from: statement),
                      let isDefault = requiredBool(at: 4, from: statement),
                      let createdAt = requiredDate(at: 7, from: statement),
                      let updatedAt = requiredDate(at: 8, from: statement),
                      let revisionText = text(at: 11, from: statement),
                      let revision = UInt64(revisionText),
                      let installModeText = text(at: 12, from: statement),
                      let installMode = PXECore.BootInstallMode(rawValue: installModeText),
                      revision > 0,
                      String(revision) == revisionText else {
                    throw corrupt("A boot profile row is invalid.")
                }
                let automatedInstall: PXECore.AutomatedInstallConfigurationReference?
                switch installMode {
                case .manual:
                    guard (13...19).allSatisfy({ sqlite3_column_type(statement, Int32($0)) == SQLITE_NULL }) else {
                        throw corrupt("A manual boot profile contains automated-install metadata.")
                    }
                    automatedInstall = nil
                case .automated:
                    guard let adapterText = text(at: 13, from: statement),
                          let adapter = PXECore.AutomatedInstallAdapter(rawValue: adapterText),
                          let packID = text(at: 14, from: statement),
                          let packVersionText = text(at: 15, from: statement),
                          let packVersion = PXECore.SemanticVersion(packVersionText),
                          let packManifestSHA256 = text(at: 16, from: statement),
                          let bundlePathText = text(at: 17, from: statement),
                          let bundlePath = try? PXECore.ManagedRelativePath(bundlePathText),
                          let bundleByteCount = optionalInt64(at: 18, from: statement) ?? nil,
                          let bundleSHA256 = text(at: 19, from: statement) else {
                        throw corrupt("An automated boot profile has an invalid configuration reference.")
                    }
                    automatedInstall = PXECore.AutomatedInstallConfigurationReference(
                        adapter: adapter,
                        recipePack: PXECore.RecipePackVersionReference(
                            packID: packID,
                            version: packVersion
                        ),
                        recipePackManifestSHA256: packManifestSHA256,
                        bundleAsset: PXECore.RecipePackSupportAsset(
                            relativePath: bundlePath,
                            byteCount: bundleByteCount,
                            sha256: bundleSHA256
                        )
                    )
                }
                guard let windowsSMBModeText = text(at: 20, from: statement),
                      let windowsSMBMode = PXECore.WindowsSMBProfileMode(rawValue: windowsSMBModeText) else {
                    throw corrupt("A boot profile has an invalid Windows source-access policy.")
                }
                let customization: PXECore.BootInstallCustomizationProfile?
                if let customizationJSON = text(at: 6, from: statement) {
                    guard let data = customizationJSON.data(using: .utf8) else {
                        throw corrupt("A boot profile customization draft is not UTF-8.")
                    }
                    do {
                        customization = try JSONDecoder().decode(
                            PXECore.BootInstallCustomizationProfile.self,
                            from: data
                        )
                    } catch {
                        throw corrupt("A boot profile customization draft is invalid.")
                    }
                } else {
                    customization = nil
                }
                let unattendedPayload: PXECore.UnattendedInstallPayload?
                if let unattendedPayloadJSON = text(at: 21, from: statement) {
                    guard let data = unattendedPayloadJSON.data(using: .utf8) else {
                        throw corrupt("A boot profile setup payload is not UTF-8.")
                    }
                    do {
                        unattendedPayload = try JSONDecoder().decode(
                            PXECore.UnattendedInstallPayload.self,
                            from: data
                        )
                    } catch {
                        throw corrupt("A boot profile setup payload is invalid.")
                    }
                } else {
                    unattendedPayload = nil
                }
                let profile = PXECore.BootProfile(
                    id: id,
                    name: name,
                    imageID: imageID,
                    isEnabled: enabled,
                    isDefault: isDefault,
                    sortOrder: Int(sqlite3_column_int64(statement, 9)),
                    timeoutSeconds: Int(sqlite3_column_int64(statement, 10)),
                    allowedFirmware: try readProfileFirmware(profileID: id, database: database),
                    kernelArguments: try readProfileArguments(profileID: id, database: database),
                    customScript: text(at: 5, from: statement),
                    installMode: installMode,
                    windowsSMBMode: windowsSMBMode,
                    automatedInstall: automatedInstall,
                    unattendedPayload: unattendedPayload,
                    customization: customization,
                    revision: revision,
                    createdAt: createdAt,
                    updatedAt: updatedAt
                )
                try validateDecoded(profile)
                result.append(profile)
            }
        }
        return result
    }

    private func readProfileFirmware(profileID: UUID, database: OpaquePointer) throws -> [PXECore.FirmwareMode] {
        let sql = "SELECT firmware FROM boot_profile_firmware WHERE profile_id = ? ORDER BY firmware"
        var result: [PXECore.FirmwareMode] = []
        try withBoundStatement(sql, value: profileID.uuidString, database: database, context: "read profile firmware") { statement in
            try readRows(from: statement, database: database, context: "read profile firmware") {
                guard let value = text(at: 0, from: statement),
                      let mode = PXECore.FirmwareMode(rawValue: value) else {
                    throw corrupt("A boot profile firmware row is invalid.")
                }
                result.append(mode)
            }
        }
        return result
    }

    private func readProfileArguments(profileID: UUID, database: OpaquePointer) throws -> [String] {
        let sql = "SELECT ordinal, argument FROM boot_profile_kernel_argument WHERE profile_id = ? ORDER BY ordinal"
        var result: [String] = []
        try withBoundStatement(sql, value: profileID.uuidString, database: database, context: "read profile arguments") { statement in
            try readRows(from: statement, database: database, context: "read profile arguments") {
                guard sqlite3_column_int64(statement, 0) == Int64(result.count),
                      let argument = text(at: 1, from: statement) else {
                    throw corrupt("A boot profile argument row is invalid.")
                }
                result.append(argument)
            }
        }
        return result
    }

    private func readSessions(
        from database: OpaquePointer,
        includeEvents: Bool = true,
        limit: Int? = nil,
        offset: Int = 0
    ) throws -> [PXECore.ClientSession] {
        let sql = """
            SELECT id, mac_address, ip_address, host_name, architecture, firmware, vendor,
                   started_at, ended_at, stage, canonical_image_id, profile_id,
                   bytes_transferred, error_description, failure_insight, deployment_run_identity
            FROM client_session ORDER BY started_at DESC, id
            """
        var result: [PXECore.ClientSession] = []
        try withPageStatement(sql, limit: limit, offset: offset, database: database, context: "read client sessions") { statement in
            try readRows(from: statement, database: database, context: "read client sessions") {
                guard let id = requiredUUID(at: 0, from: statement),
                      let macText = text(at: 1, from: statement),
                      let architectureText = text(at: 4, from: statement),
                      let architecture = PXECore.MachineArchitecture(rawValue: architectureText),
                      let startedAt = requiredDate(at: 7, from: statement),
                      let endedAt = optionalDate(at: 8, from: statement),
                      let stageText = text(at: 9, from: statement),
                      let stage = PXECore.ClientSessionStage(rawValue: stageText),
                      let imageID = optionalUUID(at: 10, from: statement),
                      let profileID = optionalUUID(at: 11, from: statement) else {
                    throw corrupt("A client session row is invalid.")
                }
                let ipAddress: PXECore.IPv4Address?
                let firmware: PXECore.FirmwareMode?
                do {
                    ipAddress = try text(at: 2, from: statement).map(PXECore.IPv4Address.init(rawValue:))
                    if let firmwareText = text(at: 5, from: statement) {
                        guard let decoded = PXECore.FirmwareMode(rawValue: firmwareText) else {
                            throw corrupt("A client session firmware value is invalid.")
                        }
                        firmware = decoded
                    } else {
                        firmware = nil
                    }
                } catch let error as ServiceError {
                    throw error
                } catch {
                    throw corrupt("A client session network value is invalid.")
                }
                let macAddress: PXECore.MACAddress
                do { macAddress = try PXECore.MACAddress(rawValue: macText) }
                catch { throw corrupt("A client session MAC address is invalid.") }
                let failureInsight: PXECore.GemmaFailureVerdict?
                if let storedInsight = text(at: 14, from: statement) {
                    do {
                        failureInsight = try JSONDecoder().decode(
                            PXECore.GemmaFailureVerdict.self,
                            from: Data(storedInsight.utf8)
                        )
                    } catch {
                        throw corrupt("A client session failure insight is invalid.")
                    }
                } else {
                    failureInsight = nil
                }
                let deploymentRun: PXECore.DeploymentRunIdentity?
                if let storedIdentity = text(at: 15, from: statement) {
                    do {
                        deploymentRun = try JSONDecoder().decode(
                            PXECore.DeploymentRunIdentity.self,
                            from: Data(storedIdentity.utf8)
                        )
                    } catch {
                        throw corrupt("A client session deployment-run identity is invalid.")
                    }
                } else {
                    deploymentRun = nil
                }
                let session = PXECore.ClientSession(
                    id: id,
                    client: PXECore.ClientIdentity(
                        macAddress: macAddress,
                        ipAddress: ipAddress,
                        hostName: text(at: 3, from: statement),
                        architecture: architecture,
                        firmware: firmware,
                        vendor: text(at: 6, from: statement)
                    ),
                    startedAt: startedAt,
                    endedAt: endedAt,
                    stage: stage,
                    imageID: imageID,
                    profileID: profileID,
                    bytesTransferred: sqlite3_column_int64(statement, 12),
                    errorDescription: text(at: 13, from: statement),
                    events: includeEvents ? try readSessionEvents(sessionID: id, database: database) : [],
                    deploymentRun: deploymentRun,
                    failureInsight: failureInsight
                )
                try validateDecoded(session)
                result.append(session)
            }
        }
        return result
    }

    private func readSessionEvents(
        sessionID: UUID,
        database: OpaquePointer,
        limit: Int? = nil,
        offset: Int = 0
    ) throws -> [PXECore.ClientSessionEvent] {
        let sql = """
            SELECT id, sequence, timestamp, stage, message
            FROM client_session_event WHERE session_id = ?
            ORDER BY length(sequence), sequence
            """
        var result: [PXECore.ClientSessionEvent] = []
        try withBoundPageStatement(
            sql,
            value: sessionID.uuidString,
            limit: limit,
            offset: offset,
            database: database,
            context: "read session events"
        ) { statement in
            try readRows(from: statement, database: database, context: "read session events") {
                guard let id = requiredUUID(at: 0, from: statement),
                      let sequenceText = text(at: 1, from: statement),
                      let sequence = UInt64(sequenceText), String(sequence) == sequenceText,
                      let timestamp = requiredDate(at: 2, from: statement),
                      let stageText = text(at: 3, from: statement),
                      let stage = PXECore.ClientSessionStage(rawValue: stageText),
                      let message = text(at: 4, from: statement) else {
                    throw corrupt("A client session event row is invalid.")
                }
                result.append(.init(id: id, sequence: sequence, timestamp: timestamp, stage: stage, message: message))
            }
        }
        return result
    }
}

extension CatalogStore {
    private func readProviders(
        from database: OpaquePointer,
        limit: Int? = nil,
        offset: Int = 0
    ) throws -> [PXECore.CatalogProvider] {
        let sql = """
            SELECT id, name, kind, manifest_url, manifest_sha256, trust_state, enabled, created_at, updated_at
            FROM media_provider ORDER BY name COLLATE NOCASE, id
            """
        var result: [PXECore.CatalogProvider] = []
        try withPageStatement(sql, limit: limit, offset: offset, database: database, context: "read media providers") { statement in
            try readRows(from: statement, database: database, context: "read media providers") {
                guard let id = text(at: 0, from: statement),
                      let name = text(at: 1, from: statement),
                      let kindText = text(at: 2, from: statement),
                      let kind = PXECore.CatalogProviderKind(rawValue: kindText),
                      let manifestURL = optionalURL(at: 3, from: statement),
                      let trustText = text(at: 5, from: statement),
                      let trust = PXECore.CatalogTrustState(rawValue: trustText),
                      let enabled = requiredBool(at: 6, from: statement),
                      let createdAt = requiredDate(at: 7, from: statement),
                      let updatedAt = requiredDate(at: 8, from: statement) else {
                    throw corrupt("A media provider row is invalid.")
                }
                let provider = PXECore.CatalogProvider(
                    id: id,
                    name: name,
                    kind: kind,
                    manifestURL: manifestURL,
                    manifestSHA256: text(at: 4, from: statement),
                    trustState: trust,
                    isEnabled: enabled,
                    createdAt: createdAt,
                    updatedAt: updatedAt
                )
                try validateDecoded(provider)
                result.append(provider)
            }
        }
        return result
    }

    private func readRecipes(
        from database: OpaquePointer,
        limit: Int? = nil,
        offset: Int = 0
    ) throws -> [PXECore.CatalogRecipe] {
        let sql = """
            SELECT id, version, display_name, provider_id, os_family, release_constraint,
                   architecture, strategy, secure_boot_policy, provenance_url,
                   manifest_sha256, trust_state, enabled, installed_at, updated_at
            FROM boot_recipe ORDER BY display_name COLLATE NOCASE, id
            """
        var result: [PXECore.CatalogRecipe] = []
        try withPageStatement(sql, limit: limit, offset: offset, database: database, context: "read boot recipes") { statement in
            try readRows(from: statement, database: database, context: "read boot recipes") {
                guard let id = text(at: 0, from: statement),
                      let version = text(at: 1, from: statement),
                      let displayName = text(at: 2, from: statement),
                      let familyText = text(at: 4, from: statement),
                      let family = PXECore.OperatingSystemFamily(rawValue: familyText),
                      let architectureText = text(at: 6, from: statement),
                      let architecture = PXECore.MachineArchitecture(rawValue: architectureText),
                      let strategyText = text(at: 7, from: statement),
                      let strategy = PXECore.RecipeBootStrategy(rawValue: strategyText),
                      let policyText = text(at: 8, from: statement),
                      let policy = PXECore.SecureBootPolicy(rawValue: policyText),
                      let provenanceURL = optionalURL(at: 9, from: statement),
                      let manifestSHA256 = text(at: 10, from: statement),
                      let trustText = text(at: 11, from: statement),
                      let trust = PXECore.CatalogTrustState(rawValue: trustText),
                      let enabled = requiredBool(at: 12, from: statement),
                      let installedAt = requiredDate(at: 13, from: statement),
                      let updatedAt = requiredDate(at: 14, from: statement) else {
                    throw corrupt("A boot recipe row is invalid.")
                }
                let recipe = PXECore.CatalogRecipe(
                    id: id,
                    version: version,
                    displayName: displayName,
                    providerID: text(at: 3, from: statement),
                    family: family,
                    releaseConstraint: text(at: 5, from: statement),
                    architecture: architecture,
                    strategy: strategy,
                    secureBootPolicy: policy,
                    provenanceURL: provenanceURL,
                    manifestSHA256: manifestSHA256,
                    trustState: trust,
                    isEnabled: enabled,
                    installedAt: installedAt,
                    updatedAt: updatedAt
                )
                try validateDecoded(recipe)
                result.append(recipe)
            }
        }
        return result
    }

    private func readEvidence(
        from database: OpaquePointer,
        limit: Int? = nil,
        offset: Int = 0
    ) throws -> [PXECore.CompatibilityEvidence] {
        let sql = """
            SELECT id, canonical_image_id, recipe_id, provider_id, kind, state,
                   artifact_path, artifact_sha256, captured_at, expires_at, notes
            FROM compatibility_evidence ORDER BY captured_at DESC, id
            """
        var result: [PXECore.CompatibilityEvidence] = []
        try withPageStatement(sql, limit: limit, offset: offset, database: database, context: "read compatibility evidence") { statement in
            try readRows(from: statement, database: database, context: "read compatibility evidence") {
                guard let id = requiredUUID(at: 0, from: statement),
                      let imageID = optionalUUID(at: 1, from: statement),
                      let kindText = text(at: 4, from: statement),
                      let kind = PXECore.CompatibilityEvidenceKind(rawValue: kindText),
                      let stateText = text(at: 5, from: statement),
                      let state = PXECore.CompatibilityEvidenceState(rawValue: stateText),
                      let capturedAt = requiredDate(at: 8, from: statement),
                      let expiresAt = optionalDate(at: 9, from: statement) else {
                    throw corrupt("A compatibility evidence row is invalid.")
                }
                let evidence = PXECore.CompatibilityEvidence(
                    id: id,
                    imageID: imageID,
                    recipeID: text(at: 2, from: statement),
                    providerID: text(at: 3, from: statement),
                    kind: kind,
                    state: state,
                    artifactRelativePath: text(at: 6, from: statement),
                    artifactSHA256: text(at: 7, from: statement),
                    capturedAt: capturedAt,
                    expiresAt: expiresAt,
                    notes: text(at: 10, from: statement)
                )
                try validateDecoded(evidence)
                result.append(evidence)
            }
        }
        return result
    }

    private func readWindowsDriverSources(
        from database: OpaquePointer,
        limit: Int? = nil,
        offset: Int = 0
    ) throws -> [PXECore.WindowsDriverSourceRecord] {
        let sql = """
            SELECT id, source_kind, source_name, display_hint, source_sha256, source_byte_count,
                   disposition, inf_record_count, executable_record_count, architecture_count,
                   hardware_id_count, inspected_at, created_at, updated_at, revision
            FROM windows_driver_source ORDER BY updated_at DESC, id
            """
        var result: [PXECore.WindowsDriverSourceRecord] = []
        try withPageStatement(sql, limit: limit, offset: offset, database: database, context: "read Windows driver sources") { statement in
            try readRows(from: statement, database: database, context: "read Windows driver sources") {
                guard let id = requiredUUID(at: 0, from: statement),
                      let kindText = text(at: 1, from: statement),
                      let kind = PXECore.WindowsDriverSourceKind(rawValue: kindText),
                      let sourceName = text(at: 2, from: statement),
                      let displayHint = text(at: 3, from: statement),
                      let sourceSHA256 = text(at: 4, from: statement),
                      let dispositionText = text(at: 6, from: statement),
                      let disposition = PXECore.WindowsDriverSourceDisposition(rawValue: dispositionText),
                      let inspectedAt = requiredDate(at: 11, from: statement),
                      let createdAt = requiredDate(at: 12, from: statement),
                      let updatedAt = requiredDate(at: 13, from: statement),
                      sqlite3_column_int64(statement, 5) > 0,
                      sqlite3_column_int64(statement, 7) >= 0,
                      sqlite3_column_int64(statement, 8) >= 0,
                      sqlite3_column_int64(statement, 9) >= 0,
                      sqlite3_column_int64(statement, 10) >= 0,
                      sqlite3_column_int64(statement, 14) > 0 else {
                    throw corrupt("A Windows driver source row is invalid.")
                }
                let record = PXECore.WindowsDriverSourceRecord(
                    id: id,
                    sourceKind: kind,
                    sourceName: sourceName,
                    displayHint: displayHint,
                    sourceSHA256: sourceSHA256,
                    sourceByteCount: sqlite3_column_int64(statement, 5),
                    disposition: disposition,
                    infRecordCount: Int(sqlite3_column_int64(statement, 7)),
                    executableRecordCount: Int(sqlite3_column_int64(statement, 8)),
                    architectureCount: Int(sqlite3_column_int64(statement, 9)),
                    hardwareIDCount: Int(sqlite3_column_int64(statement, 10)),
                    inspectedAt: inspectedAt,
                    createdAt: createdAt,
                    updatedAt: updatedAt,
                    revision: UInt64(sqlite3_column_int64(statement, 14))
                )
                try validateDecoded(record)
                result.append(record)
            }
        }
        return result
    }

    private func readCategories(
        from database: OpaquePointer,
        limit: Int? = nil,
        offset: Int = 0
    ) throws -> [PXECore.ImageCategory] {
        let sql = """
            SELECT id, parent_id, name, sort_order, created_at, updated_at
            FROM image_category ORDER BY sort_order, name COLLATE NOCASE, id
            """
        var result: [PXECore.ImageCategory] = []
        try withPageStatement(sql, limit: limit, offset: offset, database: database, context: "read image categories") { statement in
            try readRows(from: statement, database: database, context: "read image categories") {
                guard let id = requiredUUID(at: 0, from: statement),
                      let parentID = optionalUUID(at: 1, from: statement),
                      let name = text(at: 2, from: statement),
                      sqlite3_column_int64(statement, 3) <= Int64(Int.max),
                      let createdAt = requiredDate(at: 4, from: statement),
                      let updatedAt = requiredDate(at: 5, from: statement) else {
                    throw corrupt("An image category row is invalid.")
                }
                let category = PXECore.ImageCategory(
                    id: id,
                    parentID: parentID,
                    name: name,
                    sortOrder: Int(sqlite3_column_int64(statement, 3)),
                    createdAt: createdAt,
                    updatedAt: updatedAt
                )
                try validateDecoded(category)
                result.append(category)
            }
        }
        if limit == nil { try validateCategoryGraph(result) }
        return result
    }

    private func readTags(
        from database: OpaquePointer,
        limit: Int? = nil,
        offset: Int = 0
    ) throws -> [PXECore.ImageTag] {
        let sql = "SELECT id, name, created_at, updated_at FROM image_tag ORDER BY name COLLATE NOCASE, id"
        var result: [PXECore.ImageTag] = []
        try withPageStatement(sql, limit: limit, offset: offset, database: database, context: "read image tags") { statement in
            try readRows(from: statement, database: database, context: "read image tags") {
                guard let id = requiredUUID(at: 0, from: statement),
                      let name = text(at: 1, from: statement),
                      let createdAt = requiredDate(at: 2, from: statement),
                      let updatedAt = requiredDate(at: 3, from: statement) else {
                    throw corrupt("An image tag row is invalid.")
                }
                let tag = PXECore.ImageTag(id: id, name: name, createdAt: createdAt, updatedAt: updatedAt)
                try validateDecoded(tag)
                result.append(tag)
            }
        }
        return result
    }

    private func readCategoryMemberships(
        from database: OpaquePointer,
        limit: Int? = nil,
        offset: Int = 0
    ) throws -> [PXECore.ImageCategoryMembership] {
        let sql = """
            SELECT canonical_image_id, category_id, created_at
            FROM image_category_membership ORDER BY canonical_image_id, category_id
            """
        var result: [PXECore.ImageCategoryMembership] = []
        try withPageStatement(sql, limit: limit, offset: offset, database: database, context: "read category memberships") { statement in
            try readRows(from: statement, database: database, context: "read category memberships") {
                guard let imageID = requiredUUID(at: 0, from: statement),
                      let categoryID = requiredUUID(at: 1, from: statement),
                      let createdAt = requiredDate(at: 2, from: statement) else {
                    throw corrupt("An image category membership row is invalid.")
                }
                result.append(.init(imageID: imageID, categoryID: categoryID, createdAt: createdAt))
            }
        }
        return result
    }

    private func readTagMemberships(
        from database: OpaquePointer,
        limit: Int? = nil,
        offset: Int = 0
    ) throws -> [PXECore.ImageTagMembership] {
        let sql = """
            SELECT canonical_image_id, tag_id, created_at
            FROM image_tag_membership ORDER BY canonical_image_id, tag_id
            """
        var result: [PXECore.ImageTagMembership] = []
        try withPageStatement(sql, limit: limit, offset: offset, database: database, context: "read tag memberships") { statement in
            try readRows(from: statement, database: database, context: "read tag memberships") {
                guard let imageID = requiredUUID(at: 0, from: statement),
                      let tagID = requiredUUID(at: 1, from: statement),
                      let createdAt = requiredDate(at: 2, from: statement) else {
                    throw corrupt("An image tag membership row is invalid.")
                }
                result.append(.init(imageID: imageID, tagID: tagID, createdAt: createdAt))
            }
        }
        return result
    }
}

extension CatalogStore {
    func validateMetadataBounds(
        in database: OpaquePointer,
        operation: DatabaseOperation
    ) throws {
        let boundedTables = [
            "catalog_operation", "boot_profile", "client_session", "boot_recipe",
            "media_provider", "compatibility_evidence", "image_category", "image_tag",
            "windows_driver_source",
        ]
        for table in boundedTables {
            let count = try scalarInt64("SELECT count(*) FROM \(table)", on: database, operation: operation)
            guard count >= 0, count <= metadataRecordLimit else {
                throw metadataBoundError("The \(table) record count exceeds its safety limit.", operation: operation)
            }
        }
        let aggregate = try scalarInt64(
            """
            SELECT
                (SELECT count(*) FROM catalog_operation) +
                (SELECT count(*) FROM boot_profile) +
                (SELECT count(*) FROM boot_profile_firmware) +
                (SELECT count(*) FROM boot_profile_kernel_argument) +
                (SELECT count(*) FROM client_session) +
                (SELECT count(*) FROM client_session_event) +
                (SELECT count(*) FROM boot_recipe) +
                (SELECT count(*) FROM media_provider) +
                (SELECT count(*) FROM compatibility_evidence) +
                (SELECT count(*) FROM image_category) +
                (SELECT count(*) FROM image_category_membership) +
                (SELECT count(*) FROM image_tag) +
                (SELECT count(*) FROM image_tag_membership) +
                (SELECT count(*) FROM windows_driver_source)
            """,
            on: database,
            operation: operation
        )
        guard aggregate >= 0, aggregate <= Self.maximumMetadataRecords else {
            throw metadataBoundError("Catalog metadata exceeds its aggregate safety limit.", operation: operation)
        }
        let fanout = try scalarInt64(
            """
            SELECT count(*) FROM (
                SELECT profile_id FROM boot_profile_firmware
                    GROUP BY profile_id HAVING count(*) > \(Self.maximumMetadataMembershipsPerImage)
                UNION ALL
                SELECT profile_id FROM boot_profile_kernel_argument
                    GROUP BY profile_id HAVING count(*) > \(Self.maximumMetadataMembershipsPerImage)
                UNION ALL
                SELECT session_id FROM client_session_event
                    GROUP BY session_id HAVING count(*) > \(Self.maximumMetadataMembershipsPerImage)
                UNION ALL
                SELECT canonical_image_id FROM image_category_membership
                    GROUP BY canonical_image_id HAVING count(*) > \(Self.maximumMetadataMembershipsPerImage)
                UNION ALL
                SELECT canonical_image_id FROM image_tag_membership
                    GROUP BY canonical_image_id HAVING count(*) > \(Self.maximumMetadataMembershipsPerImage)
            )
            """,
            on: database,
            operation: operation
        )
        guard fanout == 0 else {
            throw metadataBoundError("A catalog metadata owner exceeds its child-record limit.", operation: operation)
        }
    }

    private func metadataBoundError(_ message: String, operation: DatabaseOperation) -> ServiceError {
        switch operation {
        case .read: .catalogCorrupt(message)
        case .write: .invalidConfiguration(message)
        }
    }

    private func withStatement<Result>(
        _ sql: String,
        database: OpaquePointer,
        context: String,
        operation: DatabaseOperation,
        _ body: (OpaquePointer) throws -> Result
    ) throws -> Result {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw currentSQLiteError(database, context: "prepare to \(context)", operation: operation)
        }
        defer { sqlite3_finalize(statement) }
        return try body(statement)
    }

    private func withPageStatement<Result>(
        _ sql: String,
        limit: Int?,
        offset: Int,
        database: OpaquePointer,
        context: String,
        _ body: (OpaquePointer) throws -> Result
    ) throws -> Result {
        guard offset >= 0 else {
            throw ServiceError.invalidConfiguration("A catalog metadata page offset is invalid.")
        }
        guard let limit else {
            guard offset == 0 else {
                throw ServiceError.invalidConfiguration("An unbounded catalog metadata read cannot have an offset.")
            }
            return try withStatement(sql, database: database, context: context, operation: .read, body)
        }
        guard limit > 0 else {
            throw ServiceError.invalidConfiguration("A catalog metadata page limit is invalid.")
        }
        let pagedSQL = "\(sql) LIMIT ? OFFSET ?"
        return try withStatement(pagedSQL, database: database, context: context, operation: .read) { statement in
            guard sqlite3_bind_int64(statement, 1, Int64(limit)) == SQLITE_OK,
                  sqlite3_bind_int64(statement, 2, Int64(offset)) == SQLITE_OK else {
                throw currentSQLiteError(database, context: "bind to \(context)", operation: .read)
            }
            return try body(statement)
        }
    }

    private func withBoundPageStatement<Result>(
        _ sql: String,
        value: String,
        limit: Int?,
        offset: Int,
        database: OpaquePointer,
        context: String,
        _ body: (OpaquePointer) throws -> Result
    ) throws -> Result {
        guard offset >= 0 else {
            throw ServiceError.invalidConfiguration("A catalog metadata page offset is invalid.")
        }
        guard let limit else {
            guard offset == 0 else {
                throw ServiceError.invalidConfiguration("An unbounded catalog metadata read cannot have an offset.")
            }
            return try withBoundStatement(sql, value: value, database: database, context: context, body)
        }
        guard limit > 0 else {
            throw ServiceError.invalidConfiguration("A catalog metadata page limit is invalid.")
        }
        let pagedSQL = "\(sql) LIMIT ? OFFSET ?"
        return try withStatement(pagedSQL, database: database, context: context, operation: .read) { statement in
            guard sqlite3_bind_text(statement, 1, value, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_bind_int64(statement, 2, Int64(limit)) == SQLITE_OK,
                  sqlite3_bind_int64(statement, 3, Int64(offset)) == SQLITE_OK else {
                throw currentSQLiteError(database, context: "bind to \(context)", operation: .read)
            }
            return try body(statement)
        }
    }

    private func withBoundStatement<Result>(
        _ sql: String,
        value: String,
        database: OpaquePointer,
        context: String,
        _ body: (OpaquePointer) throws -> Result
    ) throws -> Result {
        try withStatement(sql, database: database, context: context, operation: .read) { statement in
            guard sqlite3_bind_text(statement, 1, value, -1, sqliteTransient) == SQLITE_OK else {
                throw currentSQLiteError(database, context: "bind to \(context)", operation: .read)
            }
            return try body(statement)
        }
    }

    private func requiredUUID(at index: Int32, from statement: OpaquePointer) -> UUID? {
        text(at: index, from: statement).flatMap(UUID.init(uuidString:))
    }

    private func optionalUUID(at index: Int32, from statement: OpaquePointer) -> UUID?? {
        if sqlite3_column_type(statement, index) == SQLITE_NULL { return .some(nil) }
        guard let value = requiredUUID(at: index, from: statement) else { return nil }
        return .some(value)
    }

    private func requiredDate(at index: Int32, from statement: OpaquePointer) -> Date? {
        guard sqlite3_column_type(statement, index) == SQLITE_FLOAT ||
                sqlite3_column_type(statement, index) == SQLITE_INTEGER else { return nil }
        let interval = sqlite3_column_double(statement, index)
        guard interval.isFinite else { return nil }
        return Date(timeIntervalSince1970: interval)
    }

    private func optionalDate(at index: Int32, from statement: OpaquePointer) -> Date?? {
        if sqlite3_column_type(statement, index) == SQLITE_NULL { return .some(nil) }
        guard let value = requiredDate(at: index, from: statement) else { return nil }
        return .some(value)
    }

    private func optionalInt64(at index: Int32, from statement: OpaquePointer) -> Int64?? {
        if sqlite3_column_type(statement, index) == SQLITE_NULL { return .some(nil) }
        guard sqlite3_column_type(statement, index) == SQLITE_INTEGER else { return nil }
        return .some(sqlite3_column_int64(statement, index))
    }

    private func requiredBool(at index: Int32, from statement: OpaquePointer) -> Bool? {
        guard sqlite3_column_type(statement, index) == SQLITE_INTEGER else { return nil }
        return switch sqlite3_column_int(statement, index) {
        case 0: false
        case 1: true
        default: nil
        }
    }

    private func optionalURL(at index: Int32, from statement: OpaquePointer) -> URL?? {
        if sqlite3_column_type(statement, index) == SQLITE_NULL { return .some(nil) }
        guard let raw = text(at: index, from: statement), let value = URL(string: raw) else { return nil }
        return .some(value)
    }

    private func corrupt(_ message: String) -> ServiceError { .catalogCorrupt(message) }

    private func validateDecoded(_ value: PXECore.CatalogOperation) throws {
        try mapDecodedValidation { try value.validateForPersistence() }
    }

    private func validateDecoded(_ value: PXECore.BootProfile) throws {
        try mapDecodedValidation { try value.validateForPersistence() }
    }

    private func validateDecoded(_ value: PXECore.ClientSession) throws {
        try mapDecodedValidation { try value.validateForPersistence() }
    }

    private func validateDecoded(_ value: PXECore.CatalogRecipe) throws {
        try mapDecodedValidation { try value.validateForPersistence() }
    }

    private func validateDecoded(_ value: PXECore.CatalogProvider) throws {
        try mapDecodedValidation { try value.validateForPersistence() }
    }

    private func validateDecoded(_ value: PXECore.CompatibilityEvidence) throws {
        try mapDecodedValidation { try value.validateForPersistence() }
    }

    private func validateDecoded(_ value: PXECore.ImageCategory) throws {
        try mapDecodedValidation { try value.validateForPersistence() }
    }

    private func validateDecoded(_ value: PXECore.ImageTag) throws {
        try mapDecodedValidation { try value.validateForPersistence() }
    }

    private func validateDecoded(_ value: PXECore.WindowsDriverSourceRecord) throws {
        try mapDecodedValidation { try value.validateForPersistence() }
    }

    private func mapDecodedValidation(_ body: () throws -> Void) throws {
        do { try body() }
        catch { throw corrupt("Catalog metadata violates its persisted contract: \(error.localizedDescription)") }
    }
}

extension CatalogStore {
    private func enforceInsertCapacity(table: String, id: String, database: OpaquePointer) throws {
        try requireAllowedTable(table)
        guard !(try recordExists(id, table: table, database: database)) else { return }
        let count = try scalarInt64("SELECT count(*) FROM \(table)", on: database, operation: .write)
        guard count < metadataRecordLimit else {
            throw ServiceError.invalidConfiguration("The \(table) record limit has been reached.")
        }
    }

    private func ensureSessionInsertCapacity(id: String, database: OpaquePointer) throws {
        guard !(try recordExists(id, table: "client_session", database: database)) else { return }
        let count = try scalarInt64("SELECT count(*) FROM client_session", on: database, operation: .write)
        guard count >= metadataRecordLimit else { return }
        let removalCount = count - metadataRecordLimit + 1
        try execute(
            """
            DELETE FROM client_session WHERE id IN (
                SELECT id FROM client_session
                WHERE ended_at IS NOT NULL
                ORDER BY ended_at ASC, started_at ASC, id ASC
                LIMIT \(removalCount)
            )
            """,
            on: database,
            operation: .write
        )
        let retainedCount = try scalarInt64(
            "SELECT count(*) FROM client_session",
            on: database,
            operation: .write
        )
        guard retainedCount < metadataRecordLimit else {
            throw ServiceError.invalidConfiguration("The client_session record limit has been reached.")
        }
    }

    private func requireOptionalRecord(
        _ id: String?,
        table: String,
        field: String,
        database: OpaquePointer
    ) throws {
        guard let id else { return }
        try requireRecord(id, table: table, field: field, database: database)
    }

    private func requireRecord(
        _ id: String,
        table: String,
        field: String,
        database: OpaquePointer
    ) throws {
        guard try recordExists(id, table: table, database: database) else {
            throw ServiceError.invalidConfiguration("The \(field) does not exist.")
        }
    }

    private func recordExists(_ id: String, table: String, database: OpaquePointer) throws -> Bool {
        try requireAllowedTable(table)
        let sql = "SELECT 1 FROM \(table) WHERE id = ?"
        return try withBoundStatement(sql, value: id, database: database, context: "check a metadata reference") { statement in
            switch sqlite3_step(statement) {
            case SQLITE_ROW:
                guard sqlite3_step(statement) == SQLITE_DONE else {
                    throw currentSQLiteError(database, context: "check a metadata reference", operation: .read)
                }
                return true
            case SQLITE_DONE:
                return false
            default:
                throw currentSQLiteError(database, context: "check a metadata reference", operation: .read)
            }
        }
    }

    private func recordText(
        _ sql: String,
        value: String,
        database: OpaquePointer,
        field: String
    ) throws -> String {
        try withBoundStatement(sql, value: value, database: database, context: "read \(field)") { statement in
            guard sqlite3_step(statement) == SQLITE_ROW,
                  let value = text(at: 0, from: statement),
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw corrupt("The \(field) is missing or invalid.")
            }
            return value
        }
    }

    private func boundScalarInt64(_ sql: String, value: String, database: OpaquePointer) throws -> Int64 {
        try withBoundStatement(sql, value: value, database: database, context: "read bounded metadata") { statement in
            guard sqlite3_step(statement) == SQLITE_ROW else {
                throw currentSQLiteError(database, context: "read bounded metadata", operation: .read)
            }
            let value = sqlite3_column_int64(statement, 0)
            guard sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "read bounded metadata", operation: .read)
            }
            return value
        }
    }

    private func deleteID(_ id: String, from table: String, database: OpaquePointer) throws {
        try requireAllowedTable(table)
        let sql = "DELETE FROM \(table) WHERE id = ?"
        try withStatement(sql, database: database, context: "delete catalog metadata", operation: .write) { statement in
            guard sqlite3_bind_text(statement, 1, id, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "delete catalog metadata", operation: .write)
            }
        }
    }

    private func deleteChildren(
        table: String,
        parentColumn: String,
        parentID: String,
        database: OpaquePointer
    ) throws {
        let allowed = [
            "boot_profile_firmware": "profile_id",
            "boot_profile_kernel_argument": "profile_id",
            "client_session_event": "session_id",
            "image_category_membership": "canonical_image_id",
            "image_tag_membership": "canonical_image_id",
        ]
        guard allowed[table] == parentColumn else {
            throw ServiceError.invalidConfiguration("An invalid catalog child table was requested.")
        }
        let sql = "DELETE FROM \(table) WHERE \(parentColumn) = ?"
        try withStatement(sql, database: database, context: "replace catalog children", operation: .write) { statement in
            guard sqlite3_bind_text(statement, 1, parentID, -1, sqliteTransient) == SQLITE_OK,
                  sqlite3_step(statement) == SQLITE_DONE else {
                throw currentSQLiteError(database, context: "replace catalog children", operation: .write)
            }
        }
    }

    private func requireAllowedTable(_ table: String) throws {
        let allowed: Set<String> = [
            "canonical_image", "catalog_operation", "boot_profile", "client_session",
            "boot_recipe", "media_provider", "compatibility_evidence", "image_category", "image_tag",
            "windows_driver_source",
        ]
        guard allowed.contains(table) else {
            throw ServiceError.invalidConfiguration("An invalid catalog table was requested.")
        }
    }

    private func rejectCategoryCycle(_ proposed: PXECore.ImageCategory, database: OpaquePointer) throws {
        var categories = try readCategories(from: database)
        if let index = categories.firstIndex(where: { $0.id == proposed.id }) {
            categories[index] = proposed
        } else {
            categories.append(proposed)
        }
        try validateCategoryGraph(categories, write: true)
    }

    private func validateCategoryGraph(_ categories: [PXECore.ImageCategory], write: Bool = false) throws {
        let ids = Set(categories.map(\.id))
        let parents = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0.parentID) })
        guard categories.allSatisfy({ $0.parentID.map(ids.contains) ?? true }) else {
            throw write
                ? ServiceError.invalidConfiguration("A category parent does not exist.")
                : corrupt("A category parent does not exist.")
        }
        var siblingNames: Set<String> = []
        for category in categories {
            let parent = category.parentID?.uuidString ?? "root"
            let key = "\(parent):\(category.name.folding(options: [.caseInsensitive], locale: Locale(identifier: "en_US_POSIX")))"
            guard siblingNames.insert(key).inserted else {
                throw write
                    ? ServiceError.invalidConfiguration("Sibling category names must be unique.")
                    : corrupt("Sibling category names are duplicated.")
            }
        }
        for category in categories {
            var visited: Set<UUID> = []
            var current: UUID? = category.id
            while let node = current {
                guard visited.insert(node).inserted else {
                    throw write
                        ? ServiceError.invalidConfiguration("The category hierarchy contains a cycle.")
                        : corrupt("The category hierarchy contains a cycle.")
                }
                current = parents[node] ?? nil
            }
        }
    }
}

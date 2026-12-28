import PXECore
import SwiftUI

struct StudioLibraryOrganizationSettings: View {
    @Environment(StudioAppModel.self) private var model
    @State private var categoryDraft: ImageCategory?
    @State private var tagDraft: ImageTag?
    @State private var categoryPendingDeletion: ImageCategory?
    @State private var tagPendingDeletion: ImageTag?

    var body: some View {
        Section("Categories") {
            if let failure = model.libraryTaxonomyFailure {
                StudioLibraryMetadataFailureNotice(
                    failure: failure,
                    isStale: model.libraryTaxonomyIsStale
                )
            }
            if model.libraryTaxonomy.categories.isEmpty,
               model.libraryTaxonomyFailure == nil {
                Text("No image categories yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(model.libraryTaxonomy.categories) { category in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(category.name)
                            Text(categoryParentLabel(category))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("Order \(category.sortOrder)")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Button("Edit") { categoryDraft = category }
                            .studioControlAvailability(metadataMutationAvailability("Edit this category's name, parent, or deterministic order."))
                            .accessibilityIdentifier(StudioControlID.Organization.category("edit", id: category.id))
                        Button("Delete", role: .destructive) {
                            categoryPendingDeletion = category
                        }
                        .studioControlAvailability(metadataMutationAvailability("Review deletion of this category and its assignments."))
                        .accessibilityIdentifier(StudioControlID.Organization.category("delete", id: category.id))
                    }
                }
            }
            Button("Add category…") {
                categoryDraft = ImageCategory(
                    name: "",
                    sortOrder: nextCategoryOrder
                )
            }
            .studioControlAvailability(metadataMutationAvailability("Create a new image category."))
            .accessibilityIdentifier(StudioControlID.Organization.addCategory)
        }

        Section("Tags") {
            if model.libraryTaxonomy.tags.isEmpty,
               model.libraryTaxonomyFailure == nil {
                Text("No image tags yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(model.libraryTaxonomy.tags) { tag in
                    HStack {
                        Text(tag.name)
                        Spacer()
                        Button("Rename") { tagDraft = tag }
                            .studioControlAvailability(metadataMutationAvailability("Rename this image tag."))
                            .accessibilityIdentifier(StudioControlID.Organization.tag("rename", id: tag.id))
                        Button("Delete", role: .destructive) {
                            tagPendingDeletion = tag
                        }
                        .studioControlAvailability(metadataMutationAvailability("Review deletion of this tag and its assignments."))
                        .accessibilityIdentifier(StudioControlID.Organization.tag("delete", id: tag.id))
                    }
                }
            }
            Button("Add tag…") { tagDraft = ImageTag(name: "") }
                .studioControlAvailability(metadataMutationAvailability("Create a new flat image tag."))
                .accessibilityIdentifier(StudioControlID.Organization.addTag)
        }
        .task { await model.refreshLibraryTaxonomy() }
        .sheet(item: $categoryDraft) { draft in
            StudioCategoryEditor(
                draft: draft,
                categories: model.libraryTaxonomy.categories
            ) { category, completion in
                model.saveImageCategory(category, completion: completion)
            }
        }
        .sheet(item: $tagDraft) { draft in
            StudioTagEditor(draft: draft) { tag, completion in
                model.saveImageTag(tag, completion: completion)
            }
        }
        .confirmationDialog(
            "Delete this image category?",
            isPresented: Binding(
                get: { categoryPendingDeletion != nil },
                set: { if !$0 { categoryPendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete Category", role: .destructive) {
                if let categoryPendingDeletion {
                    model.deleteImageCategory(categoryPendingDeletion.id)
                }
                categoryPendingDeletion = nil
            }
            .studioControlAvailability(metadataMutationAvailability("Delete this category and its assignments without changing ISO files."))
            .accessibilityIdentifier(StudioControlID.Organization.categoryDeleteConfirm)
            Button("Cancel", role: .cancel) { categoryPendingDeletion = nil }
                .accessibilityIdentifier(StudioControlID.Organization.categoryDeleteCancel)
        } message: {
            Text("The category and its image assignments are removed. ISO files remain untouched.")
        }
        .confirmationDialog(
            "Delete this image tag?",
            isPresented: Binding(
                get: { tagPendingDeletion != nil },
                set: { if !$0 { tagPendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete Tag", role: .destructive) {
                if let tagPendingDeletion {
                    model.deleteImageTag(tagPendingDeletion.id)
                }
                tagPendingDeletion = nil
            }
            .studioControlAvailability(metadataMutationAvailability("Delete this tag and its assignments without changing ISO files."))
            .accessibilityIdentifier(StudioControlID.Organization.tagDeleteConfirm)
            Button("Cancel", role: .cancel) { tagPendingDeletion = nil }
                .accessibilityIdentifier(StudioControlID.Organization.tagDeleteCancel)
        } message: {
            Text("The tag and its image assignments are removed. ISO files remain untouched.")
        }
    }

    private var nextCategoryOrder: Int {
        (model.libraryTaxonomy.categories.map(\.sortOrder).max() ?? -1) + 1
    }

    private func metadataMutationAvailability(_ enabledHelp: String) -> StudioControlAvailability {
        if model.isLibraryMetadataOperationRunning {
            return .disabled("Wait for the current library-metadata operation to finish.")
        }
        if !model.canManageLibraryTaxonomy { return .disabled(model.libraryTaxonomyManagementHelp) }
        if !model.libraryTaxonomyHasUsableSnapshot {
            return .disabled("Refresh library metadata before making a change.")
        }
        return .enabled(enabledHelp)
    }

    private func categoryParentLabel(_ category: ImageCategory) -> String {
        guard let parentID = category.parentID else { return "Top level" }
        guard let name = model.libraryTaxonomy.categories.first(where: { $0.id == parentID })?.name else {
            return "Parent unavailable"
        }
        return "Inside \(name)"
    }
}

private struct StudioCategoryEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: ImageCategory
    @State private var isSaving = false
    @State private var persistenceError: String?
    let categories: [ImageCategory]
    let save: (ImageCategory, @escaping (Bool) -> Void) -> Void

    init(
        draft: ImageCategory,
        categories: [ImageCategory],
        save: @escaping (ImageCategory, @escaping (Bool) -> Void) -> Void
    ) {
        _draft = State(initialValue: draft)
        self.categories = categories
        self.save = save
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("Category") {
                    TextField("Name", text: $draft.name)
                        .accessibilityIdentifier(StudioControlID.Organization.category("name", id: draft.id))
                    Picker("Parent", selection: $draft.parentID) {
                        Text("Top level").tag(UUID?.none)
                        ForEach(availableParents) { category in
                            Text(category.name).tag(Optional(category.id))
                        }
                    }
                    .accessibilityIdentifier(StudioControlID.Organization.category("parent", id: draft.id))
                    Stepper("Order: \(draft.sortOrder)", value: $draft.sortOrder, in: 0...9_999)
                        .accessibilityIdentifier(StudioControlID.Organization.category("order", id: draft.id))
                }
                Section {
                    Text("Categories are ordinary editable metadata. Moving or deleting one never deletes an ISO.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let persistenceError {
                    Section {
                        Label(persistenceError, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(StudioPalette.amber)
                    }
                }
            }
            .formStyle(.grouped)

            Divider()
            HStack {
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .studioControlAvailability(
                        isSaving
                            ? .disabled("Wait for the category save to finish.")
                            : .enabled("Close without saving this category draft.")
                    )
                    .accessibilityIdentifier(StudioControlID.Organization.category("cancel", id: draft.id))
                Spacer()
                Button("Save") {
                    draft.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    draft.updatedAt = .now
                    persistenceError = nil
                    isSaving = true
                    save(draft) { succeeded in
                        isSaving = false
                        if succeeded {
                            dismiss()
                        } else {
                            persistenceError = "The category was not saved. Review the reported error and try again."
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .studioControlAvailability(saveAvailability)
                .accessibilityIdentifier(StudioControlID.Organization.category("save", id: draft.id))
            }
            .padding()
        }
        .frame(minWidth: 480, minHeight: 330)
        .interactiveDismissDisabled(isSaving)
    }

    private var saveAvailability: StudioControlAvailability {
        if isSaving { return .disabled("Wait for the category save to finish.") }
        if draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .disabled("Enter a category name before saving.")
        }
        if let parentID = draft.parentID, excludedParentIDs.contains(parentID) {
            return .disabled("Choose a parent outside this category's own hierarchy.")
        }
        return .enabled("Save this category's name, parent, and deterministic order.")
    }

    /// A descendant cannot become the parent of its own ancestor. Keep those
    /// choices out of the editor rather than submitting a guaranteed cycle
    /// failure to the catalog.
    private var excludedParentIDs: Set<UUID> {
        var excluded: Set<UUID> = [draft.id]
        var pending = [draft.id]
        while let parentID = pending.popLast() {
            for category in categories where category.parentID == parentID {
                if excluded.insert(category.id).inserted {
                    pending.append(category.id)
                }
            }
        }
        return excluded
    }

    private var availableParents: [ImageCategory] {
        let excluded = excludedParentIDs
        return categories.filter { !excluded.contains($0.id) }
    }
}

private struct StudioTagEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: ImageTag
    @State private var isSaving = false
    @State private var persistenceError: String?
    let save: (ImageTag, @escaping (Bool) -> Void) -> Void

    init(
        draft: ImageTag,
        save: @escaping (ImageTag, @escaping (Bool) -> Void) -> Void
    ) {
        _draft = State(initialValue: draft)
        self.save = save
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("Tag") {
                    TextField("Name", text: $draft.name)
                        .accessibilityIdentifier(StudioControlID.Organization.tag("name", id: draft.id))
                }
                Section {
                    Text("Tags are flat user labels and can be applied to any number of images.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let persistenceError {
                    Section {
                        Label(persistenceError, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(StudioPalette.amber)
                    }
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .studioControlAvailability(
                        isSaving
                            ? .disabled("Wait for the tag save to finish.")
                            : .enabled("Close without saving this tag draft.")
                    )
                    .accessibilityIdentifier(StudioControlID.Organization.tag("cancel", id: draft.id))
                Spacer()
                Button("Save") {
                    draft.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    draft.updatedAt = .now
                    persistenceError = nil
                    isSaving = true
                    save(draft) { succeeded in
                        isSaving = false
                        if succeeded {
                            dismiss()
                        } else {
                            persistenceError = "The tag was not saved. Review the reported error and try again."
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .studioControlAvailability(saveAvailability)
                .accessibilityIdentifier(StudioControlID.Organization.tag("save", id: draft.id))
            }
            .padding()
        }
        .frame(minWidth: 440, minHeight: 250)
        .interactiveDismissDisabled(isSaving)
    }

    private var saveAvailability: StudioControlAvailability {
        if isSaving { return .disabled("Wait for the tag save to finish.") }
        if draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .disabled("Enter a tag name before saving.")
        }
        return .enabled("Save this flat image tag.")
    }
}

struct StudioBulkOrganizationSheet: View {
    @Environment(StudioAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var applyCategories = true
    @State private var categoryMode: ImageMetadataBulkMode = .add
    @State private var categoryIDs: Set<UUID> = []
    @State private var applyTags = true
    @State private var tagMode: ImageMetadataBulkMode = .add
    @State private var tagIDs: Set<UUID> = []

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("Resolved targets") {
                    LabeledContent("Images", value: "\(orderedImageIDs.count)")
                    LabeledContent("Ownership", value: "Catalog metadata only")
                    LabeledContent("Files modified", value: "None")
                    Text("Every selected image receives an explicit result. Failed targets remain selected and are never silently skipped.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let failure = model.libraryTaxonomyFailure {
                    Section("Library metadata") {
                        StudioLibraryMetadataFailureNotice(
                            failure: failure,
                            isStale: model.libraryTaxonomyIsStale
                        )
                    }
                }

                Section {
                    Toggle("Change categories", isOn: $applyCategories)
                        .accessibilityIdentifier(StudioControlID.Organization.bulkCategories)
                    Picker("Category action", selection: $categoryMode) {
                        ForEach(ImageMetadataBulkMode.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .studioControlAvailability(
                        applyCategories
                            ? .enabled("Choose how selected categories change each image.")
                            : .disabled("Enable Change categories to choose a category action.")
                    )
                    .accessibilityIdentifier(StudioControlID.Organization.bulkCategoryMode)
                    if model.libraryTaxonomy.categories.isEmpty,
                       model.libraryTaxonomyFailure == nil {
                        Text("Create a category in Library settings first.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(model.libraryTaxonomy.categories) { category in
                            Toggle(category.name, isOn: membershipBinding(category.id, in: $categoryIDs))
                                .studioControlAvailability(
                                    applyCategories
                                        ? .enabled("Include or exclude this category from the pending bulk mutation.")
                                        : .disabled("Enable Change categories to select categories.")
                                )
                                .accessibilityIdentifier(
                                    StudioControlID.Organization.category("bulkSelection", id: category.id)
                                )
                        }
                    }
                } header: {
                    Text("Categories")
                }

                Section {
                    Toggle("Change tags", isOn: $applyTags)
                        .accessibilityIdentifier(StudioControlID.Organization.bulkTags)
                    Picker("Tag action", selection: $tagMode) {
                        ForEach(ImageMetadataBulkMode.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .studioControlAvailability(
                        applyTags
                            ? .enabled("Choose how selected tags change each image.")
                            : .disabled("Enable Change tags to choose a tag action.")
                    )
                    .accessibilityIdentifier(StudioControlID.Organization.bulkTagMode)
                    if model.libraryTaxonomy.tags.isEmpty,
                       model.libraryTaxonomyFailure == nil {
                        Text("Create a tag in Library settings first.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(model.libraryTaxonomy.tags) { tag in
                            Toggle(tag.name, isOn: membershipBinding(tag.id, in: $tagIDs))
                                .studioControlAvailability(
                                    applyTags
                                        ? .enabled("Include or exclude this tag from the pending bulk mutation.")
                                        : .disabled("Enable Change tags to select tags.")
                                )
                                .accessibilityIdentifier(
                                    StudioControlID.Organization.tag("bulkSelection", id: tag.id)
                                )
                        }
                    }
                } header: {
                    Text("Tags")
                }

                if let result = model.bulkImageMetadataResult {
                    Section("Per-image result") {
                        ForEach(result.outcomes) { outcome in
                            HStack(alignment: .firstTextBaseline) {
                                Image(systemName: outcome.status == .succeeded
                                      ? "checkmark.circle.fill" : "xmark.octagon.fill")
                                    .foregroundStyle(
                                        outcome.status == .succeeded
                                            ? StudioPalette.mint
                                            : StudioPalette.rose
                                    )
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(imageName(outcome.imageID))
                                    if let message = outcome.message {
                                        Text(message).font(.caption).foregroundStyle(.secondary)
                                    } else {
                                        Text("\(outcome.categoryCount) categories · \(outcome.tagCount) tags")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)

            Divider()
            HStack {
                Button(model.bulkImageMetadataResult == nil ? "Cancel" : "Close", role: .cancel) { dismiss() }
                    .studioControlAvailability(
                        model.isImageMetadataOperationRunning
                            ? .disabled("Wait for the per-image metadata operation to finish.")
                            : .enabled(model.bulkImageMetadataResult == nil ? "Close without applying changes." : "Close the completed result review.")
                    )
                    .accessibilityIdentifier(StudioControlID.Organization.bulkCancel)
                Spacer()
                if model.isImageMetadataOperationRunning { ProgressView().controlSize(.small) }
                Button("Apply to \(orderedImageIDs.count)") {
                    model.applyImageMetadataBulk(ImageMetadataBulkRequest(
                        imageIDs: orderedImageIDs,
                        categoryMode: applyCategories ? categoryMode : nil,
                        categoryIDs: applyCategories ? categoryIDs.sorted(by: uuidOrder) : nil,
                        tagMode: applyTags ? tagMode : nil,
                        tagIDs: applyTags ? tagIDs.sorted(by: uuidOrder) : nil
                    ))
                }
                .buttonStyle(.borderedProminent)
                .studioControlAvailability(applyAvailability)
                .accessibilityIdentifier(StudioControlID.Organization.bulkApply)
            }
            .padding()
        }
        .frame(minWidth: 620, minHeight: 640)
        .interactiveDismissDisabled(model.isImageMetadataOperationRunning)
        .task { await model.refreshLibraryTaxonomy() }
        .onDisappear { model.bulkImageMetadataResult = nil }
    }

    private var orderedImageIDs: [UUID] {
        model.snapshot.images.lazy.filter { model.selectedImageIDs.contains($0.id) }.map(\.id)
    }

    private var hasCategoryChange: Bool {
        applyCategories && (categoryMode == .replace || !categoryIDs.isEmpty)
    }

    private var hasTagChange: Bool {
        applyTags && (tagMode == .replace || !tagIDs.isEmpty)
    }

    private var applyAvailability: StudioControlAvailability {
        if model.isLibraryMetadataOperationRunning {
            return .disabled("Wait for the current library-metadata operation to finish.")
        }
        if !model.libraryTaxonomyHasUsableSnapshot {
            return .disabled("Refresh library metadata before applying changes.")
        }
        if orderedImageIDs.isEmpty { return .disabled("The selected images are no longer available.") }
        if !hasCategoryChange && !hasTagChange {
            return .disabled("Select at least one category or tag change. Replace with no selections is available to clear assignments.")
        }
        if !model.canManageImages { return .disabled(model.imageManagementHelp) }
        return .enabled("Apply this explicit metadata mutation and retain a per-image outcome.")
    }

    private func membershipBinding(_ id: UUID, in selection: Binding<Set<UUID>>) -> Binding<Bool> {
        Binding(
            get: { selection.wrappedValue.contains(id) },
            set: { selected in
                if selected { selection.wrappedValue.insert(id) }
                else { selection.wrappedValue.remove(id) }
            }
        )
    }

    private func imageName(_ id: UUID) -> String {
        model.snapshot.images.first(where: { $0.id == id })?.name ?? id.uuidString
    }

    private func uuidOrder(_ first: UUID, _ second: UUID) -> Bool {
        first.uuidString < second.uuidString
    }
}

struct StudioLibraryMetadataFailureNotice: View {
    @Environment(StudioAppModel.self) private var model

    let failure: String
    let isStale: Bool
    var unavailableTitle = "Library metadata is unavailable"
    var staleTitle = "Showing last-known library metadata"

    var body: some View {
        StudioNotice(
            title: isStale ? staleTitle : unavailableTitle,
            detail: failure,
            symbol: isStale ? "clock.badge.exclamationmark" : "exclamationmark.triangle",
            tint: StudioPalette.amber,
            actionTitle: "Retry library metadata refresh",
            action: { model.refreshLibraryTaxonomy(presentsError: true) },
            actionAccessibilityIdentifier: "libraryTaxonomy.retry",
            actionAvailability: model.isLibraryMetadataOperationRunning
                ? .disabled("Wait for the current library-metadata operation to finish.")
                : .enabled("Retry the authoritative library metadata listing.")
        )
        .accessibilityIdentifier("libraryTaxonomy.failure")
    }
}

private extension ImageMetadataBulkMode {
    var title: String {
        switch self {
        case .add: "Add selected"
        case .remove: "Remove selected"
        case .replace: "Replace current"
        }
    }
}

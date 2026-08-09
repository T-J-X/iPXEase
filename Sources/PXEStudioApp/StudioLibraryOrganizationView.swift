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
                        Button("Delete", role: .destructive) {
                            categoryPendingDeletion = category
                        }
                        .disabled(model.isLibraryMetadataOperationRunning)
                    }
                }
            }
            Button("Add category…") {
                categoryDraft = ImageCategory(
                    name: "",
                    sortOrder: nextCategoryOrder
                )
            }
            .disabled(model.isLibraryMetadataOperationRunning)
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
                        Button("Delete", role: .destructive) {
                            tagPendingDeletion = tag
                        }
                        .disabled(model.isLibraryMetadataOperationRunning)
                    }
                }
            }
            Button("Add tag…") { tagDraft = ImageTag(name: "") }
                .disabled(model.isLibraryMetadataOperationRunning)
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
            Button("Cancel", role: .cancel) { categoryPendingDeletion = nil }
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
            Button("Cancel", role: .cancel) { tagPendingDeletion = nil }
        } message: {
            Text("The tag and its image assignments are removed. ISO files remain untouched.")
        }
    }

    private var nextCategoryOrder: Int {
        (model.libraryTaxonomy.categories.map(\.sortOrder).max() ?? -1) + 1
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
                    Picker("Parent", selection: $draft.parentID) {
                        Text("Top level").tag(UUID?.none)
                        ForEach(categories.filter { $0.id != draft.id }) { category in
                            Text(category.name).tag(Optional(category.id))
                        }
                    }
                    Stepper("Order: \(draft.sortOrder)", value: $draft.sortOrder, in: 0...9_999)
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
                    .disabled(isSaving)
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
                .disabled(draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSaving)
            }
            .padding()
        }
        .frame(minWidth: 480, minHeight: 330)
        .interactiveDismissDisabled(isSaving)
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
                    .disabled(isSaving)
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
                .disabled(draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSaving)
            }
            .padding()
        }
        .frame(minWidth: 440, minHeight: 250)
        .interactiveDismissDisabled(isSaving)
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
                    Picker("Category action", selection: $categoryMode) {
                        ForEach(ImageMetadataBulkMode.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .disabled(!applyCategories)
                    if model.libraryTaxonomy.categories.isEmpty,
                       model.libraryTaxonomyFailure == nil {
                        Text("Create a category in Library settings first.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(model.libraryTaxonomy.categories) { category in
                            Toggle(category.name, isOn: membershipBinding(category.id, in: $categoryIDs))
                        }
                    }
                } header: {
                    Text("Categories")
                }

                Section {
                    Toggle("Change tags", isOn: $applyTags)
                    Picker("Tag action", selection: $tagMode) {
                        ForEach(ImageMetadataBulkMode.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .disabled(!applyTags)
                    if model.libraryTaxonomy.tags.isEmpty,
                       model.libraryTaxonomyFailure == nil {
                        Text("Create a tag in Library settings first.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(model.libraryTaxonomy.tags) { tag in
                            Toggle(tag.name, isOn: membershipBinding(tag.id, in: $tagIDs))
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
                .disabled(!canApply)
            }
            .padding()
        }
        .frame(minWidth: 620, minHeight: 640)
        .task { await model.refreshLibraryTaxonomy() }
        .onDisappear { model.bulkImageMetadataResult = nil }
    }

    private var orderedImageIDs: [UUID] {
        model.snapshot.images.lazy.filter { model.selectedImageIDs.contains($0.id) }.map(\.id)
    }

    private var canApply: Bool {
        !model.isLibraryMetadataOperationRunning
            && model.libraryTaxonomyHasUsableSnapshot
            && !orderedImageIDs.isEmpty
            && (applyCategories || applyTags)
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
            actionDisabled: model.isLibraryMetadataOperationRunning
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

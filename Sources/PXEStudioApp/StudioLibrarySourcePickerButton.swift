import Foundation
import SwiftUI
import UniformTypeIdentifiers

struct StudioLibrarySourcePickerButton: View {
    @Environment(StudioAppModel.self) private var model
    let title: String
    let systemImage: String
    var replacingSourceID: UUID?
    var accessibilityIdentifier: String?

    @State private var isShowingPicker = false
    @State private var pickerError: String?

    var body: some View {
        Button(title, systemImage: systemImage) {
            isShowingPicker = true
        }
        .studioControlAvailability(
            StudioControlAvailability(
                isEnabled: model.canManageLibrarySources,
                enabledHelp: selectionHint,
                disabledReason: model.librarySourceManagementHelp
            )
        )
        .accessibilityIdentifier(resolvedAccessibilityIdentifier)
        .accessibilityHint(selectionHint)
        .fileImporter(
            isPresented: $isShowingPicker,
            allowedContentTypes: [.folder],
            // Replacement is intentionally single-folder: one persisted
            // source identity cannot represent several replacements. New
            // sources may be selected in one panel and are saved individually.
            allowsMultipleSelection: replacingSourceID == nil,
            onCompletion: handleSelection
        )
        .alert(
            "Couldn’t choose that ISO folder",
            isPresented: Binding(
                get: { pickerError != nil },
                set: { if !$0 { pickerError = nil } }
            )
        ) {
            Button("OK", role: .cancel) { pickerError = nil }
                .accessibilityIdentifier(StudioControlID.LibrarySources.pickerErrorOK)
        } message: {
            Text(pickerError ?? "The folder selection could not be read.")
        }
    }

    private var selectionHint: String {
        replacingSourceID == nil
            ? "Choose one or more folders to discover ISO files; nothing is served until an image is imported."
            : "Choose a replacement folder to discover ISO files; nothing is served until an image is imported."
    }

    private var resolvedAccessibilityIdentifier: String {
        if let accessibilityIdentifier { return accessibilityIdentifier }
        if let replacingSourceID {
            return StudioControlID.LibrarySources.control("chooseFolder", id: replacingSourceID)
        }
        return "librarySource.chooseFolder"
    }

    private func handleSelection(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard !urls.isEmpty else {
                pickerError = "No folder was selected."
                return
            }
            for folderURL in urls {
                let hasSecurityScope = folderURL.startAccessingSecurityScopedResource()
                defer {
                    if hasSecurityScope {
                        folderURL.stopAccessingSecurityScopedResource()
                    }
                }
                model.upsertLibrarySource(from: folderURL, replacing: replacingSourceID)
            }
        case .failure(let error):
            let nsError = error as NSError
            guard nsError.code != NSUserCancelledError else { return }
            pickerError = error.localizedDescription
        }
    }
}

import PXECore
import SwiftUI

@MainActor
struct StudioSetupAssistantView: View {
    @Environment(StudioAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let onReviewDraft: (PXECore.BootProfile) -> Void
    let onImportMedia: () -> Void
    let onOpenWorkflow: (StudioDestination) -> Void

    @State private var selectedImageID: UUID?
    @State private var goal: StudioSetupAssistantGoal = .manual
    @State private var firmwareTarget: StudioSetupAssistantFirmwareTarget = .automatic
    @State private var profileName = ""
    @State private var hasEditedName = false
    @State private var reviewFailure: String?
    @State private var assistant = StudioSetupAssistantSession(
        context: StudioSetupAssistantContext(image: nil, catalogRevision: 0)
    )

    private var selectedImage: StudioBootImage? {
        model.snapshot.images.first { $0.id == selectedImageID }
    }

    private var context: StudioSetupAssistantContext {
        StudioSetupAssistantContext(
            image: selectedImage,
            catalogRevision: model.snapshot.revision,
            goal: goal,
            firmwareTarget: firmwareTarget,
            hasWiredInterface: model.availableInterfaces.contains {
                $0.name == model.interfaceName && $0.address == model.serverAddress
            },
            preflightState: .init(model.preflightState)
        )
    }

    private var suggestedName: String {
        guard let selectedImage else { return "" }
        return "\(selectedImage.presentationTitle) · \(goal.title)"
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            GeometryReader { viewport in
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: StudioSpacing.large) {
                        profileChoices
                        readinessChecks
                        nextSteps
                        optionalAdvice

                        if let reviewFailure {
                            StudioNotice(
                                title: "Review the draft choices",
                                detail: reviewFailure,
                                symbol: "exclamationmark.triangle",
                                tint: StudioPalette.amber
                            )
                            .accessibilityIdentifier("setupAssistant.reviewFailure")
                        }
                    }
                    .frame(width: max(0, viewport.size.width - 2 * StudioSpacing.large), alignment: .leading)
                    .padding(StudioSpacing.large)
                }
                .frame(width: viewport.size.width)
            }
            Divider()
            footer
        }
        .background(StudioPalette.canvas)
        .groupBoxStyle(StudioControlRoomGroupBoxStyle())
        .frame(
            minWidth: 600, idealWidth: 720, maxWidth: 760,
            minHeight: 420, idealHeight: 560, maxHeight: 580
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("setupAssistant.sheet")
        .onAppear {
            if selectedImageID == nil {
                selectedImageID = model.selectedImage?.id ?? model.snapshot.images.first?.id
            }
            profileName = suggestedName
            assistant.updateContext(context)
        }
        .onChange(of: context) { _, updatedContext in
            assistant.updateContext(updatedContext)
            reviewFailure = nil
            if !hasEditedName { profileName = suggestedName }
        }
        .onChange(of: profileName) { _, name in
            if name != suggestedName { hasEditedName = true }
        }
        .onChange(of: model.snapshot.images.map(\.id)) { _, imageIDs in
            if let selectedImageID, !imageIDs.contains(selectedImageID) {
                self.selectedImageID = nil
            }
        }
        .onDisappear { assistant.cancel() }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: StudioSpacing.medium) {
            Image(systemName: "slider.horizontal.3")
                .font(.title2)
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                Text("Setup Assistant")
                    .font(StudioTypography.screenTitle)
                Text("Choose your media and installation options, then review a boot profile.")
                    .font(StudioTypography.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: StudioSpacing.small)
            Text("\(model.snapshot.images.count) in library")
                .font(StudioTypography.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.top, StudioSpacing.xSmall)
        }
        .padding(StudioSpacing.large)
    }

    private var profileChoices: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                    Text("Boot image").font(StudioTypography.caption).foregroundStyle(.secondary)
                    Picker("Boot image", selection: $selectedImageID) {
                        Text("Choose a library image").tag(UUID?.none)
                        ForEach(model.snapshot.images) { image in
                            Text(image.presentationTitle)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .tag(Optional(image.id))
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("setupAssistant.image")
                }
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

                if let selectedImage {
                    Text(selectedImage.metadataSummary)
                        .font(StudioTypography.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                } else if model.snapshot.images.isEmpty {
                    Button("Import ISO…", systemImage: "plus") {
                        assistant.cancel()
                        onImportMedia()
                        dismiss()
                    }
                    .buttonStyle(.glass)
                    .studioControlAvailability(model.importImageControlAvailability)
                    .accessibilityIdentifier("setupAssistant.importMedia")
                }

                VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                    Text("Installation").font(StudioTypography.caption).foregroundStyle(.secondary)
                    Picker("Installation", selection: $goal) {
                        ForEach(StudioSetupAssistantGoal.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("setupAssistant.installation")
                }

                VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                    Text("Client firmware").font(StudioTypography.caption).foregroundStyle(.secondary)
                    Picker("Client firmware", selection: $firmwareTarget) {
                        ForEach(StudioSetupAssistantFirmwareTarget.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .help("Automatic uses the firmware modes validated for the selected image.")
                    .accessibilityIdentifier("setupAssistant.firmware")
                }

                TextField("Profile name", text: $profileName)
                    .textFieldStyle(.roundedBorder)
                    .frame(minWidth: 0, maxWidth: .infinity)
                    .accessibilityIdentifier("setupAssistant.profileName")
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        } label: {
            Label("Your boot profile", systemImage: "rectangle.stack")
                .font(StudioTypography.groupTitle)
        }
    }

    private var readinessChecks: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                ForEach(assistant.plan.checks, id: \.id) { check in
                    let presentation: (title: String, symbol: String, color: Color) = switch check.status {
                    case .ready: ("Ready", "checkmark.circle", StudioPalette.mint)
                    case .attention: ("Needs attention", "exclamationmark.triangle", StudioPalette.amber)
                    case .information: ("Information", "info.circle", .secondary)
                    }
                    StudioSetupAssistantCheckRow(
                        title: check.title,
                        detail: check.detail,
                        statusTitle: presentation.title,
                        symbol: presentation.symbol,
                        color: presentation.color
                    )
                    .accessibilityIdentifier("setupAssistant.check.\(check.id)")
                }

                DisclosureGroup("Current network status") {
                    VStack(alignment: .leading, spacing: StudioSpacing.small) {
                        StudioPropertyRow(title: "Service", value: model.shellStatus.title)
                        StudioPropertyRow(
                            title: "Network helper",
                            value: model.usesPrivilegedRunner ? model.helperStatusTitle : "Not required"
                        )
                        StudioPropertyRow(
                            title: "Selected interface",
                            value: model.interfaceName.isEmpty ? "Not selected" : model.interfaceName,
                            monospaced: true
                        )
                        StudioPropertyRow(
                            title: "Selected address",
                            value: model.serverAddress.isEmpty ? "Not selected" : model.serverAddress,
                            monospaced: true
                        )
                        StudioPropertyRow(title: "Preflight", value: model.preflightState.title)
                    }
                    .padding(.top, StudioSpacing.small)
                }
                .font(StudioTypography.caption)
                .accessibilityIdentifier("setupAssistant.networkDetails")

                StudioRunChecksButton(accessibilityIdentifier: "setupAssistant.runChecks")
            }
        } label: {
            Label("Setup checks", systemImage: "checklist")
                .font(StudioTypography.groupTitle)
        }
    }

    private var nextSteps: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                ForEach(assistant.plan.options, id: \.id) { option in
                    VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                        Text(option.title).font(StudioTypography.groupTitle)
                        Text(option.detail)
                            .font(StudioTypography.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        nextStepAction(option, identifierPrefix: "setupAssistant.option")
                    }
                    .accessibilityElement(children: .contain)
                }
            }
        } label: {
            Label("Next steps", systemImage: "arrow.turn.down.right")
                .font(StudioTypography.groupTitle)
        }
    }

    @ViewBuilder
    private func nextStepAction(_ option: StudioSetupAssistantOption, identifierPrefix: String) -> some View {
        if option.id == "reviewProfile" {
            Button("Review in Profile Editor", systemImage: "pencil") {
                reviewDraft()
            }
            .buttonStyle(.glass)
            .studioControlAvailability(reviewAvailability)
            .accessibilityIdentifier("\(identifierPrefix).\(option.id)")
        } else if option.id == "reviewFirmware",
                  let selectedImage,
                  !selectedImage.supportedFirmware.isEmpty {
            Button("Use Validated Firmware", systemImage: "checkmark.shield") {
                assistant.cancel()
                firmwareTarget = .automatic
                assistant.updateContext(context)
            }
            .buttonStyle(.glass)
            .help("Use only the firmware modes validated for this image.")
            .accessibilityIdentifier("\(identifierPrefix).\(option.id)")
        } else if option.id == "reviewFirmware" {
            Button("Review Image in Library", systemImage: "externaldrive") {
                openWorkflow(.images)
            }
            .buttonStyle(.glass)
            .help("Review image preparation when no firmware mode has been validated.")
            .accessibilityIdentifier("\(identifierPrefix).\(option.id)")
        } else if option.id == "reviewAutomation" {
            Button("Use Attended Installation", systemImage: "person.crop.rectangle") {
                assistant.cancel()
                goal = .manual
                assistant.updateContext(context)
            }
            .buttonStyle(.glass)
            .help("Create an attended draft without requiring an unattended adapter.")
            .accessibilityIdentifier("\(identifierPrefix).\(option.id)")
        } else if let destination = option.destination {
            Button("Open \(destination.title)", systemImage: "arrow.up.forward") {
                openWorkflow(destination)
            }
            .buttonStyle(.glass)
            .accessibilityIdentifier("\(identifierPrefix).\(option.id)")
        }
    }

    private var optionalAdvice: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: StudioSpacing.medium) {
                Text(assistant.availability.title)
                    .font(StudioTypography.groupTitle)
                Text(assistant.availability.detail)
                    .font(StudioTypography.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Text("Optional: Apple’s on-device model can help prioritize the next steps using your selected image and setup status. Profile review works without it.")
                    .font(StudioTypography.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if assistant.isGenerating {
                    HStack(spacing: StudioSpacing.medium) {
                        ProgressView().controlSize(.small)
                        Text(assistant.isCancelling ? "Finishing cancelled request…" : "Preparing on-device suggestions…")
                            .font(StudioTypography.body)
                        Spacer(minLength: StudioSpacing.small)
                        Button(assistant.isCancelling ? "Cancelling…" : "Cancel Generation", action: assistant.cancel)
                            .buttonStyle(.glass)
                            .disabled(assistant.isCancelling)
                            .help(assistant.isCancelling
                                  ? "The request is finishing. You can still review a profile or use the guided checks."
                                  : "Request cancellation of optional advice. Profile choices stay available.")
                            .accessibilityIdentifier("setupAssistant.cancelAdvice")
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("setupAssistant.generating")
                } else {
                    Button("Generate On-Device Advice", systemImage: "sparkles") {
                        assistant.updateContext(context)
                        assistant.generateAdvice()
                    }
                    .buttonStyle(.glass)
                    .studioControlAvailability(adviceAvailability)
                    .accessibilityIdentifier("setupAssistant.generateAdvice")
                }

                if assistant.isCancelling {
                    Text("Profile review and the guided checks remain available. Another advice request can start after this one finishes.")
                        .font(StudioTypography.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("setupAssistant.cancellationStatus")
                }

                if let failure = assistant.failure {
                    Text(failure)
                        .font(StudioTypography.caption)
                        .foregroundStyle(StudioPalette.amber)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("setupAssistant.adviceFailure")
                }

                if let advice = assistant.advice {
                    Divider()
                    Text(advice.explanation)
                        .font(StudioTypography.body)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                        .accessibilityIdentifier("setupAssistant.advice")
                    ForEach(advice.nextOptionIDs, id: \.self) { optionID in
                        if let option = assistant.plan.options.first(where: { $0.id == optionID }) {
                            VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                                Label(option.title, systemImage: "arrow.right.circle")
                                    .font(StudioTypography.caption)
                                    .accessibilityIdentifier("setupAssistant.suggestion.\(option.id)")
                                nextStepAction(option, identifierPrefix: "setupAssistant.suggestion.action")
                            }
                            .accessibilityElement(children: .contain)
                        }
                    }
                }
            }
        } label: {
            Label("On-device advice", systemImage: "sparkles")
                .font(StudioTypography.groupTitle)
        }
    }

    private var footer: some View {
        VStack(alignment: .trailing, spacing: StudioSpacing.small) {
            if model.isPresentingCachedCatalog {
                Text(reviewAvailability.help)
                    .font(StudioTypography.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("Opens an unsaved, disabled draft")
                .font(StudioTypography.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: StudioSpacing.medium) {
                Button("Cancel") {
                    assistant.cancel()
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("setupAssistant.cancel")
                Spacer(minLength: StudioSpacing.small)
                Button("Review in Profile Editor", systemImage: "pencil") {
                    reviewDraft()
                }
                .buttonStyle(.glassProminent)
                .keyboardShortcut(.defaultAction)
                .studioControlAvailability(reviewAvailability)
                .accessibilityIdentifier("setupAssistant.reviewDraft")
            }
        }
        .padding(StudioSpacing.large)
    }

    private var adviceAvailability: StudioControlAvailability {
        guard selectedImage != nil else { return .disabled("Choose a library image before requesting advice.") }
        guard assistant.availability.isAvailable else { return .disabled(assistant.availability.detail) }
        return .enabled("Generate optional on-device suggestions for these choices. No profile is saved or enabled.")
    }

    private var reviewAvailability: StudioControlAvailability {
        guard !model.isPresentingCachedCatalog else {
            return .disabled("Wait for the catalog to load or refresh it in Boot Profiles before reviewing this draft.")
        }
        guard selectedImage != nil else { return .disabled("Choose an image from your library first.") }
        guard !profileName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .disabled("Enter a name for this profile.")
        }
        guard assistant.plan.canReviewDraft else {
            return .disabled("Review the image, firmware, and installation requirements above.")
        }
        return .enabled("Review an unsaved, disabled boot profile in the editor. You choose whether to save it.")
    }

    private func reviewDraft() {
        assistant.cancel()
        assistant.updateContext(context)
        guard reviewAvailability.isEnabled else { return }
        do {
            var draft = try assistant.plan.makeDisabledDraft(sortOrder: model.snapshot.profiles.count)
            draft.name = profileName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !draft.name.isEmpty else { return }
            draft.isEnabled = false
            draft.isDefault = false
            onReviewDraft(draft)
            dismiss()
        } catch {
            reviewFailure = error.localizedDescription
        }
    }

    private func openWorkflow(_ destination: StudioDestination) {
        assistant.cancel()
        onOpenWorkflow(destination)
        dismiss()
    }
}

private struct StudioSetupAssistantCheckRow: View {
    let title: String
    let detail: String
    let statusTitle: String
    let symbol: String
    let color: Color

    var body: some View {
        HStack(alignment: .top, spacing: StudioSpacing.medium) {
            Image(systemName: symbol)
                .foregroundStyle(color)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: StudioSpacing.xSmall) {
                Text(title).font(StudioTypography.groupTitle)
                Text(detail)
                    .font(StudioTypography.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(statusTitle). \(detail)")
    }
}

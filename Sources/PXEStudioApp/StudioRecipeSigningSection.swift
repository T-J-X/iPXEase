import PXECore
import SwiftUI

struct StudioRecipeSigningSection: View {
    @Bindable var workflow: StudioRecipeSigningWorkflow
    let export: () -> Void
    @State private var identitySelection: UUID?
    @State private var identityName = "My recipe signing key"
    @State private var pendingTrust: LocalRecipeSignedCandidate?
    @State private var pendingRevocation: LocalRecipeTrustApproval?

    var body: some View {
        Section("Local signing identity") {
            Text("Choose or create an Ed25519 signing key in your Keychain. Its private key stays on this Mac. Choosing a key does not approve a publisher or recipe.")
                .font(.caption).foregroundStyle(.secondary)
            Button("List Identities & Approvals", systemImage: "arrow.clockwise") {
                workflow.start(.refresh)
            }
            .studioControlAvailability(workflow.availability(for: .refresh))
            .accessibilityIdentifier("recipeAuthoring.signing.refresh")
            Picker("Public identity", selection: $identitySelection) {
                Text("Choose an identity").tag(Optional<UUID>.none)
                ForEach(workflow.identities, id: \.id) { identity in
                    Text(identity.name).tag(Optional(identity.id))
                }
            }
            .disabled(workflow.isBusy)
            .accessibilityIdentifier("recipeAuthoring.signing.identity")
            Button("Use Identity") {
                guard let identity = chosenIdentity else { return }
                workflow.start(.selectIdentity(identity.id, identity.revision))
            }
            .disabled(chosenIdentity == nil || workflow.isBusy)
            .help("Select this key for the recipe signing review.")
            .accessibilityIdentifier("recipeAuthoring.signing.select")
            TextField("New identity name", text: $identityName)
                .disabled(workflow.isBusy)
                .accessibilityIdentifier("recipeAuthoring.signing.identityName")
            Button("Create Local Identity") { workflow.start(.createIdentity(identityName)) }
                .studioControlAvailability(workflow.availability(for: .createIdentity(identityName)))
                .accessibilityIdentifier("recipeAuthoring.signing.create")
            if let identity = workflow.selectedIdentity {
                publicValue("Selected identity", identity.name)
                publicValue("Public key SHA-256", identity.publicKeyFingerprintSHA256)
            }
        }

        Section("Sign and review this exact recipe") {
            HStack {
                Button("Prepare Signing Review") { workflow.start(.prepareReview) }
                    .studioControlAvailability(workflow.availability(for: .prepareReview))
                    .accessibilityIdentifier("recipeAuthoring.signing.prepare")
                Button("Sign Reviewed Recipe") { workflow.start(.sign) }
                    .studioControlAvailability(workflow.availability(for: .sign))
                    .accessibilityIdentifier("recipeAuthoring.signing.sign")
            }
            if let review = workflow.review {
                publicValue("Recipe", "\(review.pack.packID) @ \(review.pack.version)")
                publicValue("Manifest SHA-256", review.manifestSHA256)
                publicValue("Predecessor", review.predecessor.map { "\($0.packID) @ \($0.version)" } ?? "New pack; no same-pack predecessor")
                publicValue("Signing key SHA-256", review.identity.publicKeyFingerprintSHA256)
                Text("Review uses recipe revision \(review.actionState.recipePackRevision) and approval revision \(review.actionState.trustRevision). Signing checks the current draft, key and revisions again.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let archiveSHA256 = workflow.archiveSHA256 {
                publicValue("Signed archive SHA-256", archiveSHA256)
                Button("Export Signed Pack…", action: export)
                    .disabled(workflow.isBusy)
                    .accessibilityIdentifier("recipeAuthoring.signing.export")
            }
            Text("The signature binds the canonical manifest, predecessor and inherited assets. It does not grant trust, install the pack, qualify media, or start PXE.")
                .font(.caption).foregroundStyle(.secondary)
        }

        Section("Approve, install and activate") {
            Text("Stop PXE before changing approvals or installed recipes. Approval applies only to the displayed signed archive and public key; installation leaves the pack inactive.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Trust This Exact Pack…") { pendingTrust = workflow.signedCandidate }
                    .studioControlAvailability(workflow.availability(for: .approveTrust))
                    .accessibilityIdentifier("recipeAuthoring.signing.trust")
                Button("Install Inactive") { workflow.start(.install) }
                    .studioControlAvailability(workflow.availability(for: .install))
                    .accessibilityIdentifier("recipeAuthoring.signing.install")
                Button("Activate") { workflow.start(.activate) }
                    .studioControlAvailability(workflow.availability(for: .activate))
                    .accessibilityIdentifier("recipeAuthoring.signing.activate")
            }
            if let approval = workflow.exactApproval {
                Label("This exact signed archive is approved", systemImage: "checkmark.shield")
                    .accessibilityIdentifier("recipeAuthoring.signing.approved")
                publicValue("Approved archive SHA-256", approval.archiveSHA256)
            }
            if let record = workflow.installedRecord {
                publicValue("Installed state", record.state.rawValue.capitalized)
            }
            Text("Custom recipes are experimental. Activation checks image readiness; boot, installation and Secure Boot still need separate testing. Roll Back in Settings restores the previous pack if its current trust allows it.")
                .font(.caption).foregroundStyle(.secondary)
        }

        Section("Recipe approval history") {
            if workflow.trust.approvals.isEmpty {
                Text("Use List Identities & Approvals to read current approval history. Signing alone never creates an approval.")
                    .foregroundStyle(.secondary)
            }
            ForEach(workflow.trust.approvals.sorted { $0.approvedAt > $1.approvedAt }) { approval in
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(approval.packID) @ \(approval.version.description)").font(.headline)
                    publicValue("Archive SHA-256", approval.archiveSHA256)
                    publicValue("Public key SHA-256", approval.publicKeyFingerprintSHA256)
                    if approval.isRevoked {
                        Label("Revoked", systemImage: "xmark.shield")
                        Button("Review for Trust Again…") { workflow.start(.reviewReapproval(approval.id)) }
                            .studioControlAvailability(workflow.availability(for: .reviewReapproval(approval.id)))
                            .accessibilityIdentifier("recipeAuthoring.signing.reapproveReview.\(approval.id.uuidString)")
                    } else {
                        Button("Revoke This Approval…", role: .destructive) { pendingRevocation = approval }
                            .studioControlAvailability(workflow.availability(for: .revokeTrust(approval.id)))
                            .accessibilityIdentifier("recipeAuthoring.signing.revoke.\(approval.id.uuidString)")
                    }
                }
                .padding(.vertical, 4)
            }
            if workflow.isBusy {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(workflow.isCancelling ? "Waiting for cancellation to finish…" : "Processing your recipe…")
                    Spacer()
                    Button("Cancel Operation") { workflow.cancel() }
                        .disabled(workflow.isCancelling)
                        .accessibilityIdentifier("recipeAuthoring.signing.cancel")
                }
            }
        }
        .confirmationDialog("Trust only this exact signed recipe?", isPresented: Binding(
            get: { pendingTrust != nil }, set: { if !$0 { pendingTrust = nil } }
        ), titleVisibility: .visible) {
            Button("Trust This Exact Signed Pack") {
                if let pendingTrust { workflow.approveReviewed(pendingTrust) }
                pendingTrust = nil
            }
            .accessibilityIdentifier("recipeAuthoring.signing.trustConfirm")
            Button("Cancel", role: .cancel) { pendingTrust = nil }
        } message: {
            if let pendingTrust {
                Text("\(pendingTrust.review.pack.packID) @ \(pendingTrust.review.pack.version.description)\nArchive SHA-256: \((try? LocalRecipeTrustArchiveIdentity.sha256(pendingTrust.archive)) ?? "Unavailable")\nPublic key SHA-256: \(pendingTrust.review.identity.publicKeyFingerprintSHA256)\nThis approves no other archive and does not install, activate, qualify media or start PXE.")
            }
        }
        .confirmationDialog("Revoke this exact recipe approval?", isPresented: Binding(
            get: { pendingRevocation != nil }, set: { if !$0 { pendingRevocation = nil } }
        ), titleVisibility: .visible) {
            Button("Revoke Approval", role: .destructive) {
                if let pendingRevocation { workflow.start(.revokeTrust(pendingRevocation.id)) }
                pendingRevocation = nil
            }
            .accessibilityIdentifier("recipeAuthoring.signing.revokeConfirm")
            Button("Cancel", role: .cancel) { pendingRevocation = nil }
        } message: {
            if let pendingRevocation {
                Text("\(pendingRevocation.packID) @ \(pendingRevocation.version.description)\nArchive SHA-256: \(pendingRevocation.archiveSHA256)\nThe server must be stopped. Revocation prevents new use of this archive; historical approval records and media are preserved.")
            }
        }
        .confirmationDialog("Trust this same installed archive again?", isPresented: Binding(
            get: { workflow.reapprovalReview != nil },
            set: { if !$0 { workflow.discardReapprovalReview() } }
        ), titleVisibility: .visible) {
            Button("Trust This Installed Archive Again") {
                if let review = workflow.reapprovalReview { workflow.reapproveReviewed(review) }
            }
            .disabled(workflow.reapprovalReview.map { !workflow.availability(for: .reapproveTrust($0)).isEnabled } ?? true)
            .accessibilityIdentifier("recipeAuthoring.signing.reapproveConfirm")
            Button("Cancel", role: .cancel) { workflow.discardReapprovalReview() }
        } message: {
            if let review = workflow.reapprovalReview {
                Text("\(review.approval.packID) @ \(review.approval.version.description)\nArchive SHA-256: \(review.approval.archiveSHA256)\nOriginal public key SHA-256: \(review.approval.publicKeyFingerprintSHA256)\nRecipe revision \(review.recipePackRevision), approval revision \(review.trustRevision). IPXease will verify the stored bytes and signature. No signing, replacement or predecessor change occurs. Stop PXE before confirming.")
            }
        }
    }

    private var chosenIdentity: LocalRecipeSigningIdentity? {
        workflow.identities.first { $0.id == identitySelection }
    }

    private func publicValue(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.caption.monospaced()).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

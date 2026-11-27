import BundleCore
import Foundation
import SwiftUI

@MainActor
struct RegisterSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var model: StudioModel
    @State private var baseline: ProfileScan?
    @State private var scanned: ProfileScan?
    @State private var accountCandidates: [String] = []
    @State private var characterCandidates: [String] = []
    @State private var accountID = ""
    @State private var characterID = ""
    @State private var characterName = ""
    @State private var accountLabel = ""
    @State private var problem: StudioText?
    @State private var waitingName = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            StudioHeading(title: model.t("Add Pilot"), subtitle: model.t("Link a pilot to their local account settings file."))
            if let scanned {
                selectionForm(scanned)
            } else if baseline != nil {
                labelBanner(model.t("Launch only the pilot you want with the Default profile. Log in, then quit the game and launcher. Come back here and click Compare."), icon: "person.crop.circle.badge.checkmark", color: StudioPalette.accent)
            } else {
                labelBanner(model.t("Start with all EVE clients and the launcher closed. Take a snapshot before launching, then compare it after quitting."), icon: "doc.on.doc", color: StudioPalette.accent)
                Button(model.t("Choose Files Manually")) { perform { self.scanned = try model.scan() } }
                    .disabled(!model.canWrite)
            }
            if let problem { labelBanner(model.text(problem), icon: "exclamationmark.circle", color: .orange) }
            Divider()
            HStack {
                Button(model.t("Cancel"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                if scanned != nil {
                    Button(model.t("Start Over")) { reset() }
                    Button(model.t("Confirm Pair")) {
                        perform {
                            try model.bind(characterID: characterID, accountID: accountID, name: characterName, accountLabel: accountLabel)
                            dismiss()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.canWrite || accountID.isEmpty || characterID.isEmpty)
                } else if let baseline {
                    Button(model.t("Compare")) { perform { try compare(baseline) } }
                        .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(!model.canWrite)
                } else {
                    Button(model.t("Take Pre-Launch Snapshot")) { perform { baseline = try model.scan() } }
                        .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(!model.canWrite)
                }
            }
        }
        .padding(24)
        .frame(width: 620)
        .onChange(of: accountID) { _, id in
            accountLabel = model.pilots.first(where: { $0.accountID == id })?.accountLabel ?? ""
        }
        .task(id: characterID) {
            characterName = model.pilot(characterID)?.name ?? ""
            waitingName = false
            let requestedID = characterID
            guard !requestedID.isEmpty, characterName.isEmpty, !model.demo else { return }
            waitingName = true
            let found = await EVECharacterService.name(id: requestedID)
            guard !Task.isCancelled, requestedID == characterID else { return }
            if let found, characterName.isEmpty { characterName = found }
            waitingName = false
        }
    }

    @ViewBuilder
    private func selectionForm(_ scan: ProfileScan) -> some View {
        if scan.accounts.isEmpty || scan.characters.isEmpty {
            labelBanner(model.t("No complete pair of regular files was found. Launch this pilot with Default at least once. Symbolic links are skipped."), icon: "doc.badge.ellipsis", color: .orange)
        } else if accountCandidates.count == 1 && characterCandidates.count == 1 {
            labelBanner(model.t("One changed pair was found. Check that it matches the correct pilot and account."), icon: "checkmark.circle", color: .green)
        } else if baseline != nil {
            labelBanner(model.t("No unique pair was found. Changed files are marked in the lists. If you are unsure, start over and launch only one pilot."), icon: "questionmark.circle", color: .orange)
        }
        Form {
            Picker(model.t("Account File"), selection: $accountID) {
                Text(model.t("Select…")).tag("")
                ForEach(scan.accounts.keys.sorted(), id: \.self) { id in
                    Text(row(.account, id: id, changed: accountCandidates.contains(id))).tag(id)
                }
            }
            Picker(model.t("Character File"), selection: $characterID) {
                Text(model.t("Select…")).tag("")
                ForEach(scan.characters.keys.sorted(), id: \.self) { id in
                    Text(row(.character, id: id, changed: characterCandidates.contains(id))).tag(id)
                }
            }
            HStack {
                TextField(model.t("Pilot Name"), text: $characterName, prompt: Text(model.t("Look up in ESI or enter manually")))
                if waitingName { ProgressView().controlSize(.small) }
            }
            TextField(model.t("Account Label"), text: $accountLabel, prompt: Text(model.t("Optional, e.g. Account A")))
        }
        if let current = model.pilot(characterID), current.accountID != accountID, !accountID.isEmpty {
            labelBanner(model.t("This pilot is already linked to account %@. Confirming replaces the local link.", current.accountID), icon: "arrow.triangle.swap", color: .orange)
        }
    }

    private func row(_ kind: SettingsKind, id: String, changed: Bool) -> String {
        let file = kind.filename(id: id)
        let linkedName = kind == .account ? model.pilots.first(where: { $0.accountID == id }).map(model.accountName) : model.pilot(id).map(model.pilotName)
        return [file, linkedName, changed ? model.t("changed") : nil].compactMap { $0 }.joined(separator: " · ")
    }

    private func compare(_ before: ProfileScan) throws {
        let after = try model.scan()
        accountCandidates = after.changedAccounts(since: before)
        characterCandidates = after.changedCharacters(since: before)
        if accountCandidates.count == 1 { accountID = accountCandidates[0] }
        if characterCandidates.count == 1 { characterID = characterCandidates[0] }
        if let known = model.pilot(characterID), accountID.isEmpty, after.accounts[known.accountID] != nil {
            accountID = known.accountID
        }
        scanned = after
    }

    private func reset() {
        baseline = nil
        scanned = nil
        accountCandidates = []
        characterCandidates = []
        accountID = ""
        characterID = ""
        problem = nil
    }

    private func perform(_ action: () throws -> Void) {
        problem = nil
        do { try action() } catch { problem = StudioError.message(for: error) }
    }
}

@MainActor
struct CaptureSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var model: StudioModel
    var initialPilot: String?
    @State private var pilotID = ""
    @State private var name = ""
    @State private var problem: StudioText?
    @FocusState private var focusName: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            StudioHeading(title: model.t("Save from Default"), subtitle: model.t("The snapshot is stored separately from the game."))
            Picker(model.t("Pilot"), selection: $pilotID) {
                Text(model.t("Select…")).tag("")
                ForEach(model.pilots) { pilot in Text("\(model.pilotName(pilot)) · \(model.accountName(pilot))").tag(pilot.id) }
            }
            TextField(model.t("Bundle Name"), text: $name, prompt: Text(model.t("e.g. MacBook")))
                .textFieldStyle(.roundedBorder)
                .focused($focusName)
            labelBanner(model.t("The bundle saves two files: account settings and pilot settings. Default stays unchanged."), icon: "square.stack", color: StudioPalette.accent)
            if let problem { labelBanner(model.text(problem), icon: "exclamationmark.circle", color: .orange) }
            Divider()
            HStack {
                Button(model.t("Cancel"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(model.t("Save")) {
                    guard let pilot = model.pilot(pilotID) else { return }
                    do {
                        try model.capture(name, pilot: pilot)
                        dismiss()
                    } catch { problem = StudioError.message(for: error) }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!model.canWrite || pilotID.isEmpty || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(24)
        .frame(width: 510)
        .onAppear {
            pilotID = initialPilot ?? (model.pilots.count == 1 ? model.pilots[0].id : "")
            focusName = true
        }
    }
}

@MainActor
struct ApplySheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var model: StudioModel
    let bundle: BundleSnapshot
    var initialTarget: String?
    @State private var pilotID = ""
    @State private var problem: StudioText?

    private var pilot: Pilot? { model.pilot(pilotID) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            StudioHeading(title: model.t("Apply to Default"), subtitle: model.t("Check whose settings will be replaced."))
            Picker(model.t("Destination Pilot"), selection: $pilotID) {
                Text(model.t("Select…")).tag("")
                ForEach(model.pilots) { p in Text("\(model.pilotName(p)) · \(model.accountName(p))").tag(p.id) }
            }
            TransferDiagram(model: model, bundle: bundle, target: pilot)
            if let pilot { scopeNotice(model: model, pilot: pilot) }
            labelBanner(model.t("A backup is created first. After applying, launch this pilot with the Default profile as usual."), icon: "externaldrive.badge.checkmark", color: .green)
            if let problem { labelBanner(model.text(problem), icon: "exclamationmark.circle", color: .orange) }
            Divider()
            HStack {
                Button(model.t("Cancel"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(model.t("Apply")) {
                    guard let pilot else { return }
                    do {
                        try model.apply(bundle, to: pilot)
                        dismiss()
                    } catch { problem = StudioError.message(for: error) }
                }
                .buttonStyle(.borderedProminent)
                .disabled(!model.canWrite || pilot == nil)
            }
        }
        .padding(24)
        .frame(width: 685)
        .onAppear { pilotID = initialTarget ?? "" }
    }
}

@MainActor
struct RestoreSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var model: StudioModel
    let operation: ProfileOperation
    @State private var problem: StudioText?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            StudioHeading(title: model.t("Restore Settings"), subtitle: model.t("Return to the state before the selected operation."))
            HStack(spacing: 10) {
                PilotPortrait(pilot: operation.target, cache: model.portraitCache, size: 42, demo: model.demo)
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.pilotName(operation.target)).font(.headline)
                    Text(model.t("“%@” · %@", operation.bundleName, model.date(operation.date)))
                        .foregroundStyle(.secondary)
                }
            }
            scopeNotice(model: model, pilot: operation.target)
            labelBanner(model.t("Newer settings will be replaced. The app also backs them up, so you can undo this restore from history."), icon: "clock.arrow.circlepath", color: StudioPalette.accent)
            if let problem { labelBanner(model.text(problem), icon: "exclamationmark.circle", color: .orange) }
            Divider()
            HStack {
                Button(model.t("Cancel"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(model.t("Restore")) {
                    do {
                        try model.restore(operation)
                        dismiss()
                    } catch { problem = StudioError.message(for: error) }
                }
                .buttonStyle(.borderedProminent)
                .disabled(!model.canWrite)
            }
        }
        .padding(24)
        .frame(width: 575)
    }
}

@MainActor
private func scopeNotice(model: StudioModel, pilot: Pilot) -> some View {
    let siblings = model.siblings(of: pilot).map(model.pilotName)
    let scope = model.t("Account settings affect every pilot on “%@” in Default. Only %@ gets a new character file.", model.accountName(pilot), model.pilotName(pilot))
    let known = siblings.isEmpty ? "" : " " + model.t("Other linked pilots: %@.", siblings.joined(separator: ", "))
    return labelBanner(scope + known, icon: "person.2.fill", color: StudioPalette.account)
}

@MainActor
private struct TransferDiagram: View {
    @ObservedObject var model: StudioModel
    let bundle: BundleSnapshot
    let target: Pilot?

    var body: some View {
        HStack(spacing: 8) {
            node(title: model.t("SOURCE"), name: model.pilotName(bundle.source), pilot: bundle.source, icon: nil,
                 account: model.accountName(bundle.source), character: model.t("Pilot File"))
            arrow
            node(title: model.t("BUNDLE"), name: bundle.name, pilot: nil, icon: "square.stack",
                 account: model.t("Account Copy"), character: model.t("Pilot Copy"), highlighted: true)
            arrow
            node(title: "DEFAULT", name: target.map(model.pilotName) ?? model.t("Select a Pilot"), pilot: target, icon: "person.crop.circle",
                 account: target.map(model.accountName) ?? model.t("Account File"), character: model.t("Pilot File"))
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(model.t("Transfer diagram: source, bundle, destination"))
    }

    private var arrow: some View {
        Image(systemName: "arrow.right").foregroundStyle(.secondary).accessibilityHidden(true)
    }

    private func node(title: String, name: String, pilot: Pilot?, icon: String?, account: String, character: String, highlighted: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                if let pilot {
                    PilotPortrait(pilot: pilot, cache: model.portraitCache, size: 25, demo: model.demo)
                } else if let icon {
                    Image(systemName: icon).foregroundStyle(StudioPalette.accent).frame(width: 25, height: 25)
                }
                Text(name).font(.subheadline.weight(.semibold)).lineLimit(1).help(name)
            }
            lane(account, icon: "person.2.fill", color: StudioPalette.account)
            lane(character, icon: "person.fill", color: StudioPalette.accent)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(StudioPalette.card, in: RoundedRectangle(cornerRadius: 11))
        .overlay {
            RoundedRectangle(cornerRadius: 11)
                .strokeBorder(highlighted ? StudioPalette.accent.opacity(0.8) : StudioPalette.hairline, lineWidth: 1)
        }
    }

    private func lane(_ title: String, icon: String, color: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).foregroundStyle(color)
            Text(title).lineLimit(1)
        }
        .font(.caption)
        .padding(.vertical, 5).padding(.horizontal, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 5))
    }
}

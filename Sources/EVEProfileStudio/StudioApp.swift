import AppKit
import BundleCore
import Combine
import Foundation
import SwiftUI

@main
@MainActor
struct EVEProfileStudioApp: App {
    @StateObject private var model = StudioModel()

    var body: some Scene {
        Window("EVE Profile Studio", id: "studio") {
            StudioView(model: model)
                .environment(\.locale, model.language.locale)
                .frame(minWidth: 900, minHeight: 580)
        }
        .defaultSize(width: 1090, height: 730)
        .commands {
            CommandGroup(after: .appInfo) {
                Menu(model.t("Language")) {
                    ForEach(StudioLanguagePreference.allCases) { choice in
                        Button {
                            model.languagePreference = choice
                        } label: {
                            if choice == model.languagePreference {
                                Label(languageName(choice), systemImage: "checkmark")
                            } else {
                                Text(languageName(choice))
                            }
                        }
                    }
                }
            }
            CommandGroup(after: .newItem) {
                Button(model.t("Connect Default Folder…"), action: model.chooseProfile)
                    .keyboardShortcut("o", modifiers: [.command])
                    .disabled(model.demo)
                Button(model.t("Add Pilot…")) { model.panel = .register }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                    .disabled(!model.canWrite || model.demo)
            }
        }
    }

    private func languageName(_ preference: StudioLanguagePreference) -> String {
        switch preference {
        case .system: return model.t("System Language")
        case .english: return "English"
        case .russian: return StudioText("Russian").translated(in: .russian)
        }
    }
}

enum StudioPalette {
    static let accent = Color(red: 0.12, green: 0.58, blue: 0.56)
    static let account = Color(red: 0.61, green: 0.43, blue: 0.82)
    static let hairline = Color.primary.opacity(0.11)
    static let card = Color(nsColor: .controlBackgroundColor)
}

@MainActor
struct StudioView: View {
    @ObservedObject var model: StudioModel
    private let timer = Timer.publish(every: 3, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationSplitView {
            List(selection: $model.route) {
                Section(model.t("Storage")) {
                    Label(model.t("Library"), systemImage: "square.stack").tag(Route.library)
                    Label(model.t("History & Restore"), systemImage: "clock.arrow.circlepath").tag(Route.history)
                }
                ForEach(model.accountGroups, id: \.firstAccountID) { group in
                    Section(group.first.map(model.accountName) ?? model.t("Account")) {
                        ForEach(group) { pilot in
                            HStack(spacing: 8) {
                                PilotPortrait(pilot: pilot, cache: model.portraitCache, size: 24, demo: model.demo)
                                Text(model.pilotName(pilot)).lineLimit(1)
                            }
                            .tag(Route.pilot(pilot.id))
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    if !model.demo {
                        Button { model.panel = .register } label: { Label(model.t("Add Pilot"), systemImage: "person.badge.plus") }
                            .disabled(!model.canWrite)
                        Button(action: model.chooseProfile) {
                            Label(model.profileReady ? model.t("Default Folder…") : model.t("Connect Default…"), systemImage: "folder")
                        }
                    }
                    Button(action: model.openStorage) { Label(model.t("Data Folder"), systemImage: "externaldrive") }
                }
                .buttonStyle(.borderless)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(.bar)
            }
            .navigationSplitViewColumnWidth(min: 205, ideal: 235, max: 310)
        } detail: {
            VStack(spacing: 0) {
                statusBar
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        if model.pending { recovery }
                        switch model.route ?? .library {
                        case .library: library
                        case .pilot(let id):
                            if let pilot = model.pilot(id) { pilotDetail(pilot) } else { library }
                        case .history: timeline
                        }
                    }
                    .frame(maxWidth: 1050, alignment: .leading)
                    .padding(28)
                    .frame(maxWidth: .infinity, alignment: .center)
                }
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .tint(StudioPalette.accent)
        .onReceive(timer) { _ in model.refreshStatus() }
        .sheet(item: $model.panel) { panel in
            switch panel {
            case .register:
                RegisterSheet(model: model)
            case .capture(let id):
                CaptureSheet(model: model, initialPilot: id)
            case .apply(let bundleID, let pilotID):
                if let bundle = model.bundle(bundleID) { ApplySheet(model: model, bundle: bundle, initialTarget: pilotID) }
            case .restore(let operationID):
                if let operation = model.operation(operationID) { RestoreSheet(model: model, operation: operation) }
            }
        }
        .alert("EVE Profile Studio", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button(model.t("OK"), role: .cancel) { model.error = nil }
        } message: {
            Text(model.error.map(model.text) ?? "")
        }
    }

    private var statusBar: some View {
        HStack(spacing: 12) {
            Label(model.demo ? model.t("Demo · separate files") : "Tranquility / Default", systemImage: "folder.fill")
                .font(.callout.weight(.semibold))
                .foregroundStyle(model.profileReady ? Color.primary : Color.secondary)
            Spacer()
            Circle().fill(model.status == .idle ? Color.green : Color.orange).frame(width: 7, height: 7)
            Text(statusText).font(.caption).foregroundStyle(.secondary)
            Button { model.refreshStatus() } label: { Image(systemName: "arrow.clockwise") }
                .buttonStyle(.borderless)
                .help(model.t("Refresh EVE status"))
        }
        .padding(.horizontal, 24).padding(.vertical, 10)
        .background(.bar)
    }

    private var statusText: String {
        switch model.status {
        case .idle: return model.t("EVE is closed")
        case .running: return model.t("Quit EVE and the launcher")
        case .unknown: return model.t("EVE process status unknown")
        }
    }

    @ViewBuilder
    private var library: some View {
        HStack(alignment: .top) {
            StudioHeading(title: model.t("Library"), subtitle: model.t("Named snapshots of account and pilot settings."))
            Spacer()
            Button { model.panel = .capture(nil) } label: { Label(model.t("Save from Default"), systemImage: "plus") }
                .buttonStyle(.borderedProminent)
                .disabled(!model.canWrite || model.pilots.isEmpty)
        }
        if let toast = model.toast { labelBanner(model.text(toast), icon: "checkmark.circle.fill", color: .green) }
        if !model.profileReady {
            setupCard(icon: "folder.badge.plus", title: model.t("Connect Your Settings Folder"), detail: model.t("Choose settings_Default for Tranquility. The app does not change launcher settings."), button: model.t("Connect Default…"), action: model.chooseProfile)
        } else if model.pilots.isEmpty {
            setupCard(icon: "person.crop.rectangle.stack", title: model.t("Add Your First Pilot"), detail: model.t("The setup compares files before and after a single EVE session and suggests a pilot and account to link."), button: model.t("Add Pilot…"), enabled: model.canWrite) { model.panel = .register }
        } else if model.bundles.isEmpty {
            setupCard(icon: "square.stack", title: model.t("Save Your First Bundle"), detail: model.t("Choose a configured pilot and give the bundle a name, such as MacBook or External Display."), button: model.t("Save from Default"), enabled: model.canWrite) { model.panel = .capture(nil) }
        }
        bundleGrid(target: nil)
    }

    @ViewBuilder
    private func pilotDetail(_ pilot: Pilot) -> some View {
        HStack(spacing: 16) {
            PilotPortrait(pilot: pilot, cache: model.portraitCache, size: 68, demo: model.demo)
            StudioHeading(title: model.pilotName(pilot), subtitle: "\(model.accountName(pilot))  ·  Tranquility / Default")
            Spacer()
            Button { model.panel = .capture(pilot.id) } label: { Label(model.t("Save from Default"), systemImage: "plus") }
                .buttonStyle(.borderedProminent)
                .disabled(!model.canWrite)
        }
        if let toast = model.toast { labelBanner(model.text(toast), icon: "checkmark.circle.fill", color: .green) }
        if let op = model.latestOperation(for: pilot) {
            labelBanner(op.kind == .apply ? model.t("Last applied: “%@”", op.bundleName) : model.t("Last action: restored settings"), icon: "clock", color: StudioPalette.accent)
        } else {
            labelBanner(model.t("This app has not changed Default for this pilot yet."), icon: "info.circle", color: .secondary)
        }
        VStack(alignment: .leading, spacing: 6) {
            Text(model.t("Apply a Bundle")).font(.title2.weight(.semibold))
            Text(model.t("This changes the file for %@ and the shared file for %@.", model.pilotName(pilot), model.accountName(pilot))).foregroundStyle(.secondary)
        }
        if model.bundles.isEmpty { Text(model.t("Save a pilot’s settings as a bundle first.")).foregroundStyle(.secondary) }
        bundleGrid(target: pilot)
    }

    private func bundleGrid(target: Pilot?) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 222, maximum: 360), spacing: 14, alignment: .top)], alignment: .leading, spacing: 14) {
            ForEach(model.bundles) { bundle in
                VStack(alignment: .leading, spacing: 14) {
                    Image(systemName: iconForBundle(bundle.name))
                        .font(.system(size: 24, weight: .medium))
                        .foregroundStyle(StudioPalette.accent)
                        .frame(width: 46, height: 46)
                        .background(StudioPalette.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                    Text(bundle.name).font(.title3.weight(.semibold)).lineLimit(2)
                        .help(bundle.name)
                    HStack(spacing: 8) {
                        PilotPortrait(pilot: bundle.source, cache: model.portraitCache, size: 28, demo: model.demo)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.pilotName(model.pilot(bundle.source.id) ?? bundle.source)).lineLimit(1).font(.subheadline)
                            Text(model.date(bundle.createdAt))
                                .font(.caption2).lineLimit(1).foregroundStyle(.secondary)
                        }
                    }
                    HStack(spacing: 6) {
                        ScopePill(title: model.t("Account"), icon: "person.2.fill", color: StudioPalette.account)
                        ScopePill(title: model.t("Pilot"), icon: "person.fill", color: StudioPalette.accent)
                    }
                    Button { model.panel = .apply(bundle.id, target?.id) } label: {
                        Label(model.t("Apply to Default…"), systemImage: "arrow.down.to.line")
                    }
                    .disabled(!model.canWrite || model.pilots.isEmpty)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .studioCard()
            }
        }
    }

    @ViewBuilder
    private var timeline: some View {
        StudioHeading(title: model.t("History & Restore"), subtitle: model.t("Each operation backs up the destination’s previous files."))
        if let toast = model.toast { labelBanner(model.text(toast), icon: "checkmark.circle.fill", color: .green) }
        if model.history.isEmpty {
            labelBanner(model.t("Your first backup will appear here after a transfer."), icon: "clock", color: .secondary)
        }
        ForEach(model.history) { op in
            HStack(spacing: 14) {
                PilotPortrait(pilot: op.target, cache: model.portraitCache, size: 36, demo: model.demo)
                VStack(alignment: .leading, spacing: 4) {
                    Text(op.kind == .apply ? model.t("Applied “%@”", op.bundleName) : model.t("Restored settings from before “%@”", op.bundleName))
                        .font(.headline).lineLimit(2)
                    Text("\(model.pilotName(op.target)) · \(model.accountName(op.target))")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Text(model.date(op.date))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(model.t("Restore…")) { model.panel = .restore(op.id) }
                    .disabled(!model.canWrite || op.profilePath != model.catalog.profilePath)
            }
            .padding(13).studioCard()
        }
    }

    private var recovery: some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(model.t("A Write Was Interrupted"), systemImage: "exclamationmark.shield").font(.headline)
            Text(model.t("Do not launch EVE until recovery is complete. If the files have changed, the app will not overwrite them automatically."))
                .foregroundStyle(.secondary)
            HStack {
                Button(model.t("Recover Files"), action: model.recover).disabled(model.status != .idle || !model.profileReady)
                Button(model.t("Export Backup…"), action: model.exportRecovery)
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }

    private func setupCard(icon: String, title: String, detail: String, button: String, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: icon).font(.headline)
            Text(detail).foregroundStyle(.secondary)
            Button(button, action: action).disabled(!enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16).studioCard()
    }

    private func iconForBundle(_ name: String) -> String {
        let key = name.lowercased()
        if key.contains("book") { return "laptopcomputer" }
        if key.contains("display") || key.contains("monitor") { return "display" }
        return "square.stack"
    }
}

private extension Array where Element == Pilot {
    var firstAccountID: String { first?.accountID ?? "" }
}

struct StudioHeading: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.largeTitle.weight(.semibold)).accessibilityAddTraits(.isHeader)
            Text(subtitle).font(.callout).foregroundStyle(.secondary)
        }
    }
}

struct PilotPortrait: View {
    let pilot: Pilot
    let cache: URL
    let size: CGFloat
    let demo: Bool
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.23)
                .fill(StudioPalette.accent.opacity(0.14))
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Text(initials).font(.system(size: size * 0.32, weight: .semibold, design: .rounded))
                    .foregroundStyle(StudioPalette.accent)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.23))
        .accessibilityHidden(true)
        .task(id: pilot.id) {
            image = nil
            let bytes: Data?
            if demo {
                bytes = StudioDemo.portraitData(characterID: pilot.id)
            } else {
                bytes = await EVECharacterService.portrait(id: pilot.id, cache: cache)
            }
            guard let bytes, !Task.isCancelled else { return }
            image = NSImage(data: bytes)
        }
    }

    private var initials: String {
        pilot.name.isEmpty ? "?" : pilot.name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
    }
}

struct ScopePill: View {
    let title: String
    let icon: String
    let color: Color

    var body: some View {
        Label(title, systemImage: icon)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 7).padding(.vertical, 4)
            .background(color.opacity(0.13), in: Capsule())
            .lineLimit(1)
    }
}

func labelBanner(_ text: String, icon: String, color: Color) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
        Image(systemName: icon).foregroundStyle(color)
        Text(text).font(.callout).textSelection(.enabled)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(10)
    .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 9))
}

extension View {
    func studioCard() -> some View {
        background(StudioPalette.card, in: RoundedRectangle(cornerRadius: 13))
            .overlay { RoundedRectangle(cornerRadius: 13).strokeBorder(StudioPalette.hairline, lineWidth: 1) }
    }
}

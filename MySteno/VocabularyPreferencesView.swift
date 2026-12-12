import SwiftUI

struct VocabularyPreferencesView: View {
    @Environment(MyStenoModel.self) private var model
    @State private var newTerm = ""
    @State private var filter = ""
    @State private var confirmsClear = false

    private var store: VocabularyStore { model.vocabulary }

    var body: some View {
        Form {
            Section {
                Toggle("Use my vocabulary", isOn: Binding(
                    get: { store.isEnabled },
                    set: { store.setEnabled($0) }
                ))
                .disabled(model.jobsAreRunning)

                if store.isEnabled {
                    modelStatus
                }

                Text("MySteno listens for the names and terms you use and spells them your way. Everything stays on this Mac: it keeps only the terms, never transcripts or file contents. Turning this on downloads a 100 MB helper model.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let error = store.errorMessage {
                    HStack(alignment: .top) {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                        Spacer()
                        Button("Clear") { store.clearError() }
                            .font(.caption)
                    }
                }
            }

            Section("Built-in terms") {
                ForEach(VocabularyPack.allCases) { pack in
                    Toggle(isOn: Binding(
                        get: { store.document.enabledPacks.contains(pack) },
                        set: { store.setPack(pack, enabled: $0) }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(pack.displayName)
                            Text(pack.detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Section("Learn from project folders") {
                ForEach(store.document.projects) { project in
                    projectRow(project)
                }
                HStack {
                    Button("Add Folder…") { store.addProject() }
                    Button("Rescan All") { store.rescanAllProjects() }
                        .disabled(store.document.projects.isEmpty || !store.scanningProjectIDs.isEmpty)
                }
                Text("MySteno reads code, manifests, and notes in these folders to learn product, library, and type names, and rescans them every few hours.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Your terms") {
                HStack {
                    TextField("Add a word or name", text: $newTerm)
                        .onSubmit(addTerm)
                    Button("Add", action: addTerm)
                        .disabled(newTerm.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if store.document.entries.count > 8 {
                    TextField("Filter", text: $filter)
                }
                ForEach(filteredEntries) { entry in
                    entryRow(entry)
                }
                if store.document.entries.isEmpty {
                    Text("Add terms here, or fix a transcript with Transcript History → Correct Transcript… and MySteno learns from the fix.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if !store.blockedTerms.isEmpty {
                Section("Removed terms") {
                    ForEach(store.blockedTerms, id: \.self) { term in
                        HStack {
                            Text(term)
                            Spacer()
                            Button("Restore") { store.unblockTerm(term) }
                                .font(.caption)
                        }
                    }
                    Text("MySteno will not learn these again from projects or built-in terms.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Button("Forget Learned Vocabulary…", role: .destructive) {
                    confirmsClear = true
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Forget learned vocabulary?", isPresented: $confirmsClear, titleVisibility: .visible) {
            Button("Forget", role: .destructive) { store.clearLearned() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Corrections, usage history, and terms learned from project folders are removed. Terms you added yourself and your folders stay.")
        }
    }

    private var filteredEntries: [VocabularyEntry] {
        let query = filter.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return store.userEntries }
        return store.userEntries.filter {
            $0.text.localizedCaseInsensitiveContains(query)
                || $0.aliases.contains { $0.localizedCaseInsensitiveContains(query) }
        }
    }

    @ViewBuilder
    private var modelStatus: some View {
        HStack {
            Text("Vocabulary model")
            Spacer()
            if case .downloading(let progress) = store.modelState {
                ProgressView(value: progress)
                    .frame(width: 90)
            } else {
                Text(store.modelState.label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if case .failed = store.modelState {
                Button("Retry") { Task { await store.prepareModel() } }
            } else if store.modelState == .notInstalled || store.modelState == .installed {
                Button("Load") { Task { await store.prepareModel() } }
            }
        }
    }

    private func projectRow(_ project: VocabularyProject) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(project.displayPath)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Group {
                    if store.scanningProjectIDs.contains(project.id) {
                        Text("Scanning…")
                    } else if let error = project.scanError {
                        Text(error).foregroundStyle(.red)
                    } else if let date = project.lastScannedAt {
                        Text("\(project.terms.count) terms · scanned \(date.formatted(.relative(presentation: .named)))")
                    } else {
                        Text("Not scanned yet")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                if !project.terms.isEmpty {
                    Text(project.terms.sorted { $0.value > $1.value }.prefix(12).map(\.key).joined(separator: ", "))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(2)
                }
            }
            Spacer()
            Button("Rescan") { store.scan(project.id) }
                .disabled(store.scanningProjectIDs.contains(project.id))
            Button("Remove") { store.removeProject(project) }
        }
    }

    private func entryRow(_ entry: VocabularyEntry) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(entry.text)
                    Text(entry.origin.label)
                        .font(.caption2)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(.quaternary, in: Capsule())
                }
                if !entry.aliases.isEmpty {
                    Text("Heard as: \(entry.aliases.joined(separator: ", "))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button("Remove") { store.removeEntry(entry) }
                .font(.caption)
        }
    }

    private func addTerm() {
        if store.addTerm(newTerm) {
            newTerm = ""
        }
    }
}

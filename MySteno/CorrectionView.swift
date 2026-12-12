import SwiftUI

enum CorrectionWindow {
    static let id = "correct-transcript"
}
How are you doing?
struct CorrectionView: View {
    @Environment(MyStenoModel.self) private var model
    @State private var selectedID: TranscriptEntry.ID?
    @State private var original = ""
    @State private var draft = ""
    @State private var corrections: [LearnedCorrection] = []
    @State private var excluded = Set<String>()
    @State private var resultMessage: String?
    @State private var resultIsError = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if model.transcriptHistory.isEmpty {
                ContentUnavailableView(
                    "No Transcripts",
                    systemImage: "text.badge.checkmark",
                    description: Text("Dictate something first. Recent transcripts appear here so you can fix them.")
                )
            } else {
                editor
            }
        }
        .padding(20)
        .frame(width: 560, height: 480)
        .onAppear(perform: selectNewest)
        .onChange(of: model.transcriptHistory.map(\.id)) { _, ids in
            if let selectedID, !ids.contains(selectedID) { selectNewest() }
        }
        .task(id: draft) {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            corrections = draft == original
                ? []
                : model.vocabulary.corrections(heard: original, corrected: draft)
        }
    }

    @ViewBuilder
    private var editor: some View {
        Picker("Transcript", selection: Binding(
            get: { selectedID },
            set: { id in select(model.transcriptHistory.first { $0.id == id }) }
        )) {
            ForEach(model.transcriptHistory) { entry in
                Text(model.transcriptHistoryLabel(for: entry.text)).tag(Optional(entry.id))
            }
        }

        Text("Fix any misheard words below. MySteno learns names and terms from your fixes and uses them in future dictation.")
            .font(.caption)
            .foregroundStyle(.secondary)

        TextEditor(text: $draft)
            .font(.body)
            .frame(minHeight: 140)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))

        learnedList

        HStack {
            if let resultMessage {
                Text(resultMessage)
                    .font(.caption)
                    .foregroundStyle(resultIsError ? .red : .secondary)
            }
            Spacer()
            Button("Copy") {
                model.copyTranscript(draft.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            .disabled(trimmedDraft.isEmpty)
            Button("Save Correction", action: save)
                .keyboardShortcut(.defaultAction)
                .disabled(selectedID == nil || draft == original || trimmedDraft.isEmpty)
        }
    }

    @ViewBuilder
    private var learnedList: some View {
        if !corrections.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("MySteno will learn")
                    .font(.callout.weight(.medium))
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(corrections) { correction in
                            correctionRow(correction)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 120)
                if !model.vocabulary.isEnabled {
                    Text("Vocabulary is off. Turn it on in Preferences → Vocabulary to use what MySteno learns.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
        }
    }

    private func correctionRow(_ correction: LearnedCorrection) -> some View {
        HStack(spacing: 6) {
            if correction.isLearnable {
                Toggle(isOn: Binding(
                    get: { !excluded.contains(correction.id) },
                    set: { include in
                        if include { excluded.remove(correction.id) } else { excluded.insert(correction.id) }
                    }
                )) {
                    Text("“\(correction.heard)” → “\(correction.corrected)”")
                }
                .toggleStyle(.checkbox)
            } else {
                Text("“\(correction.heard)” → “\(correction.corrected)”")
                    .foregroundStyle(.secondary)
                Text("ordinary words, not learned")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private var trimmedDraft: String {
        draft.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func selectNewest() {
        select(model.transcriptHistory.first)
    }

    private func select(_ entry: TranscriptEntry?) {
        selectedID = entry?.id
        original = entry?.text ?? ""
        draft = original
        corrections = []
        excluded = []
        resultMessage = nil
    }

    private func save() {
        guard let selectedID else { return }
        let current = model.vocabulary.corrections(heard: original, corrected: draft)
        let chosen = current.filter { $0.isLearnable && !excluded.contains($0.id) }
        guard model.replaceTranscript(selectedID, with: draft) else {
            resultIsError = true
            resultMessage = "This transcript is no longer in your history."
            return
        }
        model.vocabulary.clearError()
        let learned = model.vocabulary.learn(chosen)
        original = trimmedDraft
        draft = original
        corrections = []
        excluded = []
        if let error = model.vocabulary.errorMessage {
            resultIsError = true
            resultMessage = error
        } else if learned < chosen.count {
            resultIsError = true
            resultMessage = "Saved. \(chosen.count - learned) of the terms could not be learned because they are too long."
        } else {
            resultIsError = false
            resultMessage = learned == 0
                ? "Saved."
                : "Saved. Learned \(learned) \(learned == 1 ? "term" : "terms")."
        }
    }
}



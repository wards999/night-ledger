import AppKit
import SwiftUI
import SleepCore
import UniformTypeIdentifiers

struct ReportRequest: Identifiable {
    let id = UUID()
    let cards: [SleepCard]
    let changes: [SleepCard.ID: [SettingsDiary.Note]]
}

/// Shows the whole report before it goes anywhere, because it can name apps on this Mac.
struct ReportSheet: View {
    let cards: [SleepCard]
    let usual: [Int: Usual]
    let changes: [SleepCard.ID: [SettingsDiary.Note]]
    let advice: (Night) -> [Suggestion]
    @State private var format = ReportFormat.plainText
    @State private var isSaving = false
    @State private var status: String?
    @Environment(\.dismiss) private var dismiss

    private var text: String { ReportWriter(format: format).write(cards, usual: usual, changes: changes, advice: advice) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Sleep report").font(.title3.weight(.semibold))
                Spacer()
                Picker("Format", selection: $format) {
                    ForEach(ReportFormat.allCases) { Text($0.rawValue).tag($0) }
                }
                .fixedSize()
            }
            ScrollView {
                Text(text).font(.body.monospaced()).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(10)
            }
            .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 8))
            Text("Reports can include the names of apps on your Mac.").font(.callout).foregroundStyle(.secondary)
            HStack {
                if let status { Text(status).foregroundStyle(.secondary) }
                Spacer()
                Button("Close", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    status = NSPasteboard.general.setString(text, forType: .string) ? "Copied" : "Couldn't copy"
                }
                Button("Save…") { isSaving = true }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 640, height: 520)
        .fileExporter(isPresented: $isSaving, document: ReportFile(text: text),
                      contentType: format == .markdown ? .markdown : .plainText,
                      defaultFilename: "Sleep report.\(format.fileExtension)") { result in
            switch result {
            case .success: status = "Saved"
            case .failure(let error): status = "Couldn't save: \(error.localizedDescription)"
            }
        }
    }
}

extension UTType {
    static let markdown = UTType("net.daringfireball.markdown") ?? .plainText
}

private struct ReportFile: FileDocument {
    static let readableContentTypes: [UTType] = [.plainText, .markdown]
    let text: String

    init(text: String) { self.text = text }
    init(configuration: ReadConfiguration) throws {
        text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self)
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

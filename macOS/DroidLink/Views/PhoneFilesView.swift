import SwiftUI

/// Lists files on the phone and copies them in both directions.
struct PhoneFilesView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var model: FilesViewModel
    let serial: String
    @State private var selection: Set<String> = []
    @State private var isChoosing = false

    var body: some View {
        VStack(spacing: 0) {
            Picker("Folder", selection: $model.folder) {
                ForEach(PhoneFolder.allCases) { Text($0.title).tag($0) }
            }
            .padding(16)

            List(model.files, id: \.self, selection: $selection) { name in
                Label(name, systemImage: "doc").lineLimit(1).truncationMode(.middle)
            }
            .overlay {
                if model.isLoading {
                    ProgressView()
                } else if model.files.isEmpty {
                    ContentUnavailableView("No Files", systemImage: "folder")
                }
            }

            Divider()
            HStack {
                if let progress = model.progress {
                    ProgressView().controlSize(.small)
                    Text(progress)
                } else if let result = model.result {
                    Text(result).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .font(.callout)
            .frame(height: 20)
            .padding(.horizontal, 16)
            .padding(.top, 12)

            HStack {
                Button("Send Files…") { isChoosing = true }
                    .help("Copies files to the phone's Downloads folder")
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save to Mac") {
                    let names = model.files.filter(selection.contains)
                    Task { await model.receive(names, from: serial) }
                }
                .buttonStyle(.borderedProminent)
                .disabled(selection.isEmpty)
            }
            .disabled(model.progress != nil)
            .padding(16)
        }
        .frame(width: 440, height: 480)
        .task(id: model.folder) {
            selection = []
            await model.load(from: serial)
        }
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            Task {
                await model.send(urls, to: serial)
                await model.load(from: serial)
            }
        }
        .alert("Something went wrong", isPresented: .init(
            get: { model.error != nil }, set: { if !$0 { model.error = nil } }
        )) {
            Button("OK") {}
        } message: {
            Text(model.error ?? "")
        }
    }
}

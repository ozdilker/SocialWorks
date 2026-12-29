import SwiftUI
import SwiftData
import SWCore

/// Müşteri sayfası açma (`client` nil) ve düzenleme.
struct ClientEditorView: View {
    let client: Client?
    var onSave: (Client) -> Void = { _ in }

    @Environment(\.modelContext) private var context
    @Environment(BackendStore.self) private var backend
    @Environment(\.dismiss) private var dismiss
    @Query private var clients: [Client]
    @State private var name = ""
    @State private var color = ClientColor.blue
    @State private var errorMessage: String?
    @State private var isSaving = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Müşteri adı", text: $name)
                        .onSubmit(save)
                    LabeledContent("Renk") {
                        HStack(spacing: 8) {
                            ForEach(ClientColor.allCases) { c in
                                Button { color = c } label: {
                                    Image(systemName: c == color ? "checkmark.circle.fill" : "circle.fill")
                                        .font(.title2)
                                        .foregroundStyle(c.color)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(c.displayName)
                                .accessibilityAddTraits(c == color ? .isSelected : [])
                            }
                        }
                    }
                } footer: {
                    if let errorMessage {
                        Text(errorMessage).foregroundStyle(.red)
                    } else {
                        Text("Renk, müşteriyi listelerde ve takvimde ayırt etmeni sağlar.")
                    }
                }
                .listRowBackground(Paper.card)
            }
            .paperForm()
            .navigationTitle(client == nil ? "Yeni müşteri" : "Müşteriyi düzenle")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Kaydet", action: save).disabled(isSaving) }
            }
        }
        #if os(macOS)
        .frame(width: 480, height: 320)
        #endif
        .onAppear {
            name = client?.name ?? ""
            color = client?.color ?? .suggested(used: clients.filter { !$0.isArchived }.map(\.color))
        }
    }

    private func save() {
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                let others = clients.filter { $0.id != client?.id }.map(\.name)
                let validName = try ClientName.validated(name, others: others)
                if let client {
                    try await backend.rename(client, to: validName, color: color)
                    onSave(client)
                } else {
                    let new = Client(name: validName, color: color)
                    context.insert(new)
                    try context.save()
                    onSave(new)
                }
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

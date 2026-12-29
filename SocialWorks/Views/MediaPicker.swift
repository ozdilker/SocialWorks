import PhotosUI
import SwiftUI
import SWCore
import UniformTypeIdentifiers

/// Gönderinin görsel ve videoları: Fotoğraflar'dan ya da dosyadan ekleme, sıralama, çıkarma.
struct MediaPicker: View {
    @Binding var media: [MediaItem]
    /// Dosyalar dönüştürülürken true; bu sırada paylaşılmamalı.
    @Binding var isImporting: Bool

    @State private var picked: [PhotosPickerItem] = []
    @State private var showFiles = false
    @State private var errorMessage: String?

    private struct PickedVideo: Transferable {
        let url: URL
        static var transferRepresentation: some TransferRepresentation {
            FileRepresentation(importedContentType: .movie) { received in
                let copy = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).\(received.file.pathExtension)")
                try FileManager.default.copyItem(at: received.file, to: copy)
                return PickedVideo(url: copy)
            }
        }
    }

    var body: some View {
        SwiftUI.Section("Görsel ve video") {
            if !media.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(Array(media.enumerated()), id: \.element.id) { index, item in tile(item, index) }
                    }
                    .padding(.vertical, 4)
                }
                .scrollIndicators(.hidden)
            }
            if isImporting {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Dosyalar hazırlanıyor…").foregroundStyle(.secondary) }
            }
            HStack(spacing: 28) {
                PhotosPicker(selection: $picked, maxSelectionCount: 20, selectionBehavior: .ordered, matching: .any(of: [.images, .videos])) {
                    Label("Fotoğraflar", systemImage: "photo.on.rectangle")
                }
                Button("Dosyalar", systemImage: "folder") { showFiles = true }
            }
            .buttonStyle(.borderless).tint(Paper.accent).foregroundStyle(Paper.accent)
            .disabled(isImporting)
            if let errorMessage { Text(errorMessage).font(.callout).foregroundStyle(.red) }
        }
        .onChange(of: picked) {
            guard !picked.isEmpty else { return }
            let items = picked
            picked = []
            add(items) { item in
                if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
                    guard let video = try await item.loadTransferable(type: PickedVideo.self) else { return nil }
                    defer { try? FileManager.default.removeItem(at: video.url) }
                    return try await AppData.media.addVideo(from: video.url)
                }
                guard let data = try await item.loadTransferable(type: Data.self) else { return nil }
                return try await Task.detached { try AppData.media.addImage(data) }.value
            }
        }
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.image, .movie], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            add(urls) { url in
                let hasAccess = url.startAccessingSecurityScopedResource()
                defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
                if UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) == true { return try await AppData.media.addVideo(from: url) }
                return try await Task.detached { try AppData.media.addImage(Data(contentsOf: url)) }.value
            }
        }
    }

    private func tile(_ item: MediaItem, _ index: Int) -> some View {
        MediaThumbnail(item: item)
            .frame(width: 104, height: 104).clipShape(.rect(cornerRadius: 10))
            .overlay(alignment: .topTrailing) {
                Button("Çıkar", systemImage: "xmark.circle.fill") { media.removeAll { $0.id == item.id } }
                    .labelStyle(.iconOnly).buttonStyle(.plain).font(.title3)
                    .foregroundStyle(.white, .black.opacity(0.6)).padding(5)
            }
            .overlay(alignment: .bottomLeading) {
                if media.count > 1 {
                    Text(index + 1, format: .number).font(.caption.bold()).foregroundStyle(.white)
                        .padding(.horizontal, 7).padding(.vertical, 2).background(.black.opacity(0.5), in: .capsule).padding(5)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if media.count > 1 {
                    HStack(spacing: 2) {
                        moveButton("Öne al", "chevron.left", from: index, to: index - 1)
                        moveButton("Arkaya al", "chevron.right", from: index, to: index + 1)
                    }
                    .padding(5)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("\(index + 1). \(item.kind == .video ? "video" : "görsel")")
    }

    @ViewBuilder private func moveButton(_ title: String, _ symbol: String, from: Int, to: Int) -> some View {
        if media.indices.contains(to) {
            Button(title, systemImage: symbol) { withAnimation { media.swapAt(from, to) } }
                .labelStyle(.iconOnly).buttonStyle(.plain).font(.caption.bold()).foregroundStyle(.white)
                .frame(width: 26, height: 26).background(.black.opacity(0.55), in: .circle).contentShape(.circle)
        }
    }

    /// Dosyaları seçim sırasıyla ekler; biri açılamazsa diğerleri yine eklenir.
    private func add<Source>(_ sources: [Source], load: @escaping (Source) async throws -> MediaItem?) {
        isImporting = true
        errorMessage = nil
        Task {
            defer { isImporting = false }
            for source in sources {
                do {
                    if let item = try await load(source) { media.append(item) } else { errorMessage = "Seçilen dosyalardan biri açılamadı." }
                } catch { errorMessage = error.localizedDescription }
            }
        }
    }
}

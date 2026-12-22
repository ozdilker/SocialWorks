import AuthenticationServices
import CryptoKit
import SwiftUI
import SwiftData

/// Hesap bağlamak için gereken SocialWorks girişi (Apple ile).
struct SignInView: View {
    var onSignedIn: () -> Void = {}

    @Environment(BackendStore.self) private var backend
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var nonce = UUID().uuidString + UUID().uuidString
    @State private var isWorking = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "square.stack.3d.up").font(.system(size: 44, weight: .light)).foregroundStyle(Paper.heading)
            Text("Giriş yap").font(Paper.title(34)).foregroundStyle(Paper.heading)
            Text("Müşterilerinin hesaplarını bağlamak için giriş yap. Hesap anahtarları cihazında değil, sunucuda şifreli saklanır.")
                .multilineTextAlignment(.center).foregroundStyle(Paper.ink)
            SignInWithAppleButton(.signIn) { request in
                let digest = SHA256.hash(data: Data(nonce.utf8))
                request.nonce = digest.map { String(format: "%02x", $0) }.joined()
            } onCompletion: { result in
                finish(result)
            }
            .frame(width: 260, height: 46)
            .disabled(isWorking)
            if isWorking { ProgressView() }
            if let errorMessage { Text(errorMessage).font(.callout).foregroundStyle(.red).multilineTextAlignment(.center) }
            Button("Vazgeç") { dismiss() }.buttonStyle(.plain).foregroundStyle(Paper.heading)
        }
        .padding(28)
        .paperCard(padding: 0)
        .padding(24)
        .frame(maxWidth: 480, maxHeight: .infinity)
        .frame(maxWidth: .infinity)
        .background { PaperLandscape().ignoresSafeArea() }
        #if os(macOS)
        .frame(width: 520, height: 560)
        #endif
    }

    private func finish(_ result: Result<ASAuthorization, Error>) {
        switch result {
        case .failure(let error):
            if (error as? ASAuthorizationError)?.code != .canceled { errorMessage = "Apple ile giriş tamamlanamadı." }
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let token = credential.identityToken.map({ String(decoding: $0, as: UTF8.self) }) else {
                errorMessage = "Apple ile giriş tamamlanamadı."
                return
            }
            isWorking = true
            Task {
                defer { isWorking = false }
                do {
                    try await backend.signIn(appleIDToken: token, nonce: nonce, context: context)
                    dismiss()
                    onSignedIn()
                } catch {
                    if backend.isSignedIn { dismiss(); onSignedIn() } else { errorMessage = error.localizedDescription }
                }
            }
        }
    }
}

import Foundation

/// Müşterinin takvimde ve listelerde görünen rengi. Değerler sunucudaki clients.color ile aynıdır.
public enum ClientColor: String, Codable, CaseIterable, Identifiable, Sendable {
    case blue, purple, pink, red, orange, yellow, green, teal

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .blue: "Mavi"
        case .purple: "Mor"
        case .pink: "Pembe"
        case .red: "Kırmızı"
        case .orange: "Turuncu"
        case .yellow: "Sarı"
        case .green: "Yeşil"
        case .teal: "Camgöbeği"
        }
    }

    /// Yeni sayfa için en az kullanılan renk; böylece müşteriler takvimde kolay ayrılır.
    public static func suggested(used: [ClientColor]) -> ClientColor {
        allCases.min { a, b in
            used.filter { $0 == a }.count < used.filter { $0 == b }.count
        } ?? .blue
    }
}

public enum ClientNameError: LocalizedError, Equatable, Sendable {
    case empty, tooLong, duplicate

    public var errorDescription: String? {
        switch self {
        case .empty: "Müşteri adı boş olamaz."
        case .tooLong: "Müşteri adı en çok \(ClientName.maxLength) karakter olabilir."
        case .duplicate: "Bu adda bir müşteri sayfan zaten var."
        }
    }
}

public enum ClientName {
    /// Sunucudaki clients.name denetimiyle aynı.
    public static let maxLength = 60

    /// Boşlukları temizlenmiş adı döndürür. `others`: arşivdekiler dahil diğer sayfaların adları.
    /// Aynı ada izin verilmez; yanlış müşteriden paylaşım riskini artırır.
    public static func validated(_ raw: String, others: [String]) throws -> String {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { throw ClientNameError.empty }
        if name.unicodeScalars.count > maxLength { throw ClientNameError.tooLong }
        if others.contains(where: { key($0) == key(name) }) { throw ClientNameError.duplicate }
        return name
    }

    private static func key(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(with: Locale(identifier: "tr_TR"))
    }
}

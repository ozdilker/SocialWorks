import Foundation

/// Sunucunun yazdığı yayın hatası kodlarının kullanıcıya gösterilen açıklaması.
public enum PublishProblem {
    public static func message(code: String, detail: String = "", platform: Platform) -> String {
        let name = platform.displayName
        func with(_ text: String) -> String { detail.isEmpty ? text : "\(text) (\(detail))" }
        return switch code {
        case "": detail
        case "reconnect": "\(name) bağlantısının süresi dolmuş. Hesabı yeniden bağla, sonra tekrar dene."
        case "permission": with("\(name) bu paylaşıma izin vermedi. Hesabı tüm izinleri açık bırakarak yeniden bağla.")
        case "network", "platform_busy", "rate_limited", "not_ready", "server_error": "\(name) şu an yanıt vermiyor. Birazdan yeniden denenir."
        case "daily_limit": "\(name) günlük paylaşım sınırı doldu. Yarın yeniden dene."
        case "media_rejected": with("\(name) dosyayı kabul etmedi.")
        case "processing_timeout": "\(name) dosyayı bir saat içinde işleyemedi. Yeniden dene."
        case "media_missing": "Gönderinin dosyaları sunucuda yok. Gönderiyi kopyalayıp yeniden paylaş."
        case "media_required": "\(name) için en az bir görsel ya da video gerekli."
        case "video_required": "\(name) için bir video gerekli."
        case "single_media_only": "Hikâye için tek bir görsel ya da video gerekli."
        case "too_many_media": "\(name) için çok fazla medya var."
        case "mixed_media_unsupported": "\(name) görsel ve videoyu aynı gönderide kabul etmiyor."
        case "kind_unsupported": "\(name) bu biçimi desteklemiyor."
        case "empty_post": "Metin ya da medya yok."
        case "result_unknown":
            "\(name) yanıt vermedi; gönderi paylaşılmış olabilir. İki kez paylaşmamak için önce hesabı kontrol et."
        case "missed": "Planlanan saatten sonra 24 saat geçtiği için paylaşılmadı."
        case "client_archived": "Müşteri sayfası arşivde olduğu için paylaşılmadı."
        case "subscription_required": "Etkin abonelik olmadığı için paylaşılmadı."
        default: with("\(name) gönderiyi kabul etmedi.")
        }
    }
}

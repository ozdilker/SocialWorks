import SwiftUI
import SwiftData
import SWCore

/// Ortak takvim: arşivde olmayan tüm müşterilerin bugünden sonraki planı, güne göre.
struct CalendarView: View {
    @Query private var posts: [Post]
    @State private var opened: Post?

    var body: some View {
        let today = Calendar.current.startOfDay(for: .now)
        let planned = posts.filter { ($0.scheduledAt ?? .distantPast) >= today && $0.client?.isArchived == false }
        PaperPage(title: "Takvim", subtitle: "Tüm müşterilerin planı") {} content: {
            if planned.isEmpty {
                Text("Planlanan içerik yok. Bir gönderiye tarih verince burada görünür.").foregroundStyle(Paper.inkSoft).paperCard()
            }
            ScheduleDays(posts: planned, showsClient: true) { opened = $0 }
        }
        .sheet(item: $opened) { post in
            if let client = post.client { ComposerView(client: client, post: post) }
        }
    }
}

/// Gönderileri güne göre ayrı kartlarda gösterir.
struct ScheduleDays: View {
    let posts: [Post]
    var showsClient = false
    let open: (Post) -> Void
    var delete: ((Post) -> Void)?

    var body: some View {
        let days = Dictionary(grouping: posts.filter { $0.scheduledAt != nil }) { Calendar.current.startOfDay(for: $0.scheduledAt!) }
        ForEach(days.keys.sorted(), id: \.self) { day in
            PaperPanel(title: day.formatted(.dateTime.day().month(.wide).weekday(.wide).locale(.turkish)), symbol: "calendar") {
                PostList(posts: days[day]!.sorted { $0.scheduledAt! < $1.scheduledAt! }, showsClient: showsClient, open: open, delete: delete)
            }
        }
    }
}

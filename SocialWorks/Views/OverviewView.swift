import Charts
import SwiftUI
import SwiftData
import SWCore

/// Tüm müşterilerin özeti. Yalnızca uygulamadaki gerçek veriden hesaplanır.
struct OverviewView: View {
    let open: (Destination) -> Void
    let addClient: () -> Void

    @Query(sort: \Client.createdAt) private var allClients: [Client]
    @Environment(\.isCompact) private var isCompact

    private var clients: [Client] { allClients.filter { !$0.isArchived } }
    private var posts: [Post] { clients.flatMap { $0.posts ?? [] } }
    private var upcoming: [Post] {
        posts.filter { $0.status != .published && ($0.scheduledAt ?? .distantPast) > .now }.sorted { $0.scheduledAt! < $1.scheduledAt! }
    }

    private struct Slice: Identifiable { let id: String; let count: Int; let color: Color }
    private var slices: [Slice] {
        func count(_ statuses: PostStatus...) -> Int { posts.filter { statuses.contains($0.status) }.count }
        let failed = count(.failed)
        return [Slice(id: "Paylaşılan", count: count(.published), color: Paper.chart[0]),
                Slice(id: "Planlı", count: count(.scheduled, .publishing), color: Paper.chart[1]),
                Slice(id: "Taslak", count: count(.draft), color: Paper.chart[2])]
            + (failed > 0 ? [Slice(id: "Paylaşılamayan", count: failed, color: Paper.inkSoft)] : [])
    }

    private struct Week: Identifiable { let id: Int; let label: String; let count: Int }
    private var weeks: [Week] {
        let calendar = Calendar.current, today = calendar.startOfDay(for: .now)
        return (0..<4).map { i in
            let start = calendar.date(byAdding: .day, value: i * 7, to: today)!
            let end = calendar.date(byAdding: .day, value: 7, to: start)!
            return Week(id: i, label: start.formatted(.dateTime.day().month(.abbreviated).locale(.turkish)),
                        count: upcoming.filter { $0.scheduledAt! >= start && $0.scheduledAt! < end }.count)
        }
    }

    var body: some View {
        PaperPage(title: "Genel bakış", subtitle: "Planla · Paylaş · Büyüt") {
            if !clients.isEmpty {
                Button(action: addClient) { Label("Müşteri ekle", systemImage: "plus") }
            }
        } content: {
            if clients.isEmpty {
                PaperPanel(title: "İlk müşterini ekle", symbol: "person.2.crop.square.stack") {
                    Text("Her müşterin için ayrı bir sayfa açarsın. Hesapları, içerikleri ve planı o sayfada durur.")
                        .foregroundStyle(Paper.inkSoft)
                    Button("Müşteri ekle", action: addClient).buttonStyle(PaperButtonStyle(prominent: true))
                }
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: isCompact ? 2 : 4), spacing: 14) {
                    StatCard(title: "Müşteriler", value: clients.count, symbol: "person.2.fill", slot: 0)
                    StatCard(title: "İçerikler", value: posts.count, symbol: "doc.text.fill", slot: 1)
                    StatCard(title: "Yaklaşan", value: upcoming.count, symbol: "clock", slot: 2)
                    StatCard(title: "Bağlı hesaplar", value: clients.reduce(0) { $0 + ($1.accounts?.count ?? 0) },
                             symbol: "link", slot: 3)
                }
                let layout = isCompact ? AnyLayout(VStackLayout(spacing: 16)) : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
                layout { statusPanel; upcomingPanel }
                layout { weeksPanel; clientsPanel }
            }
        }
    }

    private var statusPanel: some View {
        PaperPanel(title: "İçerik durumu", symbol: "chart.pie") {
            if posts.isEmpty {
                Text("Henüz içerik yok.").foregroundStyle(Paper.inkSoft)
            } else {
                HStack(spacing: 18) {
                    Chart(slices) { slice in
                        SectorMark(angle: .value("Adet", slice.count), innerRadius: .ratio(0.68), angularInset: 1)
                            .foregroundStyle(slice.color)
                    }
                    .chartBackground { _ in
                        VStack(spacing: 0) {
                            Text(posts.count, format: .number).font(.title2.bold())
                            Text("içerik").font(.caption)
                        }
                    }
                    .frame(width: 130, height: 130)
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(slices) { slice in
                            HStack(spacing: 8) {
                                Circle().fill(slice.color).frame(width: 10, height: 10)
                                Text(slice.id).font(.subheadline)
                                Spacer(minLength: 4)
                                Text(slice.count, format: .number).font(.subheadline.bold())
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                .foregroundStyle(Paper.ink)
            }
        }
    }

    private var upcomingPanel: some View {
        PaperPanel(title: "Yaklaşan gönderiler", symbol: "calendar") {
            if upcoming.isEmpty {
                Text("Tarihi belirlenmiş gönderi yok.").foregroundStyle(Paper.inkSoft)
            } else {
                PostList(posts: Array(upcoming.prefix(3)), showsClient: true) { post in
                    if let client = post.client { open(.client(client.id)) }
                }
            }
        }
    }

    private var weeksPanel: some View {
        PaperPanel(title: "Önümüzdeki 4 hafta", symbol: "chart.line.uptrend.xyaxis") {
            Chart(weeks) { week in
                AreaMark(x: .value("Hafta", week.label), y: .value("Gönderi", week.count))
                    .foregroundStyle(LinearGradient(colors: [Paper.chart[0].opacity(0.25), Paper.chart[0].opacity(0.03)], startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Hafta", week.label), y: .value("Gönderi", week.count)).foregroundStyle(Paper.chart[0])
                PointMark(x: .value("Hafta", week.label), y: .value("Gönderi", week.count)).foregroundStyle(Paper.chart[0])
            }
            .chartYScale(domain: 0...max(4, weeks.map(\.count).max() ?? 0))
            .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) }
            .frame(height: 150)
        }
    }

    private var clientsPanel: some View {
        let ranked = clients.sorted { ($0.posts?.count ?? 0) > ($1.posts?.count ?? 0) }.prefix(5)
        let most = max(1, ranked.first?.posts?.count ?? 0)
        return PaperPanel(title: "Müşterilere göre içerik", symbol: "star") {
            VStack(spacing: 12) {
                ForEach(ranked) { client in
                    Button { open(.client(client.id)) } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(client.name).font(.subheadline)
                                Spacer()
                                Text(client.posts?.count ?? 0, format: .number).font(.subheadline.bold())
                            }
                            GeometryReader { box in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Paper.track)
                                    Capsule().fill(client.color.color)
                                        .frame(width: box.size.width * Double(client.posts?.count ?? 0) / Double(most))
                                }
                            }
                            .frame(height: 7)
                        }
                        .foregroundStyle(Paper.ink)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

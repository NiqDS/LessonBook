import SwiftUI

extension Color {
    static let forest = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red: 0.46, green: 0.85, blue: 0.60, alpha: 1) : UIColor(red: 0.02, green: 0.29, blue: 0.15, alpha: 1)
    })
}

@main
struct LessonBookApp: App {
    @UIApplicationDelegateAdaptor(NotificationDelegate.self) private var delegate
    @StateObject private var store = Store()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            let now = Date()
            let endings = store.book.lessons.map(\.end).filter { $0 > now }.sorted()
            TimelineView(.explicit([now] + endings)) { context in
                Home(now: context.date).environmentObject(store).environmentObject(delegate)
            }
            .tint(.forest)
            .onChange(of: phase, initial: true) { _, new in
                if new == .active { store.refreshNotifications() }
            }
        }
    }
}

struct Home: View {
    let now: Date
    @EnvironmentObject var store: Store
    @EnvironmentObject var delegate: NotificationDelegate
    @State private var tab = 0
    @State private var showUnpaid = false

    var body: some View {
        TabView(selection: $tab) {
            Planner(now: now, showUnpaid: $showUnpaid)
                .tabItem { Label("Calendar", systemImage: "calendar") }.tag(0)
            DraftsView().tabItem { Label("Drafts", systemImage: "doc.text") }.tag(1)
            StatsView(now: now).tabItem { Label("Stats", systemImage: "chart.bar") }.tag(2)
        }
        .onChange(of: delegate.reviewRequested, initial: true) { _, requested in
            if requested { tab = 0; showUnpaid = true; delegate.reviewRequested = false }
        }
        .sheet(isPresented: $showUnpaid) { OutstandingView(now: now) }
        .alert("Lesson Book", isPresented: Binding(get: { store.problem != nil }, set: { if !$0 { store.problem = nil } })) {
            Button("OK") { store.problem = nil }
        } message: { Text(store.problem ?? "") }
    }
}

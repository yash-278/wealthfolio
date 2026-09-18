import SwiftUI

@main struct WealthfolioNativeApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            Group {
                if model.loaded && model.currency.isEmpty { SetupView() }
                else if model.loaded { AppTabs() }
                else if let error = model.startupError {
                    ContentUnavailableView("Unable to open portfolio", systemImage: "exclamationmark.triangle", description: Text(error))
                } else { ProgressView("Opening your portfolio…") }
            }
            .environment(model)
            .preferredColorScheme(ThemeStore.shared.preferredScheme)
            .tint(.accentColor)
            .task { await model.start() }
            .onChange(of: phase, initial: true) { _, phase in if phase != .inactive { model.sceneChanged(active: phase == .active) } }
            .task(id: phase) {
                guard phase == .active else { return }
                while !Task.isCancelled {
                    await model.synchronize()
                    do { try await Task.sleep(for: .seconds(30)) } catch { return }
                }
            }
            .task(id: model.ready && phase == .active) {
                guard model.ready && phase == .active else { return }
                while !Task.isCancelled {
                    if let events = try? await model.engine.request("/native/events"), !events.values.isEmpty {
                        await model.refresh()
                    }
                    do { try await Task.sleep(for: .seconds(1)) } catch { return }
                }
            }
            .alert("Could not complete the action", isPresented: Binding(
                get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
                Button("OK") { model.error = nil }
            } message: { Text(model.error ?? "") }
        }
    }
}

struct AppTabs: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        @Bindable var model = model
        // Add sits in the bar but is never a destination: choosing it opens the add flow and the tab stays put.
        let selection = Binding(get: { model.tab }, set: { if $0 == .add { model.adding = AddRequest() } else { model.tab = $0 } })
        TabView(selection: selection) {
            Tab("Today", systemImage: "sun.max", value: AppTab.today) { NavigationStack { TodayView() } }
            Tab("Portfolio", systemImage: "chart.pie", value: AppTab.portfolio) { NavigationStack { PortfolioView() } }
            Tab("Add", systemImage: "plus.circle.fill", value: AppTab.add) { AmbientBackdrop() }
            Tab("Plan", systemImage: "target", value: AppTab.plan) { NavigationStack { PlanView() } }
            Tab("Ask", systemImage: "sparkles", value: AppTab.ask) { NavigationStack { AssistantView() } }
        }
        // The bar above the tabs carries whatever needs attention, or a prompt to ask.
        .tabViewBottomAccessory {
            HStack(spacing: 8) {
                if model.captureReviews > 0 {
                    Button { model.adding = AddRequest(intent: .paste) } label: {
                        Label("\(model.captureReviews) captured payment\(model.captureReviews == 1 ? "" : "s") to review", systemImage: "text.viewfinder")
                            .font(.subheadline.weight(.medium)).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                    }.buttonStyle(.plain)
                } else {
                    Button { model.tab = .ask } label: {
                        Label("Ask about your money", systemImage: "sparkles")
                            .font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                    }.buttonStyle(.plain)
                }
            }.padding(.horizontal, 16)
        }
        .sheet(item: $model.adding) { AddFlow(request: $0) }
        .tint(ThemeStore.shared.palette(scheme).accent)
    }
}

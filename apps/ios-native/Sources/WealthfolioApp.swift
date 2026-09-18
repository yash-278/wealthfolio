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
    @State private var keyboardUp = false
    var body: some View {
        @Bindable var model = model
        // The system bar cannot hold a separate add button, so it is hidden and JourneyBar stands in.
        TabView(selection: $model.tab) {
            Tab(value: AppTab.today) { NavigationStack { TodayView() }.toolbarVisibility(.hidden, for: .tabBar) }
            Tab(value: AppTab.portfolio) { NavigationStack { PortfolioView() }.toolbarVisibility(.hidden, for: .tabBar) }
            Tab(value: AppTab.plan) { NavigationStack { PlanView() }.toolbarVisibility(.hidden, for: .tabBar) }
            Tab(value: AppTab.ask) { NavigationStack { AssistantView() }.toolbarVisibility(.hidden, for: .tabBar) }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { if !model.barHidden && !keyboardUp { JourneyBar() } }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboardUp = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboardUp = false }
        .sheet(item: $model.adding) { AddFlow(request: $0) }
        .tint(ThemeStore.shared.palette(scheme).accent)
    }
}

// Glass tab capsule with add set apart on the right, plus a review strip when captures are waiting.
private struct JourneyBar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @ScaledMetric(relativeTo: .caption2) private var height = 56
    private let tabs: [(AppTab, String, String)] = [(.today, "Today", "sun.max.fill"), (.portfolio, "Portfolio", "chart.pie.fill"), (.plan, "Plan", "target"), (.ask, "Ask", "sparkles")]
    var body: some View {
        let palette = ThemeStore.shared.palette(scheme)
        GlassEffectContainer(spacing: 10) {
            VStack(spacing: 8) {
                if model.captureReviews > 0 {
                    Button { model.adding = AddRequest(intent: .paste) } label: {
                        HStack {
                            Label("\(model.captureReviews) captured payment\(model.captureReviews == 1 ? "" : "s") to review", systemImage: "text.viewfinder").font(.subheadline.weight(.medium))
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
                        }.padding(.horizontal, 18).frame(minHeight: 44).contentShape(.capsule).glassEffect(.regular.interactive(), in: .capsule)
                    }.buttonStyle(.plain)
                }
                HStack(spacing: 10) {
                    HStack(spacing: 0) {
                        ForEach(tabs, id: \.0) { tab, title, symbol in
                            let selected = model.tab == tab
                            Button { model.tab = tab } label: {
                                VStack(spacing: 3) {
                                    Image(systemName: symbol).font(.system(size: 19, weight: .medium)).frame(height: 22)
                                    Text(title).font(.caption2.weight(.semibold))
                                }
                                .foregroundStyle(selected ? palette.accent : Color.primary.opacity(0.75))
                                .frame(maxWidth: .infinity, minHeight: height - 8)
                                .background { if selected { Capsule().fill(Color.primary.opacity(0.09)) } }
                                .contentShape(.capsule)
                            }.buttonStyle(.plain).accessibilityAddTraits(selected ? [.isSelected] : [])
                        }
                    }.padding(4).glassEffect(.regular.interactive(), in: .capsule)
                    Button { model.adding = AddRequest() } label: {
                        Image(systemName: "plus").font(.title2.weight(.semibold)).foregroundStyle(palette.onAccent)
                            .frame(width: height, height: height).contentShape(.circle)
                            .glassEffect(.regular.tint(palette.accent).interactive(), in: .circle)
                    }.buttonStyle(.plain).accessibilityLabel("Add")
                }
            }
        }.padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 2)
            .animation(.smooth, value: model.captureReviews > 0)
    }
}

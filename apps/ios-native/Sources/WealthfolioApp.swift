import SwiftUI
import UIKit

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
    private let addSize: CGFloat = 62
    private var palette: ThemePalette { ThemeStore.shared.palette(scheme) }
    var body: some View {
        @Bindable var model = model
        // Apple's tab bar keeps its glass lens; it gives up a little width so add can stand apart beside it.
        TabView(selection: $model.tab) {
            Tab("Today", systemImage: "sun.max", value: AppTab.today) { NavigationStack { TodayView() }.background(TabBarInset(trailing: addSize + 10)) }
            Tab("Portfolio", systemImage: "chart.pie", value: AppTab.portfolio) { NavigationStack { PortfolioView() } }
            Tab("Plan", systemImage: "target", value: AppTab.plan) { NavigationStack { PlanView() } }
            Tab("Ask", systemImage: "sparkles", value: AppTab.ask) { NavigationStack { AssistantView() } }
        }
        .overlay(alignment: .bottomTrailing) {
            if !model.barHidden {
                Button { model.adding = AddRequest() } label: {
                    // A translucent tint keeps this glass: what scrolls behind still shows through, as it does under the tab bar.
                    Image(systemName: "plus").font(.title2.weight(.semibold)).foregroundStyle(.white)
                        .frame(width: addSize, height: addSize).contentShape(.circle)
                        .glassEffect(.regular.tint(palette.accent.opacity(0.55)).interactive(), in: .circle)
                }.buttonStyle(.plain).accessibilityLabel("Add")
                    .padding(.trailing, 20).padding(.bottom, 21)
                    .ignoresSafeArea(.container, edges: .bottom).ignoresSafeArea(.keyboard)
            }
        }
        .modifier(ReviewBar(count: model.captureReviews) { model.adding = AddRequest(intent: .paste) })
        .sheet(item: $model.adding) { AddFlow(request: $0) }
        .tint(ThemeStore.shared.palette(scheme).accent)
    }
}

// A bar above the tabs, shown only while captured payments wait for review.
private struct ReviewBar: ViewModifier {
    let count: Int
    let open: () -> Void
    func body(content: Content) -> some View {
        // Earlier systems cannot hide the bar; there the add sheet carries the review count instead.
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: count > 0) {
                Button(action: open) {
                    HStack {
                        Label("\(count) captured payment\(count == 1 ? "" : "s") to review", systemImage: "text.viewfinder").font(.subheadline.weight(.medium))
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
                    }.padding(.horizontal, 16).contentShape(.rect)
                }.buttonStyle(.plain)
            }
        } else { content }
    }
}

// Narrows the system tab bar from the trailing edge. UIKit lays the floating bar out inside
// the tab bar's bounds, so trimming the bounds is enough; layout passes reset it, hence the observer.
private struct TabBarInset: UIViewControllerRepresentable {
    let trailing: CGFloat
    func makeUIViewController(context: Context) -> Controller { Controller(trailing: trailing) }
    func updateUIViewController(_ controller: Controller, context: Context) {}
    final class Controller: UIViewController {
        private let trailing: CGFloat
        private var watch: NSKeyValueObservation?
        init(trailing: CGFloat) { self.trailing = trailing; super.init(nibName: nil, bundle: nil) }
        required init?(coder: NSCoder) { fatalError() }
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard watch == nil, let bar = tabBarController?.tabBar else { return }
            watch = bar.layer.observe(\.bounds, options: [.initial, .new]) { [trailing] _, _ in
                MainActor.assumeIsolated {
                    guard let width = bar.superview?.bounds.width, abs(bar.frame.width - (width - trailing)) > 0.5 else { return }
                    bar.frame.size.width = width - trailing
                }
            }
        }
    }
}

import SwiftUI

// Portfolio: what you own, everything you did, and where it sits.
struct PortfolioView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @State private var filterAccount = ""
    @State private var addingAccount = false
    var body: some View {
        @Bindable var model = model
        let palette = ThemeStore.shared.palette(scheme)
        // Real pages, so the sections swipe. The bar's items live here rather than in the pages:
        // that keeps the switcher in one place whichever page is showing.
        TabView(selection: $model.portfolioSection) {
            HoldingsView(embedded: true).tag("Holdings")
            ActivitiesView(accountID: filterAccount.isEmpty ? nil : filterAccount, embedded: true).tag("Activity")
            AccountsList().tag("Accounts")
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .ignoresSafeArea(.container, edges: .bottom)
        // Pages do not inherit the bars' insets, so clear the switcher above and the tab bar below by hand.
        .contentMargins(.top, 34, for: .scrollContent)
        .contentMargins(.bottom, 100, for: .scrollContent)
        .background(palette.canvas)
        .navigationTitle("").navigationBarTitleDisplayMode(.inline).toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Picker("Section", selection: $model.portfolioSection.animation(.smooth)) {
                    ForEach(["Holdings", "Activity", "Accounts"], id: \.self) { Text($0).tag($0) }
                }.pickerStyle(.segmented).frame(width: 270)
            }.sharedBackgroundVisibility(.hidden)
            ToolbarItem(placement: .topBarTrailing) {
                switch model.portfolioSection {
                case "Activity":
                    Menu("Filter accounts", systemImage: filterAccount.isEmpty ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill") {
                        Picker("Account", selection: $filterAccount) {
                            Text("All accounts").tag("")
                            ForEach(model.accounts) { Text($0["name"].text).tag($0.id) }
                        }
                    }
                case "Accounts": Button("Add account", systemImage: "plus") { addingAccount = true }
                default: EmptyView()
                }
            }
        }
        .sheet(isPresented: $addingAccount) { NavigationStack { AccountEditor() } }
        .tint(palette.accent)
    }
}

struct AccountsList: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let palette = ThemeStore.shared.palette(scheme)
        List {
            ForEach(model.accounts) { account in
                NavigationLink { AccountDetailView(account: account) } label: {
                    HStack(spacing: 12) {
                        IconTile(symbol: account["accountType"].text == "CASH" ? "building.columns" : "chart.xyaxis.line", tint: palette.accent)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(account["name"].text).font(.body.weight(.medium))
                            Text(account["currency"].text).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        if let value = model.valuation["accounts"].values.first(where: { $0["accountId"].text == account.id }) {
                            Text(money(value["totalValue"], currency: account["currency"].text, hidden: model.hideBalances)).font(.subheadline.weight(.semibold)).monospacedDigit()
                        }
                    }.padding(.vertical, 6)
                }.listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
            if model.accounts.isEmpty { ContentUnavailableView("No accounts", systemImage: "wallet.bifold", description: Text("Add an account to start tracking.")).listRowBackground(Color.clear) }
        }
        .listStyle(.plain).scrollContentBackground(.hidden).background(palette.canvas)
    }
}

// Plan: one answer to "am I on track?" across goals, net worth and spending.
struct PlanView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @State private var goals: [Record] = []
    @State private var netWorth: JSONValue = .null
    @State private var spending: JSONValue = .null
    @State private var spendingEnabled = false
    @State private var addingGoal = false
    private var palette: ThemePalette { ThemeStore.shared.palette(scheme) }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.section) {
                Text("Plan").font(.largeTitle.weight(.bold)).padding(.horizontal, 4)
                NavigationLink { NetWorthView() } label: { netWorthCard }.buttonStyle(.plain)
                VStack(alignment: .leading, spacing: 10) {
                    Text("Goals").sectionHeader()
                    ForEach(goals) { goal in NavigationLink { GoalsView() } label: { GoalLine(goal: goal) }.buttonStyle(.plain) }
                    Button { addingGoal = true } label: {
                        Label("New goal", systemImage: "plus").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 32)
                    }.buttonStyle(.glass)
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("This month's spending").sectionHeader()
                    NavigationLink { if spendingEnabled { SpendingView() } else { SpendingSettingsView() } } label: { spendingCard }.buttonStyle(.plain)
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("Go deeper").sectionHeader()
                    RowGroup {
                        link("Performance", symbol: "chart.line.uptrend.xyaxis") { PerformanceView() }
                        Divider().padding(.leading, 68)
                        link("Allocation", symbol: "chart.pie") { AllocationsView() }
                    }
                }
            }.padding(.horizontal, Metrics.page).padding(.top, 8).padding(.bottom, 24).frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .background { AmbientBackdrop() }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .tint(palette.accent)
        .navigationTitle("").navigationBarTitleDisplayMode(.inline).toolbarBackground(.hidden, for: .navigationBar)
        .task(id: model.revision) { await load() }
        .refreshable { await model.refresh() }
        .sheet(isPresented: $addingGoal) { NavigationStack { GoalEditor() } }
    }
    private var netWorthCard: some View {
        let assets = NSDecimalNumber(decimal: netWorth["assets"]["total"].decimal ?? 0).doubleValue
        let debts = NSDecimalNumber(decimal: netWorth["liabilities"]["total"].decimal ?? 0).doubleValue
        let reached = goals.filter { ($0["summaryProgress"].decimal ?? 0) >= 1 }.count
        return VStack(alignment: .leading, spacing: 10) {
            Text(goals.isEmpty ? "Net worth" : "\(reached) of \(goals.count) goals reached").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            Text(money(netWorth["netWorth"], currency: netWorth["currency"].text.isEmpty ? model.currency : netWorth["currency"].text, hidden: model.hideBalances))
                .font(.system(.largeTitle, design: .rounded).weight(.semibold)).monospacedDigit().minimumScaleFactor(0.6).lineLimit(1)
            if assets + debts > 0 {
                GeometryReader { box in
                    HStack(spacing: 3) {
                        Capsule().fill(palette.accent).frame(width: max(4, (box.size.width - 3) * assets / (assets + debts)))
                        Capsule().fill(palette.down)
                    }
                }.frame(height: 9).accessibilityHidden(true)
            }
            HStack {
                Text("Assets ").foregroundStyle(.secondary) + Text(money(netWorth["assets"]["total"], currency: model.currency, hidden: model.hideBalances)).fontWeight(.semibold)
                Spacer()
                Text("Owed ").foregroundStyle(.secondary) + Text(money(netWorth["liabilities"]["total"], currency: model.currency, hidden: model.hideBalances)).fontWeight(.semibold)
            }.font(.footnote).monospacedDigit()
        }.glassCard()
    }
    private var spendingCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            if spendingEnabled {
                Text(money(spending["current"]["outflow"], currency: model.currency, hidden: model.hideBalances))
                    .font(.system(.title, design: .rounded).weight(.semibold)).monospacedDigit()
                HStack {
                    Text("Income ").foregroundStyle(.secondary) + Text(money(spending["current"]["income"], currency: model.currency, hidden: model.hideBalances)).fontWeight(.semibold)
                    Spacer()
                    Text("Saved ").foregroundStyle(.secondary) + Text(money(spending["current"]["saved"], currency: model.currency, hidden: model.hideBalances)).fontWeight(.semibold)
                }.font(.footnote).monospacedDigit()
            } else {
                Text("Track spending").font(.body.weight(.semibold))
                Text("Choose the accounts whose withdrawals count as spending.").font(.subheadline).foregroundStyle(.secondary)
            }
        }.glassCard()
    }
    private func link<Destination: View>(_ title: String, symbol: String, @ViewBuilder destination: @escaping () -> Destination) -> some View {
        NavigationLink(destination: destination) {
            HStack(spacing: 12) {
                IconTile(symbol: symbol, tint: palette.accent)
                Text(title).font(.body.weight(.medium))
                Spacer()
                Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
            }.padding(.horizontal, 16).padding(.vertical, 12).contentShape(.rect)
        }.buttonStyle(.plain)
    }
    private func load() async {
        goals = (try? await model.engine.request("/api/v1/goals"))?.values.map(Record.init) ?? []
        netWorth = (try? await model.engine.request("/api/v1/net-worth")) ?? .null
        spendingEnabled = (try? await model.engine.request("/api/v1/spending/settings"))?["enabled"].flag ?? false
        guard spendingEnabled else { return }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: model.settings["timezone"].text) ?? .current
        guard let month = calendar.dateInterval(of: .month, for: .now) else { return }
        spending = (try? await model.engine.request("/api/v1/spending/report", method: "POST", body: .strings([
            "startDate": ISO8601DateFormatter().string(from: month.start),
            "endDate": ISO8601DateFormatter().string(from: month.end.addingTimeInterval(-1))]))) ?? .null
    }
}

// Appearance, preset and accent. All of it writes theme tokens; no view reads colours any other way.
struct ThemeSettingsView: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        @Bindable var store = ThemeStore.shared
        Form {
            Section("Appearance") {
                Picker("Appearance", selection: $store.appearance) {
                    Text("System").tag("system"); Text("Light").tag("light"); Text("Dark").tag("dark")
                }.pickerStyle(.segmented)
            }.surfaceRows()
            Section("Theme") {
                ForEach(Theme.presets) { preset in
                    Button { store.presetID = preset.id; store.customAccent = nil } label: {
                        HStack(spacing: 12) {
                            HStack(spacing: -8) {
                                ForEach([preset.accent, preset.ambientUp[1], preset.ambientUp[2]], id: \.light) { token in
                                    Circle().fill(token.resolve(scheme)).frame(width: 26, height: 26).overlay(Circle().strokeBorder(.background, lineWidth: 2))
                                }
                            }
                            Text(preset.name).foregroundStyle(.primary)
                            Spacer()
                            if store.presetID == preset.id { Image(systemName: "checkmark").fontWeight(.semibold) }
                        }
                    }.accessibilityAddTraits(store.presetID == preset.id ? .isSelected : [])
                }
            }.surfaceRows()
            Section {
                ColorPicker("Accent in light mode", selection: accent(\.light), supportsOpacity: false)
                ColorPicker("Accent in dark mode", selection: accent(\.dark), supportsOpacity: false)
                if store.customAccent != nil { Button("Reset to theme accent") { store.customAccent = nil } }
            } header: { Text("Customize") } footer: { Text("Pick a darker accent for light mode and a lighter one for dark mode so text stays readable.") }.surfaceRows()
        }.themedForm().leadingPageTitle("Appearance")
    }
    private func accent(_ side: WritableKeyPath<ColorToken, String>) -> Binding<Color> {
        let store = ThemeStore.shared
        return Binding(
            get: { Color(hex: (store.customAccent ?? store.theme.accent)[keyPath: side]) },
            set: { color in var token = store.customAccent ?? store.theme.accent; token[keyPath: side] = color.hex; store.customAccent = token })
    }
}

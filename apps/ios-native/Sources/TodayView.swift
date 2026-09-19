import SwiftUI
import Charts

// The home journey: what changed since you last looked, why, and what happened meanwhile.
struct TodayView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var heroSize = 44
    @State private var period = 30
    @State private var selectedDate: Date?
    @State private var recent: [Record] = []
    @State private var goals: [Record] = []
    @State private var editing: Record?
    @State private var addingAccount = false
    @Namespace private var periodGlass
    private var palette: ThemePalette { ThemeStore.shared.palette(scheme) }

    private struct Since { let gain: Decimal; let percent: Decimal?; let date: Date; let fromVisit: Bool }
    private var dayFormat: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(identifier: model.settings["timezone"].text) ?? .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }
    // Market gain since the last visit: value change minus money the user moved in or out.
    private var since: Since? {
        let rows = model.history.sorted { $0["valuationDate"].text < $1["valuationDate"].text }
        guard rows.count > 1, let last = rows.last else { return nil }
        let earlier = rows.dropLast()
        var base = earlier.last!
        var fromVisit = false
        if let visit = model.previousVisit.map(dayFormat.string), visit < last["valuationDate"].text,
           let match = earlier.last(where: { $0["valuationDate"].text <= visit }) { base = match; fromVisit = true }
        guard let now = last["totalValueBase"].decimal, let then = base["totalValueBase"].decimal,
              let date = dayFormat.date(from: base["valuationDate"].text) else { return nil }
        let flows = (last["netContributionBase"].decimal ?? 0) - (base["netContributionBase"].decimal ?? 0)
        let gain = now - then - flows
        return Since(gain: gain, percent: then == 0 ? nil : gain / then, date: date, fromVisit: fromVisit)
    }
    private func sinceLabel(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: model.settings["timezone"].text) ?? .current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: .now)).day ?? 0
        if days <= 1 { return "Since yesterday" }
        if days < 7 { return "Since " + date.formatted(.dateTime.weekday(.wide)) }
        return "Since " + date.formatted(.dateTime.day().month(.abbreviated))
    }
    private var points: [DashboardPoint] {
        guard period != 0 else { return model.dashboardPoints }
        let cutoff = Calendar.current.date(byAdding: .day, value: -period, to: .now) ?? .now
        return model.dashboardPoints.filter { $0.date >= cutoff }
    }
    private var selection: DashboardPoint? {
        guard let selectedDate else { return nil }
        return points.min { abs($0.date.timeIntervalSince(selectedDate)) < abs($1.date.timeIntervalSince(selectedDate)) }
    }
    private var movers: [Record] {
        model.holdings.filter { !$0["instrument"]["symbol"].text.isEmpty && ($0["dayChange"]["base"].decimal ?? 0) != 0 }
            .sorted { abs($0["dayChange"]["base"].decimal ?? 0) > abs($1["dayChange"]["base"].decimal ?? 0) }.prefix(3).map { $0 }
    }
    private var away: [Record] {
        guard let since, since.fromVisit else { return [] }
        return recent.filter { (parseActivityDate($0["date"].text) ?? .distantPast) >= since.date }
    }
    private var down: Bool { (since?.gain ?? 0) < 0 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.section) {
                greeting
                if model.accounts.isEmpty { welcome } else {
                    if model.calculationIssue != nil { catchingUp }
                    hero
                    if !movers.isEmpty { moversSection }
                    activitySection
                    if !goals.isEmpty { goalsSection }
                }
            }.padding(.horizontal, Metrics.page).padding(.top, 8).padding(.bottom, 24)
                .frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .background { AmbientBackdrop(down: down) }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .tint(palette.accent)
        .navigationTitle("").navigationBarTitleDisplayMode(.inline).toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(model.hideBalances ? "Show balances" : "Hide balances", systemImage: model.hideBalances ? "eye.slash" : "eye") { model.hideBalances.toggle(); selectedDate = nil }
            }
            ToolbarItem(placement: .topBarTrailing) { NavigationLink { MoreView() } label: { Label("Settings", systemImage: "gearshape") } }
        }
        .refreshable { await model.refresh(); await model.synchronize() }
        .task(id: model.revision) { await load() }
        .sheet(item: $editing) { record in NavigationStack { ActivityEditor(activity: record) } }
        .sheet(isPresented: $addingAccount) { NavigationStack { AccountEditor() } }
    }

    private var greeting: some View {
        let hour = Calendar.current.component(.hour, from: .now)
        return VStack(alignment: .leading, spacing: 2) {
            Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))).font(.footnote.weight(.semibold)).textCase(.uppercase).foregroundStyle(.secondary)
            Text(hour < 12 ? "Good morning" : hour < 17 ? "Good afternoon" : "Good evening").font(.title.weight(.bold))
        }.padding(.horizontal, 4).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }
    // Shown while the engine cannot total the accounts. An update is already under way; rebuild is the manual way out.
    private var catchingUp: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Bringing your portfolio up to date", systemImage: "arrow.triangle.2.circlepath").font(.subheadline.weight(.semibold))
            Text("Your entries are safe. Figures return once every account is valued to today.").font(.footnote).foregroundStyle(.secondary)
            Button("Rebuild now") { Task { await model.rebuild() } }.buttonStyle(.glass).font(.footnote.weight(.semibold))
        }.glassCard(padding: 16)
    }
    private var welcome: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Your portfolio starts here").font(.title3.weight(.semibold))
            Text("Connect to your server or add an account to work offline.").font(.subheadline).foregroundStyle(.secondary)
            GlassEffectContainer(spacing: 12) {
                HStack(spacing: 12) {
                    NavigationLink("Connect server") { ServerSyncView() }.buttonStyle(.glass)
                    Button("Add account") { addingAccount = true }.buttonStyle(.glassProminent)
                }
            }
        }.glassCard()
    }

    private var hero: some View {
        let tone = down ? palette.down : palette.up
        return VStack(alignment: .leading, spacing: 10) {
            if let since {
                (Text(sinceLabel(since.date)).fontWeight(.semibold) + Text(since.fromVisit ? "  ·  your last visit" : "").foregroundStyle(.secondary)).font(.subheadline)
                Text(signed(since.gain)).font(.system(size: heroSize, weight: .semibold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(tone).minimumScaleFactor(0.5).lineLimit(1).contentTransition(.numericText())
                HStack(spacing: 10) {
                    if let percent = since.percent, !model.hideBalances {
                        Label(percent.formatted(.percent.precision(.fractionLength(2)).sign(strategy: .always())), systemImage: down ? "arrow.down.right" : "arrow.up.right")
                            .font(.footnote.weight(.semibold)).foregroundStyle(tone)
                            .padding(.horizontal, 9).padding(.vertical, 4).background(tone.opacity(0.14), in: .capsule)
                    }
                    portfolioLine
                }
            } else {
                Text("Portfolio").font(.subheadline.weight(.semibold))
                Text(money(model.valuation["summary"]["totalValueBase"], currency: model.currency, hidden: model.hideBalances))
                    .font(.system(size: heroSize, weight: .semibold, design: .rounded)).monospacedDigit().minimumScaleFactor(0.5).lineLimit(1)
            }
            if model.hideBalances { ContentUnavailableView("Balances hidden", systemImage: "eye.slash").frame(height: 170) }
            else if points.count > 1 { chart(tone: down ? palette.down : palette.accent) }
            periodSelector
        }.glassCard()
    }
    private var portfolioLine: some View {
        let value: JSONValue = selection.map { .number($0.value) } ?? model.valuation["summary"]["totalValueBase"]
        let label = selection.map { $0.date.formatted(.dateTime.day().month(.abbreviated)) } ?? "Portfolio"
        return (Text(label + " ").foregroundStyle(.secondary) + Text(money(value, currency: model.currency, hidden: model.hideBalances)).fontWeight(.semibold))
            .font(.footnote).monospacedDigit()
    }
    private func chart(tone: Color) -> some View {
        let history = points
        let values = history.map(\.plotted)
        let low = values.min() ?? 0, high = values.max() ?? 1
        let padding = max((high - low) * 0.15, max(abs(high) * 0.01, 1))
        let bounds = (low - padding)...(high + padding)
        let marker = since.flatMap { mark in mark.fromVisit && mark.date >= (history.first?.date ?? .distantFuture) ? mark.date : nil }
        return Chart {
            if let marker, let end = history.last?.date {
                RectangleMark(xStart: .value("From", marker), xEnd: .value("To", end)).foregroundStyle(tone.opacity(0.08))
                RuleMark(x: .value("Last visit", marker)).foregroundStyle(Color.secondary.opacity(0.6)).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))
            }
            ForEach(history) { point in
                AreaMark(x: .value("Date", point.date), yStart: .value("Baseline", bounds.lowerBound), yEnd: .value("Value", point.plotted))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(LinearGradient(colors: [tone.opacity(0.32), tone.opacity(0.01)], startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Date", point.date), y: .value("Value", point.plotted))
                    .interpolationMethod(.monotone).foregroundStyle(tone).lineStyle(StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
            }
            if let marked = selection ?? history.last {
                PointMark(x: .value("Date", marked.date), y: .value("Value", marked.plotted)).foregroundStyle(tone).symbolSize(40)
                if selection != nil { RuleMark(x: .value("Date", marked.date)).foregroundStyle(Color.secondary.opacity(0.4)) }
            }
        }
        .chartYScale(domain: bounds).chartYAxis(.hidden)
        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 3)) { _ in AxisValueLabel(format: .dateTime.day().month(.abbreviated)) } }
        .chartXSelection(value: $selectedDate)
        .frame(height: 170)
        .accessibilityLabel("Portfolio value history in " + model.currency)
    }
    private var periodSelector: some View {
        GlassEffectContainer(spacing: 6) {
            HStack(spacing: 0) {
                ForEach([7, 30, 90, 365, 0], id: \.self) { value in
                    Button {
                        withAnimation(reduceMotion ? nil : .smooth(duration: 0.22)) { period = value; selectedDate = nil }
                    } label: {
                        Text([7: "1W", 30: "1M", 90: "3M", 365: "1Y", 0: "All"][value]!)
                            .font(.footnote.weight(period == value ? .semibold : .regular))
                            .foregroundStyle(period == value ? Color.primary : Color.secondary)
                            .frame(maxWidth: .infinity, minHeight: 36).contentShape(.capsule)
                            .glassEffect(period == value ? .regular.interactive() : .identity, in: .capsule)
                            .glassEffectID(value, in: periodGlass)
                    }.buttonStyle(.plain).accessibilityAddTraits(period == value ? .isSelected : [])
                }
            }
        }
    }

    private var moversSection: some View {
        let peak = movers.map { abs($0["dayChange"]["base"].decimal ?? 0) }.max() ?? 1
        return VStack(alignment: .leading, spacing: 10) {
            Text("Moving it today").sectionHeader()
            RowGroup {
                ForEach(movers) { holding in
                    let change = holding["dayChange"]["base"].decimal ?? 0
                    let tone = change < 0 ? palette.down : palette.up
                    NavigationLink { HoldingDetailView(holding: holding) } label: {
                        HStack(spacing: 12) {
                            SymbolTile(text: holding["instrument"]["symbol"].text, tint: palette.accent)
                            VStack(alignment: .leading, spacing: 6) {
                                Text(holding["instrument"]["name"].text.isEmpty ? holding["instrument"]["symbol"].text : holding["instrument"]["name"].text).font(.body.weight(.medium)).lineLimit(1)
                                GeometryReader { box in
                                    Capsule().fill(tone).frame(width: max(6, box.size.width * CGFloat(truncating: (abs(change) / peak) as NSDecimalNumber)))
                                }.frame(height: 5).background(Color.primary.opacity(0.08), in: .capsule)
                            }
                            VStack(alignment: .trailing, spacing: 3) {
                                Text(signed(change)).font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(tone)
                                if let percent = holding["dayChangePct"].decimal {
                                    Text(percent.formatted(.percent.precision(.fractionLength(2)).sign(strategy: .always()))).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }.padding(.horizontal, 16).padding(.vertical, 12).contentShape(.rect)
                    }.buttonStyle(.plain)
                    Divider().padding(.leading, 68)
                }
                NavigationLink { ChatView(draft: "Why is my portfolio \(down ? "down" : "up") \(since.map { sinceLabel($0.date).lowercased() } ?? "today")?") } label: {
                    HStack(spacing: 12) {
                        IconTile(symbol: "sparkles", tint: palette.purple)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Ask why").font(.body.weight(.medium))
                            Text("Get the story behind the numbers").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
                    }.padding(.horizontal, 16).padding(.vertical, 12).contentShape(.rect)
                }.buttonStyle(.plain)
            }
        }
    }

    private var activitySection: some View {
        let rows = away.isEmpty ? Array(recent.prefix(3)) : Array(away.prefix(5))
        return VStack(alignment: .leading, spacing: 10) {
            Text(away.isEmpty ? "Recent activity" : "While you were away").sectionHeader()
            RowGroup {
                ForEach(rows) { activity in
                    Button { editing = activity } label: { ActivityLine(activity: activity) }.buttonStyle(.plain)
                    Divider().padding(.leading, 68)
                }
                if rows.isEmpty {
                    Text("Nothing yet. Use + to add your first transaction.").font(.subheadline).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(16)
                } else {
                    Button("See all activity") { model.portfolioSection = "Activity"; model.tab = .portfolio }
                        .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
                }
            }
        }
    }

    private var goalsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Where you're headed").sectionHeader()
            ForEach(goals.prefix(2)) { goal in
                Button { model.tab = .plan } label: { GoalLine(goal: goal) }.buttonStyle(.plain)
            }
        }
    }

    private func signed(_ amount: Decimal) -> String {
        if model.hideBalances { return "••••" }
        return (amount < 0 ? "−" : "+") + abs(amount).formatted(.currency(code: model.currency).precision(.fractionLength(0)))
    }
    private func load() async {
        let body: JSONValue = .object(["page": .number(0), "pageSize": .number(8), "sort": .object(["id": .string("date"), "desc": .bool(true)])])
        recent = (try? await model.engine.request("/api/v1/activities/search", method: "POST", body: body))?["data"].values.map(Record.init) ?? []
        goals = (try? await model.engine.request("/api/v1/goals"))?.values.map(Record.init) ?? []
    }
}

struct SymbolTile: View {
    let text: String
    var tint: Color
    var body: some View {
        Text(String(text.prefix(2))).font(.footnote.weight(.bold)).foregroundStyle(tint)
            .frame(width: Metrics.tile, height: Metrics.tile)
            .background(tint.opacity(0.14), in: .rect(cornerRadius: Metrics.tileRadius)).accessibilityHidden(true)
    }
}

struct ActivityLine: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    let activity: Record
    var body: some View {
        let type = activity["activityType"].text
        let tint = activityTint(type, palette: ThemeStore.shared.palette(scheme))
        let kind = type.replacingOccurrences(of: "_", with: " ").capitalized
        HStack(spacing: 12) {
            Image(systemName: activitySymbol(type)).foregroundStyle(tint).frame(width: Metrics.tile, height: Metrics.tile)
                .background(tint.opacity(0.14), in: .circle).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(activity["assetSymbol"].text.isEmpty ? kind : kind + " " + activity["assetSymbol"].text).font(.body.weight(.medium)).lineLimit(1)
                Text([parseActivityDate(activity["date"].text)?.formatted(.dateTime.day().month(.abbreviated)), activity["accountName"].text].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(money(activity["amount"], currency: activity["currency"].text, hidden: model.hideBalances)).font(.subheadline.weight(.semibold)).monospacedDigit()
        }.padding(.horizontal, 16).padding(.vertical, 12).contentShape(.rect)
    }
}

struct GoalLine: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    let goal: Record
    var body: some View {
        let accent = ThemeStore.shared.palette(scheme).accent
        let progress = min(1, max(0, NSDecimalNumber(decimal: goal["summaryProgress"].decimal ?? 0).doubleValue))
        HStack(spacing: 16) {
            ZStack {
                Circle().stroke(accent.opacity(0.14), lineWidth: 6)
                Circle().trim(from: 0, to: progress).stroke(accent, style: StrokeStyle(lineWidth: 6, lineCap: .round)).rotationEffect(.degrees(-90))
            }.frame(width: 48, height: 48).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(goal["title"].text).font(.body.weight(.semibold))
                Text(progress.formatted(.percent.precision(.fractionLength(0))) + " of " + money(goal["targetAmount"], currency: goal["currency"].text, hidden: model.hideBalances))
                    .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
        }.glassCard(padding: 16).contentShape(.rect)
    }
}

import SwiftUI

// What the user says happened. Each maps onto an activity type; the long tail stays in the full form.
enum AddIntent: String, CaseIterable, Identifiable {
    case buy, sell, income, deposit, withdraw, more, paste
    var id: String { rawValue }
    static let tiles: [AddIntent] = [.buy, .sell, .income, .deposit, .withdraw, .more]
    var title: String {
        switch self { case .buy: "Bought"; case .sell: "Sold"; case .income: "Got paid"; case .deposit: "Added cash"
        case .withdraw: "Took out"; case .more: "More"; case .paste: "Paste" }
    }
    var symbol: String {
        switch self { case .buy: "cart"; case .sell: "tag"; case .income: "banknote"; case .deposit: "arrow.down.left"
        case .withdraw: "arrow.up.right"; case .more: "ellipsis"; case .paste: "doc.on.clipboard" }
    }
    var activityType: String {
        switch self { case .buy: "BUY"; case .sell: "SELL"; case .income: "DIVIDEND"; case .deposit: "DEPOSIT"; default: "WITHDRAWAL" }
    }
    var needsAsset: Bool { self == .buy || self == .sell || self == .income }
    var needsQuantity: Bool { self == .buy || self == .sell }
    func tint(_ palette: ThemePalette) -> Color {
        switch self { case .buy: palette.blue; case .sell: palette.amber; case .income, .deposit: palette.up
        case .withdraw: palette.down; case .more: palette.accent; case .paste: palette.purple }
    }
}

struct AddFlow: View {
    let request: AddRequest
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    private enum Step { case intent, asset, amount, done, full }
    private enum Field { case quantity, price }
    private struct Asset { var id = "", symbol = "", name = "", mic = "", currency = ""; var found: JSONValue = .null }
    private struct Snapshot { var quantity: Decimal?, average: Decimal?, weight: Decimal?, cash: Decimal? }
    @State private var step = Step.intent
    @State private var intent = AddIntent.buy
    @State private var asset: Asset?
    @State private var interest = false
    @State private var quantity = ""
    @State private var price = ""
    @State private var active = Field.quantity
    @State private var fresh = false
    @State private var accountID = ""
    @State private var date = Date()
    @State private var query = ""
    @State private var results: [JSONValue] = []
    @State private var before = Snapshot()
    @State private var saving = false
    @State private var error: String?
    private var palette: ThemePalette { ThemeStore.shared.palette(scheme) }
    private var account: Record? { model.accounts.first { $0.id == accountID } }
    private var currency: String { asset.flatMap { $0.currency.isEmpty ? nil : $0.currency } ?? account?["currency"].text ?? model.currency }
    private var total: Decimal? {
        guard let amount = Decimal(string: price) else { return nil }
        return intent.needsQuantity ? Decimal(string: quantity).map { $0 * amount } : amount
    }

    var body: some View {
        NavigationStack {
            Group {
                switch step {
                case .intent: intentStep
                case .asset: assetStep
                case .amount: amountStep
                case .done: doneStep
                case .full: ActivityEditor(defaultAccountID: accountID.isEmpty ? nil : accountID)
                }
            }
            .tint(palette.accent)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if step == .asset || (step == .amount && request.intent == nil) {
                    ToolbarItem(placement: .topBarLeading) { Button("Back", systemImage: "chevron.left") { back() } }
                }
                if step != .done && step != .full { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } } }
            }
        }
        .presentationDetents(step == .intent ? [.medium, .large] : [.large])
        .onAppear {
            accountID = model.accounts.first(where: { $0["isDefault"].flag })?.id ?? model.accounts.first?.id ?? ""
            if let holding = request.holding { choose(holding) }
            if let preset = request.intent, preset != .paste { pick(preset) }
        }
    }

    // MARK: What happened?
    private var intentStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("What happened?").font(.title2.weight(.bold))
                    Text("Pick one. You can fix details after.").font(.subheadline).foregroundStyle(.secondary)
                }.padding(.horizontal, 4)
                GlassEffectContainer(spacing: 10) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                        ForEach(AddIntent.tiles) { option in
                            let tint = option.tint(palette)
                            Button { pick(option) } label: {
                                VStack(spacing: 9) {
                                    Image(systemName: option.symbol).font(.body.weight(.semibold)).foregroundStyle(tint)
                                        .frame(width: 44, height: 44).background(tint.opacity(0.16), in: .circle)
                                    Text(option.title).font(.subheadline.weight(.semibold))
                                }.frame(maxWidth: .infinity).padding(.vertical, 16).contentShape(.rect)
                                    .glassEffect(.regular.interactive(), in: .rect(cornerRadius: Metrics.rowRadius))
                            }.buttonStyle(.plain)
                        }
                    }
                }
                NavigationLink { QuickAddView() } label: {
                    HStack(spacing: 12) {
                        Image(systemName: AddIntent.paste.symbol).foregroundStyle(palette.purple)
                            .frame(width: 44, height: 44).background(palette.purple.opacity(0.16), in: .circle)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(model.captureReviews > 0 ? "Paste a message · \(model.captureReviews) to review" : "Paste a bank or broker message").font(.body.weight(.semibold))
                            Text("We'll read it and fill everything in").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
                    }.padding(14).contentShape(.rect).glassEffect(.regular.interactive(), in: .rect(cornerRadius: Metrics.rowRadius))
                }.buttonStyle(.plain)
            }.padding(Metrics.page)
        }.navigationTitle("")
    }

    // MARK: Which asset?
    private var owned: [Record] {
        var seen = Set<String>()
        return model.holdings.filter { holding in
            let symbol = holding["instrument"]["symbol"].text
            guard !symbol.isEmpty, seen.insert(holding["instrument"]["id"].text).inserted else { return false }
            return query.isEmpty || symbol.localizedCaseInsensitiveContains(query) || holding["instrument"]["name"].text.localizedCaseInsensitiveContains(query)
        }
    }
    private var assetStep: some View {
        List {
            // Inline field: the system search bar stays presented across step changes and covers the keypad.
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search stocks, funds, crypto", text: $query).textInputAutocapitalization(.characters).autocorrectionDisabled().submitLabel(.search)
                if !query.isEmpty { Button("Clear search", systemImage: "xmark.circle.fill") { query = "" }.labelStyle(.iconOnly).foregroundStyle(.secondary).buttonStyle(.plain) }
            }.padding(.horizontal, 14).frame(minHeight: 44).glassEffect(.regular, in: .capsule)
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
            if intent == .income {
                Button { interest = true; asset = nil; enterAmount() } label: {
                    HStack(spacing: 12) { IconTile(symbol: "percent", tint: palette.up); Text("Interest or other cash income").font(.body.weight(.medium)) }
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                }.buttonStyle(.plain).listRowBackground(Color.clear)
            }
            if !owned.isEmpty {
                Section("Your holdings") {
                    ForEach(owned) { holding in
                        Button { choose(holding); enterAmount() } label: {
                            HStack(spacing: 12) {
                                SymbolTile(text: holding["instrument"]["symbol"].text, tint: palette.accent)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(holding["instrument"]["name"].text.isEmpty ? holding["instrument"]["symbol"].text : holding["instrument"]["name"].text).font(.body.weight(.medium)).lineLimit(1)
                                    Text("You hold " + holding["quantity"].text).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                                }
                                Spacer()
                                Text(money(holding["price"], currency: holding["localCurrency"].text)).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                            }.contentShape(.rect)
                        }.buttonStyle(.plain)
                    }
                }.listRowBackground(Color.clear)
            }
            if !results.isEmpty && intent != .sell {
                Section("Search results") {
                    ForEach(Array(results.enumerated()), id: \.offset) { _, result in
                        Button {
                            asset = Asset(id: result["existingAssetId"].text, symbol: result["symbol"].text, name: result["longName"].text,
                                          mic: result["exchangeMic"].text, currency: result["currency"].text, found: result)
                            enterAmount()
                        } label: {
                            HStack(spacing: 12) {
                                SymbolTile(text: result["symbol"].text, tint: palette.blue)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(result["longName"].text.isEmpty ? result["symbol"].text : result["longName"].text).font(.body.weight(.medium)).lineLimit(1)
                                    Text([result["symbol"].text, result["exchange"].text].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                        }.buttonStyle(.plain)
                    }
                }.listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain).scrollContentBackground(.hidden)
        .navigationTitle(intent.title + " what?")
        .task(id: query) {
            guard query.count > 1, intent != .sell else { results = []; return }
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            let encoded = query.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? query
            results = (try? await model.engine.request("/api/v1/market-data/search?query=" + encoded))?.values ?? []
        }
    }

    // MARK: How much?
    private var amountStep: some View {
        VStack(spacing: 14) {
            HStack(spacing: 8) {
                if intent.needsQuantity { field("Shares", value: quantity.isEmpty ? "0" : quantity, tag: .quantity) }
                field(intent.needsQuantity ? "Price each" : "Amount", value: price, tag: .price, prefix: currency)
            }
            HStack(spacing: 8) {
                Menu {
                    Picker("Account", selection: $accountID) { ForEach(model.accounts) { Text($0["name"].text).tag($0.id) } }
                } label: { Label(account?["name"].text ?? "Account", systemImage: "building.columns").font(.subheadline.weight(.medium)).padding(.horizontal, 14).frame(minHeight: 36) }
                    .glassEffect(.regular.interactive(), in: .capsule)
                DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: .date).labelsHidden()
                Spacer()
                if intent.needsQuantity, let total {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("Total").font(.caption).foregroundStyle(.secondary)
                        Text(total.formatted(.currency(code: currency))).font(.headline).monospacedDigit()
                    }
                }
            }
            if let error { Label(error, systemImage: "exclamationmark.circle").font(.footnote).foregroundStyle(.red).frame(maxWidth: .infinity, alignment: .leading) }
            Spacer(minLength: 0)
            GlassEffectContainer(spacing: 8) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(["1", "2", "3", "4", "5", "6", "7", "8", "9", ".", "0", "⌫"], id: \.self) { key in
                        Button { press(key) } label: {
                            Group { if key == "⌫" { Image(systemName: "delete.left") } else { Text(key) } }
                                .font(.title2.weight(.medium)).frame(maxWidth: .infinity, minHeight: 54).contentShape(.capsule)
                                .glassEffect(.regular.interactive(), in: .capsule)
                        }.buttonStyle(.plain).accessibilityLabel(key == "⌫" ? "Delete" : key)
                    }
                }
            }
            Button { Task { await save() } } label: {
                Text(saving ? "Saving…" : "Save").font(.headline).frame(maxWidth: .infinity, minHeight: 36)
            }.buttonStyle(.glassProminent).disabled(saving || (total ?? 0) <= 0 || accountID.isEmpty)
        }
        .padding(Metrics.page)
        .navigationTitle(intent.title + (asset.map { " " + ($0.name.isEmpty ? $0.symbol : $0.name) } ?? (interest ? " interest" : "")))
    }
    private func field(_ title: String, value: String, tag: Field, prefix: String = "") -> some View {
        Button { active = tag; fresh = true } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(title + (prefix.isEmpty ? "" : " · " + prefix)).font(.caption).foregroundStyle(.secondary)
                Text(value.isEmpty ? "0" : value).font(.system(.title, design: .rounded).weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 12)
                .background(palette.row, in: .rect(cornerRadius: 20))
                .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(active == tag && intent.needsQuantity ? palette.accent : .clear, lineWidth: 1.5))
        }.buttonStyle(.plain).accessibilityValue(value)
    }
    private func press(_ key: String) {
        let editingQuantity = intent.needsQuantity && active == .quantity
        var text = fresh ? "" : (editingQuantity ? quantity : price)
        fresh = false
        if key == "⌫" { text = String(text.dropLast()) }
        else if key == "." { if !text.contains(".") { text += text.isEmpty ? "0." : "." } }
        else if text.count < 12 { text += key }
        if editingQuantity { quantity = text } else { price = text }
    }

    // MARK: What it did
    private var current: Snapshot {
        let holding = asset.flatMap { chosen in model.holdings.first { $0["instrument"]["id"].text == chosen.id || $0["instrument"]["symbol"].text == chosen.symbol } }
        let held = holding?["quantity"].decimal
        let cost = holding?["costBasis"]["local"].decimal
        return Snapshot(quantity: held, average: held.flatMap { q in q == 0 ? nil : cost.map { $0 / q } },
                        weight: holding?["weight"].decimal, cash: model.valuation["summary"]["cashBalanceBase"].decimal)
    }
    private var doneStep: some View {
        let after = current
        // Holdings recalculate in the background after a trade; show progress until the new position lands.
        let settling = intent.needsQuantity && after.quantity == before.quantity
        let unit = asset.flatMap { $0.currency.isEmpty ? nil : $0.currency } ?? model.currency
        return VStack(spacing: 14) {
            Spacer(minLength: 0)
            Image(systemName: "checkmark").font(.largeTitle.weight(.bold)).foregroundStyle(palette.onAccent)
                .frame(width: 72, height: 72).background(palette.accent, in: .circle)
                .symbolEffect(.bounce, value: step == .done)
            Text(intent.title + (asset.map { " " + ($0.name.isEmpty ? $0.symbol : $0.name) } ?? "")).font(.title2.weight(.bold)).multilineTextAlignment(.center)
            if let total { Text(total.formatted(.currency(code: currency))).font(.subheadline).foregroundStyle(.secondary).monospacedDigit() }
            VStack(spacing: 0) {
                if intent.needsQuantity {
                    impact("Shares", before.quantity?.formatted() ?? "0", after.quantity?.formatted() ?? "0")
                    impact("Average cost", before.average?.formatted(.currency(code: unit)) ?? "—", after.average?.formatted(.currency(code: unit)) ?? "—")
                    impact("Share of portfolio", before.weight?.formatted(.percent.precision(.fractionLength(1))) ?? "—", after.weight?.formatted(.percent.precision(.fractionLength(1))) ?? "—")
                }
                impact("Cash", before.cash?.formatted(.currency(code: model.currency)) ?? "—", after.cash?.formatted(.currency(code: model.currency)) ?? "—")
            }.glassCard(padding: 4).opacity(settling ? 0.45 : 1).overlay { if settling { ProgressView("Updating your portfolio…").font(.footnote) } }
                .animation(.smooth, value: settling)
            Spacer(minLength: 0)
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Button { reset() } label: { Text("Add another").frame(maxWidth: .infinity, minHeight: 36) }.buttonStyle(.glass)
                    Button { dismiss() } label: { Text("Done").frame(maxWidth: .infinity, minHeight: 36) }.buttonStyle(.glassProminent)
                }.font(.headline)
            }
        }.padding(Metrics.page).navigationTitle("").interactiveDismissDisabled(false)
    }
    private func impact(_ title: String, _ from: String, _ to: String) -> some View {
        HStack {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            Spacer()
            Text(from).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.tertiary)
            Text(to).font(.body.weight(.semibold)).monospacedDigit()
        }.padding(.horizontal, 16).padding(.vertical, 12)
            .accessibilityElement(children: .ignore).accessibilityLabel("\(title), from \(from) to \(to)")
    }

    // MARK: Flow
    private func pick(_ option: AddIntent) {
        // Transfers, fees, taxes and splits keep the full form.
        if option == .more { step = .full; return }
        intent = option
        if option.needsAsset && asset == nil { step = .asset } else { enterAmount() }
    }
    private func choose(_ holding: Record) {
        asset = Asset(id: holding["instrument"]["id"].text, symbol: holding["instrument"]["symbol"].text, name: holding["instrument"]["name"].text,
                      currency: holding["localCurrency"].text)
        if let source = holding["sourceAccountIds"].values.first?.text, model.accounts.contains(where: { $0.id == source }) { accountID = source }
        if price.isEmpty { price = holding["price"].decimal.map { NSDecimalNumber(decimal: $0).stringValue } ?? "" }
    }
    private func enterAmount() {
        if !intent.needsQuantity { price = ""; active = .price } else { active = .quantity; fresh = false }
        before = current
        step = .amount
    }
    private func back() { if step == .amount && intent.needsAsset && request.holding == nil { step = .asset } else { step = .intent; asset = nil; interest = false; price = "" } }
    private func reset() { asset = nil; interest = false; quantity = ""; price = ""; error = nil; query = ""; step = .intent }
    private func save() async {
        saving = true; defer { saving = false }
        var body: [String: JSONValue] = ["accountId": .string(accountID), "activityType": .string(interest ? "INTEREST" : intent.activityType),
            "activityDate": .string(ISO8601DateFormatter().string(from: date)), "currency": .string(currency), "sourceSystem": .string("MANUAL")]
        if let total { body["amount"] = .string(NSDecimalNumber(decimal: total).stringValue) }
        if intent.needsQuantity { body["quantity"] = .string(quantity); body["unitPrice"] = .string(price) }
        if let asset {
            body["asset"] = asset.id.isEmpty
                ? .strings(["symbol": asset.symbol, "exchangeMic": asset.mic, "name": asset.name, "quoteCcy": asset.currency,
                            "instrumentType": asset.found["quoteType"].text, "providerId": asset.found["providerId"].text,
                            "providerSymbol": asset.found["providerSymbol"].text].filter { !$0.value.isEmpty })
                : .strings(["id": asset.id])
        }
        do { _ = try await model.mutate("/api/v1/activities", body: .object(body)); error = nil; step = .done }
        catch { self.error = error.localizedDescription }
    }
}

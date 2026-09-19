import SwiftUI

// What the user says happened, in their words. Everyday money comes first because that is
// what gets entered most; each case maps onto an activity type. The long tail keeps the full form.
enum AddIntent: String, Identifiable {
    case spent, received, moved, buy, sell, dividend, paste
    var id: String { rawValue }
    static let everyday: [AddIntent] = [.spent, .received, .moved]
    static let investing: [AddIntent] = [.buy, .sell, .dividend]
    var title: String {
        switch self { case .spent: "Spent"; case .received: "Received"; case .moved: "Moved"; case .buy: "Bought"
        case .sell: "Sold"; case .dividend: "Dividend"; case .paste: "Paste" }
    }
    var hint: String {
        switch self { case .spent: "Paid for something"; case .received: "Salary, refund, interest"; case .moved: "Between your accounts"
        default: "" }
    }
    var symbol: String {
        switch self { case .spent: "arrow.up.right"; case .received: "arrow.down.left"; case .moved: "arrow.left.arrow.right"
        case .buy: "cart"; case .sell: "tag"; case .dividend: "banknote"; case .paste: "doc.on.clipboard" }
    }
    var activityType: String {
        switch self { case .buy: "BUY"; case .sell: "SELL"; case .dividend: "DIVIDEND"; case .received: "DEPOSIT"; default: "WITHDRAWAL" }
    }
    // The taxonomy a cash entry is filed under, if any.
    var taxonomy: String? { self == .spent ? "spending_categories" : self == .received ? "income_sources" : nil }
    var needsAsset: Bool { self == .buy || self == .sell || self == .dividend }
    var needsQuantity: Bool { self == .buy || self == .sell }
    func tint(_ palette: ThemePalette) -> Color {
        switch self { case .spent: palette.down; case .received, .dividend: palette.up; case .moved, .paste: palette.purple
        case .buy: palette.blue; case .sell: palette.amber }
    }
}

struct AddFlow: View {
    let request: AddRequest
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    private enum Step { case intent, asset, amount, category, done, full }
    private enum Field { case quantity, price }
    private struct Asset { var id = "", symbol = "", name = "", mic = "", currency = ""; var found: JSONValue = .null }
    private struct Snapshot { var quantity: Decimal?, average: Decimal?, weight: Decimal?, cash: Decimal? }
    @State private var step = Step.intent
    @State private var intent = AddIntent.spent
    @State private var asset: Asset?
    @State private var quantity = ""
    @State private var price = ""
    @State private var active = Field.quantity
    @State private var fresh = false
    @State private var accountID = ""
    @State private var toAccountID = ""
    @State private var date = Date()
    @State private var query = ""
    @State private var results: [JSONValue] = []
    @State private var payee = ""
    @State private var categories: [Record] = []
    @State private var recentPayees: [String] = []
    @State private var filed: Record?
    // Accounts whose cash entries can be filed. Nil until loaded.
    @State private var tracked: Set<String>?
    @State private var notice: String?
    @State private var before = Snapshot()
    @State private var saving = false
    @State private var error: String?
    // Which category each payee was last filed under, so a repeat purchase is one tap.
    @AppStorage("add.payeeCategories") private var remembered = Data()
    private var palette: ThemePalette { ThemeStore.shared.palette(scheme) }
    private var account: Record? { model.accounts.first { $0.id == accountID } }
    private var toAccount: Record? { model.accounts.first { $0.id == toAccountID } }
    private var currency: String { asset.flatMap { $0.currency.isEmpty ? nil : $0.currency } ?? account?["currency"].text ?? model.currency }
    private var total: Decimal? {
        guard let amount = Decimal(string: price) else { return nil }
        return intent.needsQuantity ? Decimal(string: quantity).map { $0 * amount } : amount
    }
    // Only bank and card accounts can carry spending categories; the engine rejects the rest.
    private func banks(_ account: Record?) -> Bool { ["CASH", "CREDIT_CARD"].contains(account?["accountType"].text ?? "") }
    // Everyday money and investing each remember their own account, since they rarely share one.
    private var accountKey: String { intent.needsAsset ? "add.lastAccount.invest" : "add.lastAccount.cash" }
    private var memory: [String: String] { (try? JSONDecoder().decode([String: String].self, from: remembered)) ?? [:] }
    private var suggested: String? { memory[payee.trimmingCharacters(in: .whitespaces).lowercased()] }

    var body: some View {
        NavigationStack {
            Group {
                switch step {
                case .intent: intentStep
                case .asset: assetStep
                case .amount: amountStep
                case .category: categoryStep
                case .done: doneStep
                case .full: ActivityEditor(defaultAccountID: accountID.isEmpty ? nil : accountID)
                }
            }
            .tint(palette.accent)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if step == .asset || step == .category || (step == .amount && request.intent == nil) {
                    ToolbarItem(placement: .topBarLeading) { Button("Back", systemImage: "chevron.left") { back() } }
                }
                if step != .done && step != .full { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } } }
            }
        }
        .presentationDetents(step == .intent ? [.fraction(0.72), .large] : [.large])
        .onAppear {
            accountID = model.accounts.first(where: { $0["isDefault"].flag })?.id ?? model.accounts.first?.id ?? ""
            if let holding = request.holding { choose(holding) }
            if let preset = request.intent, preset != .paste { pick(preset) }
        }
    }

    // MARK: What happened?
    private var intentStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("What happened?").font(.title2.weight(.bold)).padding(.horizontal, 4)
                GlassEffectContainer(spacing: 10) {
                    VStack(alignment: .leading, spacing: 18) {
                        tiles(AddIntent.everyday, tall: true)
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Investments").sectionHeader()
                            tiles(AddIntent.investing, tall: false)
                        }
                        NavigationLink { QuickAddView() } label: {
                            HStack(spacing: 12) {
                                Image(systemName: AddIntent.paste.symbol).foregroundStyle(palette.purple)
                                    .frame(width: 40, height: 40).background(palette.purple.opacity(0.16), in: .circle)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(model.captureReviews > 0 ? "Paste a message · \(model.captureReviews) to review" : "Paste a bank or broker message").font(.subheadline.weight(.semibold))
                                    Text("We'll read it and fill everything in").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
                            }.padding(12).contentShape(.rect).glassEffect(.regular.interactive(), in: .rect(cornerRadius: Metrics.rowRadius))
                        }.buttonStyle(.plain)
                    }
                }
                Button("Fee, tax, split or something else") { step = .full }
                    .font(.footnote.weight(.medium)).frame(maxWidth: .infinity)
            }.padding(Metrics.page)
        }.navigationTitle("")
    }
    private func tiles(_ options: [AddIntent], tall: Bool) -> some View {
        HStack(spacing: 10) {
            ForEach(options) { option in
                let tint = option.tint(palette)
                Button { pick(option) } label: {
                    VStack(spacing: tall ? 8 : 6) {
                        Image(systemName: option.symbol).font((tall ? Font.title3 : .body).weight(.semibold)).foregroundStyle(tint)
                            .frame(width: tall ? 48 : 38, height: tall ? 48 : 38).background(tint.opacity(0.16), in: .circle)
                        Text(option.title).font(tall ? .body.weight(.semibold) : .subheadline.weight(.semibold))
                        if tall { Text(option.hint).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center).lineLimit(2, reservesSpace: true) }
                    }.frame(maxWidth: .infinity).padding(.vertical, tall ? 16 : 12).padding(.horizontal, 6).contentShape(.rect)
                        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: Metrics.rowRadius))
                }.buttonStyle(.plain).accessibilityLabel(option.title).accessibilityHint(option.hint)
            }
        }
    }

    // MARK: Which asset?
    private var owned: [Record] {
        var seen = Set<String>()
        return model.holdings.filter { holding in
            let symbol = holding["instrument"]["symbol"].text
            guard !symbol.isEmpty, holding["holdingType"].text != "cash", seen.insert(holding["instrument"]["id"].text).inserted else { return false }
            return query.isEmpty || symbol.localizedCaseInsensitiveContains(query) || holding["instrument"]["name"].text.localizedCaseInsensitiveContains(query)
        }
    }
    private var assetStep: some View {
        List {
            InlineSearchField(text: $query, prompt: intent == .buy ? "Search stocks, funds, crypto" : "Search your holdings")
                .textInputAutocapitalization(.characters).listRowBackground(Color.clear).listRowSeparator(.hidden)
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
            } else if intent != .buy {
                Text("Nothing here yet. You can only \(intent == .sell ? "sell" : "record a dividend for") something you hold.")
                    .font(.subheadline).foregroundStyle(.secondary).listRowBackground(Color.clear)
            }
            if !results.isEmpty && intent == .buy {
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
        .navigationTitle(intent == .dividend ? "Dividend from?" : intent.title + " what?")
        .task(id: query) {
            guard query.count > 1, intent == .buy else { results = []; return }
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            let encoded = query.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? query
            results = (try? await model.engine.request("/api/v1/market-data/search?query=" + encoded))?.values ?? []
        }
    }

    // MARK: How much?
    private var files: Bool { intent.taxonomy != nil }
    private var amountStep: some View {
        VStack(spacing: 14) {
            if intent.needsQuantity {
                HStack(spacing: 8) {
                    field("Shares", value: quantity, tag: .quantity)
                    field("Price each · " + currency, value: price, tag: .price)
                }
            } else {
                // One number is the whole question, so it gets the whole stage.
                VStack(spacing: 2) {
                    Text((Decimal(string: price) ?? 0).formatted(.currency(code: currency).precision(.fractionLength(0...2))))
                        .font(.system(size: 52, weight: .semibold, design: .rounded)).monospacedDigit().minimumScaleFactor(0.4).lineLimit(1)
                        .foregroundStyle(price.isEmpty ? .secondary : .primary).contentTransition(.numericText())
                        .accessibilityLabel("Amount").accessibilityValue(price)
                    if price.hasSuffix(".") { Text("…decimals").font(.caption).foregroundStyle(.secondary) }
                }.frame(maxWidth: .infinity).padding(.vertical, 10)
            }
            if intent == .moved {
                HStack(spacing: 8) {
                    accountMenu("From", selection: $accountID, excluding: "")
                    Image(systemName: "arrow.right").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                    accountMenu("To", selection: $toAccountID, excluding: accountID)
                }
                DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: .date).font(.subheadline)
            } else {
                HStack(spacing: 8) {
                    accountMenu(intent == .spent ? "From" : intent == .received ? "Into" : "Account", selection: $accountID, excluding: "")
                    DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: .date).labelsHidden()
                    Spacer(minLength: 0)
                    if intent.needsQuantity, let total {
                        VStack(alignment: .trailing, spacing: 0) {
                            Text("Total").font(.caption).foregroundStyle(.secondary)
                            Text(total.formatted(.currency(code: currency))).font(.headline).monospacedDigit()
                        }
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
            Button { if files { enterCategory() } else { Task { await save(category: nil) } } } label: {
                Text(saving ? "Saving…" : files ? "Next" : "Save").font(.headline).frame(maxWidth: .infinity, minHeight: 36)
            }.buttonStyle(.glassProminent)
                .disabled(saving || (total ?? 0) <= 0 || accountID.isEmpty || (intent == .moved && (toAccountID.isEmpty || toAccountID == accountID)))
        }
        .padding(Metrics.page)
        .navigationTitle(intent == .moved ? "Move money" : intent.title + (asset.map { " " + ($0.name.isEmpty ? $0.symbol : $0.name) } ?? ""))
    }
    private func accountMenu(_ role: String, selection: Binding<String>, excluding: String) -> some View {
        let chosen = model.accounts.first { $0.id == selection.wrappedValue }
        return Menu {
            Picker(role, selection: selection) { ForEach(model.accounts.filter { $0.id != excluding }) { Text($0["name"].text).tag($0.id) } }
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(role).font(.caption2).foregroundStyle(.secondary)
                Text(chosen?["name"].text ?? "Choose").font(.subheadline.weight(.semibold)).lineLimit(1)
            }.frame(maxWidth: intent == .moved ? .infinity : nil, alignment: .leading).padding(.horizontal, 14).frame(minHeight: 44).contentShape(.capsule)
        }.glassEffect(.regular.interactive(), in: .capsule).accessibilityLabel(role + " account")
    }
    private func field(_ title: String, value: String, tag: Field) -> some View {
        Button { active = tag; fresh = true } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(value.isEmpty ? "0" : value).font(.system(.title, design: .rounded).weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 12)
                .background(palette.row, in: .rect(cornerRadius: 20))
                .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(active == tag ? palette.accent : .clear, lineWidth: 1.5))
        }.buttonStyle(.plain).accessibilityLabel(title).accessibilityValue(value)
    }
    private func press(_ key: String) {
        let editingQuantity = intent.needsQuantity && active == .quantity
        var text = fresh ? "" : (editingQuantity ? quantity : price)
        fresh = false
        if key == "⌫" { text = String(text.dropLast()) }
        else if key == "." { if !text.contains(".") { text += text.isEmpty ? "0." : "." } }
        else if text.count < 12 { text += key }
        withAnimation(.snappy(duration: 0.15)) { if editingQuantity { quantity = text } else { price = text } }
    }

    // MARK: What was it for?
    private var categoryStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // The entry so far, so the amount is never out of sight while filing it.
                Button { step = .amount } label: {
                    HStack {
                        Text((total ?? 0).formatted(.currency(code: currency))).font(.title3.weight(.semibold)).monospacedDigit()
                        Text((intent == .spent ? "from " : "into ") + (account?["name"].text ?? "")).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                        Spacer()
                        Image(systemName: "pencil").font(.footnote).foregroundStyle(.secondary)
                    }.padding(.horizontal, 16).frame(minHeight: 48).contentShape(.capsule).glassEffect(.regular.interactive(), in: .capsule)
                }.buttonStyle(.plain).accessibilityHint("Edit amount")
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: intent == .spent ? "storefront" : "person").foregroundStyle(.secondary)
                        TextField(intent == .spent ? "Where? (optional)" : "Who from? (optional)", text: $payee).submitLabel(.done)
                    }.padding(.horizontal, 14).frame(minHeight: 44).background(Color.primary.opacity(0.06), in: .capsule)
                    if !recentPayees.isEmpty && payee.isEmpty {
                        ScrollView(.horizontal) {
                            HStack(spacing: 6) {
                                ForEach(recentPayees, id: \.self) { name in
                                    Button(name) { payee = name }.font(.footnote.weight(.medium)).lineLimit(1)
                                        .padding(.horizontal, 12).frame(minHeight: 32).background(Color.primary.opacity(0.06), in: .capsule).buttonStyle(.plain)
                                }
                            }
                        }.scrollIndicators(.hidden)
                    }
                }
                if let error { Label(error, systemImage: "exclamationmark.circle").font(.footnote).foregroundStyle(.red) }
                if !banks(account) {
                    Text("Categories apply to bank and card accounts. \(account?["name"].text ?? "This account") is neither, so this is saved as a plain entry.")
                        .font(.footnote).foregroundStyle(.secondary)
                } else if tracked?.contains(accountID) == false {
                    // Categories belong to spending tracking, which is chosen per account.
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Categories are off for \(account?["name"].text ?? "this account")").font(.body.weight(.semibold))
                        Text("Turn on spending tracking for it to file entries under Groceries, Bills and the rest, and to see monthly spending in Plan.")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Button { Task { await track() } } label: { Text("Turn on for this account").frame(maxWidth: .infinity, minHeight: 32) }
                            .buttonStyle(.glassProminent).disabled(saving)
                    }.padding(16).background(Color.primary.opacity(0.06), in: .rect(cornerRadius: 20))
                } else {
                Text(intent == .spent ? "Tap what it was for to save" : "Tap where it came from to save").sectionHeader()
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(sortedCategories) { category in
                        let tint = category["color"].text.isEmpty ? palette.accent : Color(hex: String(category["color"].text.drop { $0 == "#" }.prefix(6)))
                        let hot = category.id == suggested
                        Button { Task { await save(category: category) } } label: {
                            VStack(spacing: 7) {
                                Image(systemName: categorySymbol(category["icon"].text)).font(.body.weight(.semibold)).foregroundStyle(tint)
                                    .frame(width: 40, height: 40).background(tint.opacity(0.16), in: .circle)
                                Text(category["name"].text).font(.caption.weight(.semibold)).multilineTextAlignment(.center).lineLimit(2, reservesSpace: true)
                            }.frame(maxWidth: .infinity).padding(.vertical, 12).padding(.horizontal, 4)
                                .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: 20))
                                .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(hot ? palette.accent : .clear, lineWidth: 2))
                                .overlay(alignment: .topTrailing) {
                                    if hot {
                                        Text("Last time").font(.system(size: 9, weight: .bold)).padding(.horizontal, 6).padding(.vertical, 2)
                                            .background(palette.accent, in: .capsule).foregroundStyle(palette.onAccent).offset(x: -6, y: -6)
                                    }
                                }
                                .contentShape(.rect)
                        }.buttonStyle(.plain).disabled(saving)
                    }
                }
                }
                Button { Task { await save(category: nil) } } label: {
                    Text(saving ? "Saving…" : banks(account) ? "Save without a category" : "Save").frame(maxWidth: .infinity, minHeight: 32)
                }.buttonStyle(.glass).disabled(saving)
            }.padding(Metrics.page)
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(intent == .spent ? "What was it for?" : "Where from?")
        .task(id: intent) { await loadFiling() }
    }
    // The suggestion leads; everything else keeps the order the user set on their server.
    private var sortedCategories: [Record] {
        let top = categories.filter { $0["parentId"].text.isEmpty }.sorted { ($0["sortOrder"].decimal ?? 0) < ($1["sortOrder"].decimal ?? 0) }
        guard let suggested, let lead = top.first(where: { $0.id == suggested }) else { return top }
        return [lead] + top.filter { $0.id != suggested }
    }
    // Categories carry Lucide icon names from the web app; map the seeded ones to SF Symbols.
    private func categorySymbol(_ lucide: String) -> String {
        ["Home": "house", "ShoppingCart": "cart", "UtensilsCrossed": "fork.knife", "Car": "car", "ShoppingBag": "bag", "Film": "film",
         "Heart": "heart", "FileText": "doc.text", "User": "person", "GraduationCap": "graduationcap", "Plane": "airplane", "Gift": "gift",
         "CreditCard": "creditcard", "Briefcase": "briefcase", "TrendingUp": "chart.line.uptrend.xyaxis", "PiggyBank": "banknote",
         "Laptop": "laptopcomputer", "Coffee": "cup.and.saucer", "Fuel": "fuelpump", "Wallet": "wallet.bifold"][lucide] ?? "tag"
    }
    private func loadFiling() async {
        guard let taxonomy = intent.taxonomy else { return }
        if let settings = try? await model.engine.request("/api/v1/spending/settings") {
            tracked = settings["enabled"].flag ? Set(settings["accountIds"].values.map(\.text)) : []
        }
        categories = (try? await model.engine.request("/api/v1/taxonomies/" + taxonomy))?["categories"].values.map(Record.init) ?? []
        let body: JSONValue = .object(["page": .number(0), "pageSize": .number(60), "sort": .object(["id": .string("date"), "desc": .bool(true)])])
        let rows = (try? await model.engine.request("/api/v1/activities/search", method: "POST", body: body))?["data"].values ?? []
        var seen = Set<String>()
        recentPayees = rows.filter { $0["activityType"].text == intent.activityType }.map { $0["comment"].text.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }.prefix(8).map { $0 }
    }

    // MARK: What it did
    private var current: Snapshot {
        let holding = asset.flatMap { chosen in model.holdings.first { $0["instrument"]["id"].text == chosen.id || $0["instrument"]["symbol"].text == chosen.symbol } }
        let held = holding?["quantity"].decimal
        let cost = holding?["costBasis"]["local"].decimal
        return Snapshot(quantity: held, average: held.flatMap { q in q == 0 ? nil : cost.map { $0 / q } },
                        weight: holding?["weight"].decimal, cash: model.valuation["summary"]["cashBalanceBase"].decimal)
    }
    private func balance(_ id: String) -> String {
        guard let row = model.valuation["accounts"].values.first(where: { $0["accountId"].text == id }),
              let code = model.accounts.first(where: { $0.id == id })?["currency"].text else { return "—" }
        return money(row["totalValue"], currency: code)
    }
    private var doneStep: some View {
        let after = current
        // Holdings recalculate in the background after a trade; show progress until the new position lands.
        let settling = intent.needsQuantity && after.quantity == before.quantity
        let unit = asset.flatMap { $0.currency.isEmpty ? nil : $0.currency } ?? model.currency
        let subject = asset.map { $0.name.isEmpty ? $0.symbol : $0.name } ?? (payee.isEmpty ? filed?["name"].text : payee)
        let joiner = intent == .spent ? (payee.isEmpty ? " on " : " at ") : intent == .received ? " from " : " "
        return VStack(spacing: 14) {
            Spacer(minLength: 0)
            Image(systemName: "checkmark").font(.largeTitle.weight(.bold)).foregroundStyle(palette.onAccent)
                .frame(width: 72, height: 72).background(palette.accent, in: .circle)
                .symbolEffect(.bounce, value: step == .done)
            Text(intent == .moved ? "Moved to " + (toAccount?["name"].text ?? "") : intent.title + (subject.map { joiner + $0 } ?? ""))
                .font(.title2.weight(.bold)).multilineTextAlignment(.center)
            HStack(spacing: 6) {
                if let total { Text(total.formatted(.currency(code: currency))).monospacedDigit() }
                if let filed, !payee.isEmpty { Text("· " + filed["name"].text) }
            }.font(.subheadline).foregroundStyle(.secondary)
            if let notice { Label(notice, systemImage: "exclamationmark.circle").font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center) }
            VStack(spacing: 0) {
                if intent.needsQuantity {
                    impact("Shares", before.quantity?.formatted() ?? "0", after.quantity?.formatted() ?? "0")
                    impact("Average cost", before.average?.formatted(.currency(code: unit)) ?? "—", after.average?.formatted(.currency(code: unit)) ?? "—")
                    impact("Share of portfolio", before.weight?.formatted(.percent.precision(.fractionLength(1))) ?? "—", after.weight?.formatted(.percent.precision(.fractionLength(1))) ?? "—")
                }
                if intent == .moved {
                    result(account?["name"].text ?? "From", balance(accountID))
                    result(toAccount?["name"].text ?? "To", balance(toAccountID))
                } else if intent.needsAsset {
                    impact("Cash", before.cash?.formatted(.currency(code: model.currency)) ?? "—", after.cash?.formatted(.currency(code: model.currency)) ?? "—")
                } else {
                    result((account?["name"].text ?? "Account") + " now", balance(accountID))
                }
            }.glassCard(padding: 4).opacity(settling ? 0.45 : 1).overlay { if settling { ProgressView("Updating your portfolio…").font(.footnote) } }
                .animation(.smooth, value: settling)
            Spacer(minLength: 0)
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Button { reset() } label: { Text("Add another").frame(maxWidth: .infinity, minHeight: 36) }.buttonStyle(.glass)
                    Button { dismiss() } label: { Text("Done").frame(maxWidth: .infinity, minHeight: 36) }.buttonStyle(.glassProminent)
                }.font(.headline)
            }
        }.padding(Metrics.page).navigationTitle("")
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
    private func result(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            Spacer()
            Text(value).font(.body.weight(.semibold)).monospacedDigit().contentTransition(.numericText())
        }.padding(.horizontal, 16).padding(.vertical, 12).accessibilityElement(children: .combine)
    }

    // MARK: Flow
    private func pick(_ option: AddIntent) {
        intent = option
        if request.holding == nil {
            let last = UserDefaults.standard.string(forKey: accountKey).flatMap { id in model.accounts.first { $0.id == id } }
            let fitting = model.accounts.first { banks($0) != option.needsAsset }
            if let choice = last ?? fitting { accountID = choice.id }
        }
        if option == .moved, toAccountID.isEmpty || toAccountID == accountID { toAccountID = model.accounts.first { $0.id != accountID }?.id ?? "" }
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
    private func enterCategory() { error = nil; step = .category }
    private func back() {
        if step == .category { step = .amount }
        else if step == .amount && intent.needsAsset && request.holding == nil { step = .asset }
        else { step = .intent; asset = nil; price = "" }
    }
    private func track() async {
        saving = true; defer { saving = false }
        let ids = (tracked ?? []).union([accountID]).sorted().map(JSONValue.string)
        do {
            _ = try await model.mutate("/api/v1/spending/settings", method: "PUT", body: .object(["enabled": .bool(true), "accountIds": .array(ids)]))
            tracked = (tracked ?? []).union([accountID]); error = nil
        } catch { self.error = error.localizedDescription }
    }
    private func reset() { notice = nil; asset = nil; quantity = ""; price = ""; payee = ""; filed = nil; error = nil; query = ""; step = .intent }
    private func save(category: Record?) async {
        saving = true; defer { saving = false }
        let stamp = ISO8601DateFormatter().string(from: date)
        let name = payee.trimmingCharacters(in: .whitespaces)
        do {
            if intent == .moved {
                guard let total, let from = account, let to = toAccount else { return }
                guard from["currency"].text == to["currency"].text else {
                    error = "These accounts use different currencies. Use “something else” on the first screen to enter both amounts."; return
                }
                let amount = NSDecimalNumber(decimal: total).stringValue
                _ = try await model.mutate("/api/v1/activities/transfer-pair", body: .strings([
                    "fromAccountId": from.id, "toAccountId": to.id, "activityDate": stamp, "sourceAmount": amount, "destinationAmount": amount,
                    "sourceCurrency": from["currency"].text, "destinationCurrency": to["currency"].text, "transferMode": "cash"]))
            } else {
                var body: [String: JSONValue] = ["accountId": .string(accountID), "activityType": .string(intent.activityType),
                    "activityDate": .string(stamp), "currency": .string(currency), "sourceSystem": .string("MANUAL")]
                if let total { body["amount"] = .string(NSDecimalNumber(decimal: total).stringValue) }
                if intent.needsQuantity { body["quantity"] = .string(quantity); body["unitPrice"] = .string(price) }
                // The note is the row's title in every list, so an unnamed entry borrows its category's name.
                if files, let title = name.isEmpty ? category?["name"].text : name { body["notes"] = .string(title) }
                if let asset {
                    body["asset"] = asset.id.isEmpty
                        ? .strings(["symbol": asset.symbol, "exchangeMic": asset.mic, "name": asset.name, "quoteCcy": asset.currency,
                                    "instrumentType": asset.found["quoteType"].text, "providerId": asset.found["providerId"].text,
                                    "providerSymbol": asset.found["providerSymbol"].text].filter { !$0.value.isEmpty })
                        : .strings(["id": asset.id])
                }
                let created = try await model.mutate("/api/v1/activities", body: .object(body))
                // The entry exists from here on. A category that will not stick is reported, never retried as a second entry.
                var kept = category
                if let category, let taxonomy = intent.taxonomy, !created["id"].text.isEmpty {
                    do {
                        _ = try await model.mutate("/api/v1/spending/activities/" + created["id"].text + "/assignments", method: "PUT",
                                                   body: .strings(["taxonomyId": taxonomy, "categoryId": category.id]))
                    } catch { kept = nil; notice = "Saved, but the category could not be set: " + error.localizedDescription }
                    if kept != nil, !name.isEmpty { var map = memory; map[name.lowercased()] = category.id; remembered = (try? JSONEncoder().encode(map)) ?? Data() }
                }
                filed = kept
            }
            UserDefaults.standard.set(accountID, forKey: accountKey)
            error = nil; step = .done
        } catch { self.error = error.localizedDescription }
    }
}

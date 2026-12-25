import SwiftUI

/// «Склад» (#905): what the farm has on hand, product by product, and the
/// way in for what arrives.
///
/// Every role but a mechanisator's sees it (`AppSurface.isOperatorAllowed`),
/// on a farm with the INVENTORY module (`BottomTabsStore.permitted`). Those
/// who may write have «Нова доставка», «Преброй» and the prices.
struct InventoryView: View {
    var body: some View {
        RoutedStack {
            InventoryScreen()
        }
    }
}

/// A product's page, as a value for the stack.
struct StockProductRoute: Hashable, Sendable {
    let id: String
}

private struct InventoryScreen: View {
    @State private var store = InventoryStore()
    @State private var people = CurrentUserStore.shared
    @State private var query = ""
    @State private var receiving = false
    @State private var changes = StockChanges.shared
    @State private var flags = FeatureFlags.shared
    @State private var counting = false
    /// When the diary started deducting (#906); nil until it is read.
    @State private var use: StockCountView?
    @State private var counted: String?

    private var mayWrite: Bool { people.user?.mayWrite == true }
    private var mayCount: Bool { mayWrite && flags.isOn(InventoryAPI.countFlag) }

    var body: some View {
        content
            // The list has the page's colour itself; the empty, loading and
            // failed pages stood on the system's black.
            .pageBackground()
            .navigationTitle("Склад")
            .appMenu()
            .toolbar {
                if mayWrite {
                    ScreenAction(title: "Нова доставка", spoken: A11y.Spoken.newDelivery) { receiving = true }
                }
                if mayCount {
                    BarActions([
                        BarAction("Преброяване", systemImage: "checklist",
                                  spoken: A11y.spokenNames("Преброяване", "Преброй", "Count")) { counting = true },
                    ])
                }
            }
            .navigationDestination(for: StockProductRoute.self) { route in
                StockProductView(id: route.id, store: store).floatingBack()
            }
            .sheet(isPresented: $receiving) { StockReceiptView() }
            .sheet(isPresented: $counting) { FirstCountView { counted = $0 } }
            .alert("Преброяването е записано", isPresented: Binding(get: { counted != nil }, set: { if !$0 { counted = nil } }),
                   presenting: counted) { _ in
                Button("Затвори", role: .cancel) {}
            } message: { Text($0) }
            // Again after every write: the count is one of them.
            .task(id: UseKey(offered: mayCount, revision: changes.revision)) {
                guard mayCount else { return use = nil }
                if let read = try? await InventoryAPI.countView() { use = read }
            }
            .task { if store.stock.value == nil { await store.load() } }
            // Saved or not known, from here, from a product or from the
            // conversation: either way the shelves are read again.
            .onChange(of: changes.revision) { Task { await store.load(showCachedFirst: false) } }
            .task { _ = await people.load() }
    }

    @ViewBuilder
    private var content: some View {
        switch store.stock {
        case .loading:
            ProgressView("Зареждане…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            ErrorState(message: message) { await store.load() }
        case .loaded(let stock, _):
            let products = stock.products
            if products.isEmpty, !stock.incomplete {
                empty
            } else {
                list(products, incomplete: stock.incomplete)
            }
        }
    }

    private var empty: some View {
        EmptyState(
            "Складът е празен",
            icon: "shippingbox",
            message: mayCount
                ? "Пребройте какво имате, или запишете първата доставка."
                : mayWrite ? "Запишете първата доставка: какво е дошло и колко."
                : "Тук ще са продуктите, когато някой запише доставка."
        ) {
            if mayWrite {
                Button("Нова доставка") { receiving = true }
                    .prominentButton()
                    .controlSize(.large)
                    .accessibilityInputLabels(A11y.Spoken.newDelivery)
            }
            if mayCount {
                Button("Преброяване") { counting = true }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .accessibilityInputLabels(A11y.spokenNames("Преброяване", "Преброй", "Count"))
            }
        }
    }

    private struct UseKey: Hashable {
        let offered: Bool
        let revision: Int
    }

    private func list(_ products: [StockProduct], incomplete: Bool) -> some View {
        let found = StockProduct.search(query, in: products)
        return List {
            Group {
                SearchField(text: $query, prompt: "Име на продукт", title: "Търсене в склада") {}
                    .listRowSeparator(.hidden)
                if let use, query.isEmpty { StockUseNotice(from: use.stockUseFrom) { counting = true } }
                if incomplete {
                    RefusalNote(
                        text: "Не всички партиди се заредиха. Количествата може да са непълни.",
                        icon: "exclamationmark.triangle"
                    )
                }
                if found.isEmpty {
                    RefusalNote(text: "Няма продукт с това име.", icon: "magnifyingglass")
                }
                ForEach(found) { product in
                    NavigationLink(value: StockProductRoute(id: product.id)) {
                        StockProductRow(product: product)
                    }
                }
            }
            .pageRow()
        }
        .listStyle(.plain)
        .pageBackground()
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await PullToRefresh.bounded { await store.load(showCachedFirst: false) } }
    }
}

/// One product: what it is, how much, and whether to order.
private struct StockProductRow: View {
    let product: StockProduct

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(product.name)
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)
            AdaptiveRow {
                Text(StockCategory.label(for: product.category))
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                Spacer(minLength: 8)
                Text(product.totalText)
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .fixedSize(horizontal: false, vertical: true)
            }
            StockLevelChips(product: product)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

/// «под минимума» and «под нулата»: a word as well as a colour.
struct StockLevelChips: View {
    let product: StockProduct

    var body: some View {
        if product.negative {
            CategoryChip(text: "под нулата", foreground: Palette.Chip.inputText, background: Palette.Chip.inputFill)
        } else if product.low {
            CategoryChip(text: "под минимума", foreground: Palette.Chip.inputText, background: Palette.Chip.inputFill)
        }
    }
}

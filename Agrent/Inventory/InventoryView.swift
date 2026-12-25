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

    private var mayWrite: Bool { people.user?.mayWrite == true }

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
            }
            .navigationDestination(for: StockProductRoute.self) { route in
                StockProductView(id: route.id, store: store).floatingBack()
            }
            .sheet(isPresented: $receiving) { StockReceiptView() }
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
            message: mayWrite
                ? "Запишете първата доставка: какво е дошло и колко."
                : "Тук ще са продуктите, когато някой запише доставка."
        ) {
            if mayWrite {
                Button("Нова доставка") { receiving = true }
                    .prominentButton()
                    .controlSize(.large)
                    .accessibilityInputLabels(A11y.Spoken.newDelivery)
            }
        }
    }

    private func list(_ products: [StockProduct], incomplete: Bool) -> some View {
        let found = StockProduct.search(query, in: products)
        return List {
            Group {
                SearchField(text: $query, prompt: "Име на продукт", title: "Търсене в склада") {}
                    .listRowSeparator(.hidden)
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

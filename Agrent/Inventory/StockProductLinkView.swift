import SwiftUI

/// A product named by id alone: the assistant's (#3927 in agri-saas). Reads
/// the store first, then shows the product as a row's tap would.
struct StockProductLinkView: View {
    let id: String
    @State private var store = InventoryStore()
    @State private var changes = StockChanges.shared

    var body: some View {
        Group {
            switch store.stock {
            case .loading:
                ProgressView("Зареждане…").frame(maxWidth: .infinity, maxHeight: .infinity).pageBackground()
            case .failed(let message):
                ErrorState(message: message) { await store.load() }.pageBackground()
            case .loaded:
                if store.product(id) == nil {
                    // In the catalogue, and nothing of it was ever delivered,
                    // or its last lot is gone.
                    EmptyState("Няма наличност", icon: "shippingbox", message: "В склада няма партида от този продукт.")
                        .pageBackground()
                        .inlineTitle("Продукт")
                } else {
                    StockProductView(id: id, store: store)
                }
            }
        }
        .task { if store.stock.value == nil { await store.load() } }
        .onChange(of: changes.revision) { Task { await store.load(showCachedFirst: false) } }
    }
}

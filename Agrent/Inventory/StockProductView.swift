import SwiftUI

/// One product of «Склад»: what there is of it in all, and each of its
/// lots, with «Преброй» and the price (#905).
struct StockProductView: View {
    let id: String
    let store: InventoryStore

    @State private var people = CurrentUserStore.shared
    @State private var sheet: Sheet?

    private enum Sheet: Identifiable {
        case delivery
        case count(InventoryLot)
        case price(InventoryLot)
        case edit

        var id: String {
            switch self {
            case .delivery: "delivery"
            case .count(let lot): "count-\(lot.id)"
            case .price(let lot): "price-\(lot.id)"
            case .edit: "edit"
            }
        }
    }

    private var mayWrite: Bool { people.user?.mayWrite == true }

    var body: some View {
        Group {
            if let product = store.product(id) {
                page(product)
            } else {
                // Read again without it: its last lot is gone.
                EmptyState("Няма такъв продукт", icon: "shippingbox",
                           message: "Вече не е в склада. Върнете се към списъка.")
                    .pageBackground()
            }
        }
        .inlineTitle("Продукт")
        .toolbar {
            if mayWrite, store.product(id) != nil {
                ScreenAction(title: "Нова доставка", spoken: A11y.Spoken.newDelivery) { sheet = .delivery }
                BarActions([
                    BarAction(ProductEditView.title, systemImage: "pencil",
                              spoken: A11y.spokenNames(ProductEditView.title, "Промени", "Edit")) { sheet = .edit },
                ])
            }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .delivery:
                StockReceiptView(presetID: id)
            case .count(let lot):
                StockCountSheet(lot: lot)
            case .price(let lot):
                StockPriceSheet(lot: lot)
            case .edit:
                ProductEditByHand(recordID: id)
            }
        }
    }

    private func page(_ product: StockProduct) -> some View {
        List {
            FormListSection("Наличност") {
                Text(product.name)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                FormFact(label: "Вид", value: StockCategory.label(for: product.category))
                // One line per unit: kilograms and litres are never added up.
                ForEach(product.totals, id: \.unitID) { total in
                    FormFact(label: "Налично", value: total.text)
                }
                if product.negative || product.low { StockLevelChips(product: product) }
                if product.negative {
                    StockFormNote("Записано е, че е взето повече, отколкото е дошло. "
                        + "Преброите партидата или запишете липсващата доставка.")
                }
            }
            ForEach(product.lots) { lot in
                FormListSection(lot.heading) {
                    StockLotRows(lot: lot)
                    if mayWrite { actions(lot) }
                }
            }
        }
        .formList()
        .pageBackground()
        .refreshable { await PullToRefresh.bounded { await store.load(showCachedFirst: false) } }
    }

    @ViewBuilder
    private func actions(_ lot: InventoryLot) -> some View {
        let priceTitle = lot.unitCostAmount == nil ? "Въведи цена" : "Промени цената"
        Button { sheet = .count(lot) } label: { actionLabel("Преброй", icon: "number") }
            .foregroundStyle(Palette.Gold.text)
            // Which lot is in the name, not a hint: hints are read late and
            // can be off, and every lot has the same two actions.
            .accessibilityLabel("Преброй, \(lot.spokenName)")
            .accessibilityInputLabels(A11y.spokenNames("Преброй", "Count"))
        Button { sheet = .price(lot) } label: { actionLabel(priceTitle, icon: "eurosign.circle") }
            .foregroundStyle(Palette.Gold.text)
            .accessibilityLabel("\(priceTitle), \(lot.spokenName)")
            .accessibilityInputLabels(A11y.spokenNames(priceTitle, "Цена", "Price"))
    }

    private func actionLabel(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
    }
}

/// What a lot is: on hand, when it came, until when it is good, its price.
private struct StockLotRows: View {
    let lot: InventoryLot

    var body: some View {
        FormFact(label: "Налично", value: lot.amountText)
        if let received = BgDate.parseInstantOrDay(lot.receivedAt) {
            FormFact(label: "Получена", value: BgDate.full(received))
        }
        if let expiry = lot.expiry {
            let expired = StockProduct.isExpired(expiry)
            FormFact(label: "Годна до", value: BgDate.full(expiry) + (expired ? " (изтекъл срок)" : ""),
                     emphasis: expired)
        }
        FormFact(label: "Цена", value: lot.priceText)
    }
}

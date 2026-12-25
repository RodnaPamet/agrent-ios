import Foundation

/// The words of «От таблица», the website's own (agri-saas `tables`).
enum TableText {
    static let title = "От таблица"
    static let reading = "Таблицата се чете…"
    static let stopped = "Записът прекъсна. Натиснете „Запиши“ отново. Нищо няма да се запише два пъти."
    static let noColumn = "Няма такава колона"
    static let askDayOrder = "Как са написани датите, например 05/06?"
    static let personal = "ЕГН не се четат и не се записват."

    static func field(_ name: String) -> String {
        [
            "product": "Продукт", "quantity": "Количество", "unit": "Мярка", "unitPrice": "Цена за мярка",
            "totalPrice": "Обща стойност", "category": "Вид", "supplier": "Доставчик", "lot": "Партида",
            "receivedOn": "Доставено на", "expiresOn": "Срок на годност", "day": "Дата", "amount": "Сума",
            "description": "Описание", "field": "Парцел", "cadastralId": "Идентификатор", "nickname": "Познато име",
            "crop": "Култура", "landDistrict": "Землище", "locality": "Местност", "store": "Склад",
        ][name] ?? name
    }

    static func category(_ key: String) -> String {
        if key == "AMENDMENT" { return "Подобрители" }
        let known = CostCategory(rawValue: key) ?? .unknown
        return known == .unknown ? key : known.label
    }

    static func hint(_ code: String) -> String? {
        switch code {
        case "NEW_PRODUCT": "Нов продукт"
        case "IN_COSTS": "В „Разходи“ вече има разход за същата сума на същия ден."
        case "NOTHING_CHANGES": "Няма промяна"
        default: nil
        }
    }

    /// Why a row cannot be saved. A reason this build does not know still
    /// says that it will not be.
    static func problem(_ code: String) -> String {
        switch code {
        case "PRODUCT_MISSING": "Няма продукт."
        case "PRODUCT_CATEGORY_MISSING": "Нов продукт. Изберете вида му горе."
        case "PRODUCT_IS_NEW_PESTICIDE": "Нов препарат. Добавете го първо в „Склад“ с неговия ПРЗ № и карантинен срок."
        case "QUANTITY_UNREADABLE": "Количеството не е число."
        case "QUANTITY_UNCLEAR", "PRICE_UNCLEAR": "Не е ясно дали точката или запетаята отделя хиляди."
        case "QUANTITY_ZERO": "Количеството е нула."
        case "UNIT_MISSING": "Няма мярка."
        case "UNIT_UNKNOWN": "Непозната мярка."
        case "UNIT_NOT_CONVERTIBLE": "Тази мярка не може да се превърне в мярката, в която водите продукта."
        case "PRICE_UNREADABLE": "Сумата не е число."
        case "PRICE_NOT_IN_EURO": "Сумата не е в евро."
        case "PRICES_DISAGREE": "Цената по количеството не дава общата стойност. Махнете една от двете колони."
        case "DAY_MISSING": "Няма дата."
        case "DAY_UNREADABLE": "Датата не се разчита."
        case "DAY_ORDER_UNCLEAR": "Не е ясно кое е денят и кое месецът."
        case "DAY_IN_FUTURE": "Датата е в бъдещето."
        case "CATEGORY_MISSING": "Няма вид. Изберете го горе."
        case "AMOUNT_MISSING": "Няма сума."
        case "FIELD_MISSING": "Няма парцел."
        case "FIELD_UNKNOWN": "Няма такъв парцел в стопанството."
        case "FIELD_NOT_ONE": "Има няколко парцела с това име."
        case "FIELD_TWICE": "Парцелът е вече в таблицата."
        case "TOO_LONG_OR_TOO_LARGE": "Твърде дълъг текст или твърде голямо число."
        default: "Този ред не може да се запише."
        }
    }

    static func refused(_ code: String?) -> String {
        code.flatMap { UserMessage.bulgarian[$0] } ?? "Не е записан."
    }

    /// One value as it is shown: a day in words, a figure in Bulgarian.
    static func value(_ value: JSONValue, of field: String) -> String {
        switch value {
        case .number(let number): return StockText.number(number)
        case .string(let text):
            if field == "category" { return category(text) }
            if field == "unit" { return StockUnits.word(text) }
            return BgDate.parseISODay(text).map(BgDate.full) ?? text
        default: return ""
        }
    }

    static func save(_ count: Int) -> String { count == 0 ? "Запиши" : "Запиши \(count)" }
    static func saved(_ count: Int) -> String { count == 1 ? "Записан е 1 ред." : "Записани са \(count) реда." }
}

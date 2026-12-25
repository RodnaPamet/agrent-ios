import Foundation

/// A form that only the website has, filled by the assistant (#910; agri-saas
/// #3891). The phone opens the page signed in and hands it the draft; the
/// page checks it, fills its form, and the person saves there.
struct PreparedWebForm: Equatable, Sendable {
    /// Every web form this build opens, by the server's names (agri-saas
    /// `src/lib/assistant/page-forms.ts`). Sent with each question, so the
    /// server prepares no other.
    enum Form: String, CaseIterable, Sendable {
        case machine, service, contract, delivery, bin, yield, season, variety, lease, block, product, evidence,
             article, epord, promotion, company
        case cropPlan = "crop_plan"
        case landOwner = "land_owner"
        case landProperty = "land_property"
        case farmDetails = "farm_details"
        case memberInvite = "member_invite"
        case memberCertificates = "member_certificates"
        case rentPayment = "rent_payment"
        case diaryEntry = "diary_entry"
        case publicPage = "public_page"
        case agriEvent = "agri_event"
        case dayPrices = "day_prices"

        /// What it is about, as the title of the page.
        var title: String {
            switch self {
            case .machine: "Машина"
            case .service: "Обслужване на машина"
            case .contract: "Договор за зърно"
            case .delivery: "Предадено зърно"
            case .bin: "Силоз или склад"
            case .yield: "Добив"
            case .season: "Сезон"
            case .cropPlan: "План за култура"
            case .variety: "Сорт"
            case .lease: "Аренда"
            case .landOwner: "Собственик на земя"
            case .landProperty: "Парцел от регистъра"
            case .rentPayment: "Плащане на рента"
            case .block: "Блок"
            case .farmDetails: "Данни за стопанството"
            case .memberInvite: "Покана"
            case .memberCertificates: "Сертификати"
            case .publicPage: "Публична страница"
            case .product: "Продукт"
            case .evidence: "Документ"
            case .article: "Статия"
            case .epord: "Уведомление до пчеларите"
            case .diaryEntry: "Запис в дневника"
            case .agriEvent: "Събитие"
            case .promotion: "Промоция"
            case .company: "Доставчик"
            case .dayPrices: "Цени за деня"
            }
        }
    }

    let form: Form
    /// The page inside the farm, as the server names it: `/rent`.
    let web: String
    /// The whole draft as it came: its fields are the page's to read.
    let draft: JSONValue
}

extension PreparedWebForm: Decodable {
    /// Fails for a form this build does not know, and for a page it would not
    /// open: the proposal then has no draft, and no button.
    init(from decoder: any Decoder) throws {
        let draft = try JSONValue(from: decoder)
        guard let form = draft["form"]?.text.flatMap(Form.init(rawValue:)), let web = draft["web"]?.text,
              FarmWebAddress.page(web, farm: "x") != nil
        else { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "no such web form")) }
        self.init(form: form, web: web, draft: draft)
    }
}

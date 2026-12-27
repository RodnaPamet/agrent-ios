import Foundation

/// What «Файлове за СЕУ и GPS» says on the phone (agrent-ios #782), the web's
/// words. Values only, so the wording is tested without a screen.
enum ExportsWords {
    static let title = "Файлове за СЕУ и GPS"
    static let loading = "Проверяваме парцелите…"
    static let seuHeading = "За СЕУ"
    static let gpsHeading = "За GPS навигация на трактора"
    static let projection = "Координатна система: WGS 84 (географски координати) — изберете я при качването в СЕУ. Площта е в декари."
    static let gpsDescription = "Границите на парцелите, AB линии по ръба (а на нивите с наклон над 10 % — и по хоризонтала, срещу ерозия) и ивиците покрай водата, в които не се тори или пръска. Като shapefile за всеки терминал и като ISOXML (TASKDATA) за ISOBUS."
    /// In sight beside the button, never behind the «ⓘ»: a driver who trusts
    /// the file to stop the boom sprays the water (agri-saas #4021).
    static let gpsNotAutomatic = "Файлът показва къде са ивиците, но не спира машината. Спирайте торенето и пръскането сами."
    static let downloadSeu = "Изтегли за СЕУ"
    static let downloadGps = "Изтегли за GPS"
    static let rejectedTitle = "Пропуснати — СЕУ би ги отказал. Поправете очертанието и изтеглете отново:"
    static let notAZip = "Сървърът не върна файл. Опитайте пак."

    static func summary(_ p: SeuPreview) -> String { "\(p.exported) от \(p.parcels) парцела влизат във файла за СЕУ." }
    static func empty(block: Bool) -> String { block ? "В блока няма парцел с очертание." : "В стопанството няма парцел с очертание." }

    static func reason(_ r: SeuPreview.Rejected) -> String {
        switch r.reason {
        case .invalidGeometry: "\(r.name): очертанието е невалидно (например се самопресича)"
        case .tooManyPoints: "\(r.name): очертанието има над 5000 точки (\(r.detail ?? ""))"
        case .other: r.name
        }
    }
}

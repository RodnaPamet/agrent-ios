import Foundation

/// ЕПОРД — БАБХ's portal where a planned spraying with plant protection
/// products is announced, so that every registered beekeeper with an apiary
/// within 3 km gets an email and a text (Наредба № 13/2016, as amended ДВ
/// бр. 101/2020).
///
/// Owner, 2026-12-19: wired into «Земеделски дневник» first, as a button in
/// its top bar, opening the portal inside the app (Safari's view, so the
/// farmer's ЕПОРД sign-in stays theirs). The prepared notice for one planned
/// spraying follows (#780). Agrent never posts to ЕПОРД for the farmer.
enum Epord {
    static let url = URL(string: "https://epord.bfsa.bg/")!
    static let title = "Пчелари (ЕПОРД)"
    /// What a screen reader adds after the name: when, and what it does.
    static let hint = "Преди пръскане с препарат го обявете в ЕПОРД на БАБХ. Пчеларите до 3 км получават известие."
    /// A honeycomb cell: SF Symbols has no bee.
    static let symbol = "hexagon"
}

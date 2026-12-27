import Foundation

/// The screens the assistant can open that only the website has (#910), by
/// the server's names. They open in the app, signed in (`FarmWebPage`).
///
/// Left out on purpose: the subscription (App Store rules), signing in and
/// two-step verification, which this app has its own way for, and the
/// connections to other systems, whose own sign-in refuses a page inside an
/// app.
enum AssistantWebScreen: String, CaseIterable, Sendable {
    case climate = "map.climate"
    case bins = "grain.bins"
    case bin = "grain.bin-open"
    case contracts = "grain.contracts"
    case payroll = "grain.payroll"
    case yields = "grain.yields"
    case rent = "rent.open"
    case landOwners = "rent.owners"
    case rentYear = "rent.year"
    case planning = "planning.open"
    case seasons = "planning.seasons"
    case evidence = "documents.evidence-open"
    case articles = "knowledge.open"
    case article = "knowledge.open-one"
    case satellite = "knowledge.satellite"
    case roleTable = "farm.role-table"
    case roles = "farm.role-edit"
    case auditLog = "farm.audit-log"
    case modules = "farm.modules"
    case farmSecurity = "farm.two-step-rule"
    case emailNotices = "farm.email-notices"
    case stockLedger = "farm.stock-ledger-check"
    case suppliers = "platform.company-edit"
    case farmClaims = "platform.farm-claims"
    case features = "platform.features"
    case callRequests = "platform.call-requests"
    case moderation = "platform.moderation"

    /// No screen: «Задачи» here can show «днес» and «утре» alone (agri-saas
    /// #4001). Without it the server asks for the next seven days.
    static let tasksByDay = "tasks.by-day"

    /// `X-Agrent-Actions`: every screen this build opens, its own and these.
    static let header = [
        "X-Agrent-Actions": (AssistantDestination.allCases.map(\.rawValue) + allCases.map(\.rawValue) + [tasksByDay])
            .joined(separator: ", "),
    ]
}

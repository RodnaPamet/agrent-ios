import Foundation

/// The server's `ReportReasonCode`, in the web's words and order.
enum ReportReason: String, CaseIterable, Sendable, Identifiable {
    var id: String { rawValue }

    case illegalContent = "ILLEGAL_CONTENT"
    case scamOrFraud = "SCAM_OR_FRAUD"
    case spam = "SPAM"
    case harassmentOrHate = "HARASSMENT_OR_HATE"
    case misleadingListing = "MISLEADING_LISTING"
    case intellectualProperty = "INTELLECTUAL_PROPERTY"
    case personalData = "PERSONAL_DATA"
    case other = "OTHER"

    var title: String {
        switch self {
        case .illegalContent: "Противоречи на закона"
        case .scamOrFraud: "Измама"
        case .spam: "Спам или повтарящи се публикации"
        case .harassmentOrHate: "Тормоз или език на омразата"
        case .misleadingListing: "Обявата не отговаря на описаното"
        case .intellectualProperty: "Авторско право или търговска марка"
        case .personalData: "Лични данни на друг човек"
        case .other: "Друго"
        }
    }
}

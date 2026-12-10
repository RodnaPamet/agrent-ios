import Foundation

extension ChannelPost {
    /// Someone else's live post: what «Сигнализирай» and «Блокирай
    /// потребителя» are offered on. Never my own, never a hidden one — a
    /// hidden post has nothing left to report.
    func isReportable(by me: String?) -> Bool {
        !deleted && me != nil && authorUserId != me
    }
}

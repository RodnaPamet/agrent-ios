import Observation
import SwiftUI

/// «Деактивирай» with five seconds of «Отмени» (#758, raised by the Android
/// plan): the one destructive action on the phone that fired at once, with no
/// question and no undo. The web gives the same action its undo toast.
///
/// The swipe asks nothing, so the bar is the only chance to take back a
/// swipe that was not meant. The request goes when the window ends — not
/// before, so «Отмени» sends nothing at all.
///
/// STRONG `self` in the timer, as in `TreatmentRemoval` (#672): leaving the
/// screen inside the window must still send what the bar said would happen.
@MainActor
@Observable
final class MemberDeactivation {
    struct Pending: Equatable, Sendable {
        let memberID: String
        let name: String
    }

    private(set) var pending: Pending?
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var send: (@MainActor () async -> Void)?
    @ObservationIgnored private let window: Duration

    init(window: Duration = TreatmentRemoval.window) {
        self.window = window
    }

    func isPending(_ memberID: String) -> Bool { pending?.memberID == memberID }

    /// Start the window. A deactivation already waiting goes now: one bar.
    func deactivate(memberID: String, name: String, send: @escaping @MainActor () async -> Void) {
        if let earlier = self.send {
            timer?.cancel()
            Task { await earlier() }
        }
        pending = Pending(memberID: memberID, name: name)
        self.send = send
        timer = Task {
            try? await Task.sleep(for: window)
            guard !Task.isCancelled else { return }
            await self.commit()
        }
        AccessibilityNotification.Announcement(Self.text(name)).post()
    }

    func undo() {
        timer?.cancel()
        timer = nil
        pending = nil
        send = nil
    }

    func commit() async {
        guard let send else { return }
        self.send = nil
        timer = nil
        pending = nil
        await send()
    }

    static func text(_ name: String) -> String { "\(name) е деактивиран." }
}

/// What will go, with «Отмени», for the five seconds before it is sent.
struct MemberDeactivationBar: View {
    let deactivation: MemberDeactivation
    let pending: MemberDeactivation.Pending

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(MemberDeactivation.text(pending.name))
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            Button(TreatmentRemoval.undoTitle, action: deactivation.undo)
                .fontWeight(.semibold)
                .accessibilityInputLabels(A11y.Spoken.undo)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .solidBar(hairline: .top)
    }
}

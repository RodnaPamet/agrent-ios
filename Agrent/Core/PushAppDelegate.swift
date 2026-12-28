import UIKit
import UserNotifications

/// The one thing SwiftUI cannot hand the app: the APNs device token, which
/// iOS delivers only to an application delegate (agrent-ios#272). And the
/// notifications themselves, as their delegate (#368).
final class PushAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    /// The notification delegate, set before launch finishes: a tap that
    /// LAUNCHED the app is delivered to the delegate in place by then, and
    /// to no later one.
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        // On every launch, and before anybody signs in: iOS offers an action
        // only for a category the app has registered.
        UNUserNotificationCenter.current().setNotificationCategories(NotificationChoice.categories)
        return true
    }

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        PushRegistrar.shared.adopt(deviceToken)
    }

    /// Logged and nothing else: the next launch asks again, and nothing the
    /// person sees depends on a token yet. At `.error`, which iOS keeps:
    /// `.info` is dropped, and this line is what says why a phone never
    /// registered (#359).
    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: any Error
    ) {
        Log.auth.error("no APNs token: \(Log.summary(for: error), privacy: .public)")
    }

    /// One that arrives while the app is open is shown anyway: an
    /// assignment is something to act on, and the person may be looking at
    /// another tab. Without this, iOS shows nothing in the foreground.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    /// A tap opens what the notification names (`PushInbox`); an answer to a
    /// personal message is sent (`NotificationReply`). Anything else, a
    /// dismissal included, does nothing.
    ///
    /// NOT the `async` form. There the compiler calls iOS's completion handler
    /// from whatever thread the method ended on, and UIKit takes the app's
    /// snapshot inside that call: off the main thread it stops the app with
    /// «Call must be made on main thread». It does so for an app that is in
    /// the background by then, which is where an answer leaves it.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        // Read here, not across the hop: the response isn't Sendable.
        let content = response.notification.request.content
        let choice = NotificationChoice(
            action: response.actionIdentifier, category: content.categoryIdentifier,
            link: content.userInfo["link"] as? String,
            text: (response as? UNTextInputNotificationResponse)?.userText)
        Self.finish(completionHandler) {
            switch choice {
            case .open(let link): PushInbox.shared.receive(link: link)
            case .reply(let link, let text): await NotificationReply.handle(text, link: link)
            case .nothing: break
            }
        }
    }

    /// iOS's completion handler, which it does not mark as safe to pass on.
    /// It is called once, on the main thread, and nowhere else.
    private struct Completion: @unchecked Sendable { let call: () -> Void }

    /// `work`, and then `completion`: once, on the main thread, on every path.
    nonisolated static func finish(
        _ completion: @escaping () -> Void, after work: @escaping @MainActor @Sendable () async -> Void
    ) {
        let completion = Completion(call: completion)
        Task { @MainActor in
            await work()
            completion.call()
        }
    }
}

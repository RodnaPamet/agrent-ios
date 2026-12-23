import SwiftUI

/// «Вход с Google и Apple» under «Профил» (agri-saas #3872): connect either to
/// this account, move one here from an empty second account, or remove one.
struct SignInMethodsView: View {
    @State private var store = SignInMethodsStore()
    @State private var removing: SignInMethodsAPI.Provider?
    @State private var confirmingRemoval = false

    var body: some View {
        List {
            if store.mustSignIn { SignInAgainSection() }
            if let notice = store.notice {
                Section {
                    Text(notice.text)
                        .foregroundStyle(notice.good ? Palette.success : Palette.error)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .pageRow()
            }
            switch store.methods {
            case .loading:
                ProgressView("Зареждане…").frame(maxWidth: .infinity).pageRow()
            case .failed(let message):
                ErrorState(message: message) { await store.load() }.pageRow()
            case .loaded(let answer, _):
                Section {
                    ForEach(answer.methods) { method in
                        SignInMethodRow(
                            method: method,
                            busy: store.busy == method.provider,
                            blocked: store.busy != nil || store.mustSignIn,
                            connect: { Task { await store.connect(method.provider) } },
                            remove: { removing = method.provider; confirmingRemoval = true })
                    }
                } footer: {
                    SectionFooter(SignInMethodsText.intro)
                }
                .pageRow()
            }
        }
        .pageBackground()
        .inlineTitle(SignInMethodsText.title)
        .refreshable { await PullToRefresh.bounded { await store.load() } }
        .task { await store.load() }
        // Said, not only shown: both appear above the pressed button.
        .onChange(of: store.notice) { _, notice in
            if let notice { AccessibilityNotification.Announcement(notice.text).post() }
        }
        .onChange(of: store.mustSignIn) { _, must in
            if must { AccessibilityNotification.Announcement(SignInMethodsText.recentNeeded).post() }
        }
        .alert(SignInMethodsText.moveTitle, isPresented: asksToMove, presenting: store.moving) { asked in
            Button(SignInMethodsText.moveConfirm(asked.provider)) { Task { await store.move(asked) } }
            Button("Отказ", role: .cancel) {}
        } message: { asked in
            Text(SignInMethodsText.moveBody(asked.provider))
        }
        .alert(SignInMethodsText.removeTitle, isPresented: $confirmingRemoval, presenting: removing) { provider in
            Button(SignInMethodsText.remove, role: .destructive) { Task { await store.remove(provider) } }
            Button("Отказ", role: .cancel) {}
        } message: { provider in
            Text(SignInMethodsText.removeBody(provider))
        }
    }

    /// The store raises the question; closing the alert takes it down.
    private var asksToMove: Binding<Bool> {
        Binding { store.moving != nil } set: { if !$0 { store.moving = nil } }
    }
}

/// One provider: its name, where it stands, and the one thing to do with it.
private struct SignInMethodRow: View {
    let method: SignInMethodsAPI.Method
    let busy: Bool
    let blocked: Bool
    let connect: () -> Void
    let remove: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(method.provider.name)
                Text(SignInMethodsText.standing(method))
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            if busy {
                ProgressView()
            } else if method.canDisconnect {
                Button(SignInMethodsText.remove, role: .destructive, action: remove)
                    .buttonStyle(.borderless)
                    .disabled(blocked)
                    // Two rows can both offer it, so each names its provider.
                    .accessibilityLabel(SignInMethodsText.removeNamed(method.provider))
                    .accessibilityInputLabels(A11y.spokenNames(
                        SignInMethodsText.removeNamed(method.provider), "Remove \(method.provider.name)"))
            } else if method.connectableInApp {
                Button(SignInMethodsText.connect(method.provider), action: connect)
                    .buttonStyle(.borderless)
                    .disabled(blocked)
                    .accessibilityInputLabels(A11y.spokenNames(
                        SignInMethodsText.connect(method.provider), "Свържи \(method.provider.name)",
                        "Connect \(method.provider.name)"))
            }
        }
    }
}

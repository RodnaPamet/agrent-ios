import SwiftUI

/// «Парцел» at the top of a form the assistant opened (#907): which field, or
/// which task, the person is about to write to. Opened from a page of the
/// app the page behind says it; opened from the chat nothing does, and a
/// name misheard is exactly what has to be seen before «Запази».
struct PreparedPlace: View {
    var title = "Парцел"
    let name: String

    var body: some View {
        Section {
            Text(name)
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("prepared.place")
        } header: {
            SectionHeader(title)
        }
    }
}

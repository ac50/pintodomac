import PinTodoCore
import SwiftUI

/// The 已完成 page: every past completion, under the titles of its groups (done-page design 5.3 to 5.7).
struct DonePage: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let lines = model.historyPage(filter: "", limit: 200).lines
        if lines.isEmpty {
            Text(model.historyQuery.emptyText(filtering: false))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(10)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                // The titles are ordinary lines: pinned ones would lie over the rows, as the panel is translucent.
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(lines) { line in
                        switch line {
                        case .title(let text):
                            Text(text)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 10)
                                .padding(.top, 8)
                                .padding(.bottom, 2)
                                .accessibilityAddTraits(.isHeader)
                        case .row(let row):
                            DoneRow(row: row) { model.untick(row.completion) }
                        }
                    }
                }
            }
        }
    }
}

/// One completion: circle, title, and when it was done. It gets all it shows as a value and does not observe the model.
private struct DoneRow: View {
    let row: HistoryRow
    let untick: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Button(action: untick) {
                Image(systemName: "checkmark.circle.fill")
            }
            .buttonStyle(.plain)
            .disabled(!row.live)

            Text(row.completion.title)
                .lineLimit(2)
            Spacer(minLength: 4)
            if row.completion.isDaily {
                Image(systemName: "repeat").font(.caption)
            }
            // At full width: in a narrow panel the title gives way, not the date.
            Text(row.time).font(.caption).monospacedDigit().fixedSize()
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .help(row.details)
    }
}

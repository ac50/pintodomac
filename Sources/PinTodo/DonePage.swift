import AppKit
import PinTodoCore
import SwiftUI

/// The 已完成 page: two menus and a filter, then every past completion that matches, under the titles of its
/// groups (done-page design 5.3 to 5.7).
struct DonePage: View {
    @ObservedObject var model: AppModel
    /// The text in the filter field.
    @Binding var filter: String
    /// Set once more than the first `step` completions are shown.
    @State private var grown: Grown? = nil

    /// How many completions are shown at first, and how many more each time.
    private static let step = 200

    var body: some View {
        let question = Question(query: model.historyQuery, filter: filter)
        // Checked here rather than reset afterwards, so that a new question starts small in its first drawing.
        let limit = grown.flatMap { $0.question == question ? $0.limit : nil } ?? Self.step
        let page = model.historyPage(filter: filter, limit: limit)
        VStack(spacing: 0) {
            menus
            filterField
            if page.lines.isEmpty {
                nothing
            } else {
                list(page, limit) { grown = Grown(question: question, limit: limit + Self.step) }
                    // A new question starts at the top. The limit is not part of it: showing more must not scroll.
                    .id(question)
            }
        }
    }

    // MARK: Controls

    private var menus: some View {
        let query = model.historyQuery
        return ViewThatFits(in: .horizontal) {
            menuRow("范围 \(query.range.label)", "排序 \(query.sort.label)")
            menuRow(query.range.label, query.sort.label)
        }
        .font(.callout)
        .padding(.horizontal, 10)
        .padding(.vertical, 2)
    }

    private func menuRow(_ range: String, _ sort: String) -> some View {
        HStack(spacing: 0) {
            MenuButton(range, items: rangeItems)
            Spacer(minLength: 8)
            MenuButton(sort, items: sortItems)
        }
    }

    private func rangeItems() -> [NSMenuItem] {
        HistoryRange.allCases.map { range in
            ChoiceItem(range.label, on: range == model.historyQuery.range) { model.historyQuery.range = range }
        }
    }

    private func sortItems() -> [NSMenuItem] {
        var items: [NSMenuItem] = HistorySort.allCases.map { sort in
            ChoiceItem(sort.label, on: sort == model.historyQuery.sort) { model.historyQuery.sort = sort }
        }
        items.append(.separator())
        items.append(ChoiceItem("倒序", on: model.historyQuery.reversed) { model.historyQuery.reversed.toggle() })
        return items
    }

    /// The text is taken as typed: rewriting it in the binding would interrupt an input method.
    private var filterField: some View {
        HStack(spacing: 4) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("按标题筛选…", text: $filter)
                .textFieldStyle(.plain)
            if !filter.isEmpty {
                Button {
                    filter = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityLabel("清空")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
    }

    // MARK: Lines

    /// What the page says when nothing matches (5.6).
    private var nothing: some View {
        let filtering = HistoryList.isFiltering(filter)
        return VStack(spacing: 6) {
            Text(model.historyQuery.emptyText(filtering: filtering))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if filtering && model.historyQuery.range != .all {
                Button("在全部里找") { model.historyQuery.range = .all }
                    .controlSize(.small)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// `limit` is how many completions `page` holds at most; `showMore` raises it.
    private func list(_ page: HistoryPage, _ limit: Int, showMore: @escaping () -> Void) -> some View {
        ScrollView {
            // The titles are ordinary lines: pinned ones would lie over the rows, as the panel is translucent.
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(page.lines) { line in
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
                if page.total > limit {
                    Button(action: showMore) {
                        Text("再显示 \(Self.step) 条")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    // Scrolled to. A click as well does no harm: both set the same limit.
                    .onAppear(perform: showMore)
                    // A new button each time, or it would not appear again.
                    .id("more-\(limit)")
                }
            }
        }
    }
}

/// What the page lists: another one starts at the top again, with the first completions only.
private struct Question: Hashable {
    let query: HistoryQuery
    let filter: String
}

/// How many completions are shown for a question.
private struct Grown {
    let question: Question
    let limit: Int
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

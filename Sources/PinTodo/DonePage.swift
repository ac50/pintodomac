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
    /// The line whose settings are open, if any.
    @State private var settingsFor: OpenSettings? = nil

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
                list(page, question, limit) { grown = Grown(question: question, limit: limit + Self.step) }
                    // A new question starts at the top. The limit is not part of it: showing more must not scroll.
                    .id(question)
            }
        }
        // A row that goes away may not say that its popover closed, and the settings
        // would open by themselves when the line comes back.
        .onChange(of: settingsLineIsGone(from: page.lines)) { _, gone in
            if gone { settingsFor = nil }
        }
        // Or the settings would open by themselves on the way back to the earlier question.
        .onChange(of: question) { settingsFor = nil }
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
    private func list(_ page: HistoryPage, _ question: Question, _ limit: Int,
                      showMore: @escaping () -> Void) -> some View {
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
                        DoneRow(row: row,
                                showsSettings: $settingsFor.holds(OpenSettings(question: question, key: row.completion.id)),
                                untick: { model.untick(row.completion) },
                                // These two take away the row, or the whole page, whose context menu is still
                                // finishing; clicks might be ignored for a while afterwards. So one turn later.
                                addAgain: { DispatchQueue.main.async { model.addAgain(row.completion) } },
                                delete: { DispatchQueue.main.async { model.delete(row.completion.todoId) } },
                                settings: { TodoSettings(model: model, id: row.completion.todoId) })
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

    /// Whether settings are open for a line that is not listed any more. Looks at the lines only while some are open.
    private func settingsLineIsGone(from lines: [HistoryLine]) -> Bool {
        guard let key = settingsFor?.key else { return false }
        return !lines.contains { line in
            if case .row(let row) = line { return row.completion.id == key }
            return false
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

/// The line whose settings are open. With the question, so that the same line in the list of another question
/// does not open them again in its first drawing.
private struct OpenSettings: Equatable {
    let question: Question
    /// The todo and the day: a daily todo has a line for every day.
    let key: RecordKey
}

/// One completion: circle, title, and when it was done. It gets all it shows as a value and does not observe the model.
private struct DoneRow: View {
    let row: HistoryRow
    /// Whether this row's settings are open. The page holds it, as only one row's can be.
    @Binding var showsSettings: Bool
    let untick: () -> Void
    let addAgain: () -> Void
    /// Deletes the todo itself, not only this completion.
    let delete: () -> Void
    /// What the popover shows.
    let settings: () -> TodoSettings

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
        .contextMenu {
            if row.live {
                Button("设置…") { showsSettings = true }
            }
            Button("再加一条", action: addAgain)
            if row.live {
                Button(row.completion.isDaily ? "删除这条每天必做" : "删除这条事项", role: .destructive, action: delete)
            }
        }
        .popover(isPresented: $showsSettings) {
            settings()
                // As in TodoRow: a row scrolled out of sight may not say that its popover closed.
                .onDisappear { showsSettings = false }
        }
    }
}

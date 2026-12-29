import PinTodoCore
import SwiftUI

/// The two tabs at the top of the panel (done-page design 5.1).
struct PageTabs: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let count = model.undone.count
        HStack(spacing: 4) {
            // Orange or red when a todo wants attention, so that it is seen from the other page too.
            tab(.undone, count > 0 ? "未完成 \(count)" : "未完成",
                model.board.attention(at: model.now, calendar: model.calendar).color)
            tab(.done, "已完成", .primary)
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 4)
    }

    private func tab(_ page: PanelPage, _ title: String, _ color: Color) -> some View {
        let selected = model.page == page
        return Button {
            model.show(page)
        } label: {
            Text(title)
                .font(.callout)
                .monospacedDigit()
                .lineLimit(1)
                .foregroundStyle(color)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 3)
                .background(Color.primary.opacity(selected ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 5))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

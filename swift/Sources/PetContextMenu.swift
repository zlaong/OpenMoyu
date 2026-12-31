import SwiftUI
import AppKit

struct PetMenuRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(configuration.isPressed ? Color(hex: "#f1ebdd") : Color.clear))
    }
}

/// 桌宠右键轻量菜单（与设计稿一致的暖色纸面卡片，不是系统灰色菜单）
final class PetContextMenuPanel: NSPanel {
    var onResign: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func resignKey() {
        super.resignKey()
        onResign?()
    }
}

struct PetContextMenuView: View {
    @ObservedObject var app: PetController
    let onPick: (String) -> Void

    private let brown = Color(hex: "#6b5440")
    private let brown3 = Color(hex: "#8a745e")
    private let line = Color(hex: "#e9dcc8")

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            menuRow("静音", right: "30 分钟") { onPick("mute") }
            menuRow("贪睡", right: "1 小时") { onPick("snooze") }
            Rectangle().fill(line.opacity(0.75)).frame(height: 1).padding(.horizontal, 9).padding(.vertical, 4)
            menuRow("切换角色", right: "›") { onPick("roles") }
            menuRow("隐藏桌宠", right: "⌘H") { onPick("hide") }
        }
        .padding(.vertical, 5)
        .frame(width: 186)
        .background(menuBackground)
        .padding(10)
        .preferredColorScheme(.light)
    }

    private var menuBackground: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color(hex: "#fffdf7").opacity(0.98))
            .shadow(color: Color(hex: "#3c2c1c").opacity(0.22), radius: 12, x: 0, y: 6)
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(line, lineWidth: 1))
    }

    private func menuRow(_ title: String, right: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).font(.system(size: 12, weight: .bold)).foregroundColor(brown)
                Spacer(minLength: 0)
                Text(right).font(.system(size: 11.5, weight: .semibold)).foregroundColor(brown3)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PetMenuRowStyle())
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.clear)
        )
        .padding(.horizontal, 4)
    }
}


struct PetRoleMenuView: View {
    @ObservedObject var app: PetController
    let onPick: (String) -> Void

    private let brown = Color(hex: "#6b5440")
    private let brown3 = Color(hex: "#8a745e")
    private let line = Color(hex: "#e9dcc8")

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Button { onPick("back") } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(brown3)
                        .frame(width: 18, height: 18)
                }.buttonStyle(PetMenuRowStyle())
                Text("切换角色").font(.system(size: 11.5, weight: .bold)).foregroundColor(brown)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8).padding(.top, 5).padding(.bottom, 4)
            ForEach(app.skinOrder, id: \.self) { id in
                Button { onPick("skin:\(id)") } label: {
                    HStack(spacing: 7) {
                        if let img = app.avatarImage(for: id) {
                            Image(nsImage: img).resizable().scaledToFill()
                                .frame(width: 22, height: 22).clipShape(Circle())
                                .overlay(Circle().strokeBorder(Color.white, lineWidth: 1.5))
                        }
                        Text(app.skinTable[id]?.label ?? id)
                            .font(.system(size: 12, weight: .bold)).foregroundColor(brown)
                        Spacer(minLength: 0)
                        if app.effectiveSkinId == id {
                            Text("✓").font(.system(size: 11.5, weight: .bold)).foregroundColor(Color(hex: "#4f8a5f"))
                        }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(app.effectiveSkinId == id ? Color(hex: "#f4faf1") : Color.clear))
                    .contentShape(Rectangle())
                }.buttonStyle(PetMenuRowStyle())
                .padding(.horizontal, 4)
            }
        }
        .padding(.vertical, 5)
        .frame(width: 186)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(hex: "#fffdf7").opacity(0.98))
                .shadow(color: Color(hex: "#3c2c1c").opacity(0.22), radius: 12, x: 0, y: 6)
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(line, lineWidth: 1))
        )
        .padding(10)
        .preferredColorScheme(.light)
    }
}

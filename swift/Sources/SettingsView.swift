import SwiftUI

struct SettingsView: View {
    @ObservedObject var app: PetController

    private let bg = Color(red: 15/255, green: 23/255, blue: 38/255)
    private let card = Color(red: 23/255, green: 34/255, blue: 53/255)
    private let border = Color.white.opacity(0.09)
    private let muted = Color(red: 142/255, green: 163/255, blue: 196/255)
    private let accent = Color(red: 105/255, green: 200/255, blue: 255/255)

    private var snap: SettingsSnapshot { app.settingsSnapshot }

    private var effectiveLabel: String {
        snap.skins.first(where: { $0.id == snap.effectiveSkinId })?.label ?? snap.effectiveSkinId
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("OpenCode 桌宠 · 设置")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(Color(red: 238/255, green: 244/255, blue: 255/255))
                Text("当前形象：\(effectiveLabel)（\(snap.skinMode == "auto" ? "自动" : "固定")）")
                    .font(.system(size: 12))
                    .foregroundColor(muted)
            }

            section(title: "形象模式") {
                VStack(alignment: .leading, spacing: 8) {
                    Picker("", selection: Binding(
                        get: { app.settingsSnapshot.skinMode },
                        set: { app.setSkinMode($0) }
                    )) {
                        Text("自动（跟随当前活跃模型）").tag("auto")
                        Text("固定形象").tag("fixed")
                    }
                    .pickerStyle(.radioGroup)
                    .labelsHidden()

                    Picker("", selection: Binding(
                        get: { app.settingsSnapshot.skinId },
                        set: { app.setSkinId($0) }
                    )) {
                        ForEach(app.settingsSnapshot.skins) { s in
                            Text("\(s.label)（\(s.modelLabel)）").tag(s.id)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .disabled(snap.skinMode != "fixed")

                    Text(snap.skinMode == "fixed"
                         ? "固定模式下，无论用什么模型，都一直显示上面选中的形象。"
                         : "自动模式下，谁在干活就显示谁的拟人形象；多个模型同时活跃时跟随最近活跃的那个。")
                        .font(.system(size: 11))
                        .foregroundColor(muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            section(title: "当前活跃模型") {
                let models = snap.activeModels
                if models.isEmpty {
                    pill("暂无活跃会话", muted: true)
                } else {
                    HStack(spacing: 6) {
                        ForEach(Array(models.enumerated()), id: \.offset) { _, m in
                            pill("\(m.label)（\(m.modelLabel.isEmpty ? m.model : m.modelLabel)）\(m.count > 1 ? " ×\(m.count)" : "")", muted: false)
                        }
                    }
                }
            }

            section(title: "宠物大小") {
                HStack(spacing: 12) {
                    Slider(value: Binding(
                        get: { app.settingsSnapshot.scale },
                        set: { app.setScale($0) }
                    ), in: 0.6...1.8, step: 0.05)
                    .accentColor(accent)
                    Text("\(Int((snap.scale * 100).rounded()))%")
                        .font(.system(size: 13).monospacedDigit())
                        .foregroundColor(accent)
                        .frame(width: 46, alignment: .trailing)
                }
                HStack {
                    Text("小").font(.system(size: 10)).foregroundColor(muted)
                    Spacer()
                    Text("标准").font(.system(size: 10)).foregroundColor(muted)
                    Spacer()
                    Text("大").font(.system(size: 10)).foregroundColor(muted)
                }
                .padding(.trailing, 56)
            }

            Text("素材署名与许可：角色立绘来自 crosspet（CC BY-NC-SA 4.0），动作来自 aboutme-pets，DeepSeek 蓝毛小女仆动画来自 dsh-pet。仅限个人与非商业使用，公开分享须保留署名并采用相同许可。")
                .font(.system(size: 10.5))
                .foregroundColor(Color(red: 127/255, green: 146/255, blue: 174/255))
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)

            HStack {
                Spacer()
                Button("关闭") {
                    NSApp.keyWindow?.close()
                }
                .keyboardShortcut(.cancelAction)
            }
        }
        .padding(18)
        .frame(width: 430, height: 650, alignment: .topLeading)
        .background(bg)
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private func section<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Color(red: 207/255, green: 227/255, blue: 255/255))
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(card)
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(border, lineWidth: 1))
        )
    }

    private func pill(_ text: String, muted isMuted: Bool) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundColor(isMuted ? muted : Color(red: 168/255, green: 220/255, blue: 255/255))
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(
                Capsule().fill(isMuted ? Color.white.opacity(0.06) : Color(red: 105/255, green: 200/255, blue: 255/255).opacity(0.15))
            )
            .overlay(
                Capsule().stroke(isMuted ? Color.white.opacity(0.1) : Color(red: 105/255, green: 200/255, blue: 255/255).opacity(0.25), lineWidth: 1)
            )
    }
}

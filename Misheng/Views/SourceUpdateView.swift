import SwiftUI

struct SourceUpdateView: View {
    @EnvironmentObject var store: PlayerStore
    @ObservedObject private var center = SourceRuleCenter.shared
    @Environment(\.dismiss) private var dismiss

    @State private var draftURL: String = ""
    @State private var isBusy: Bool = false

    var body: some View {
        ZStack {
            Theme.background
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    headerRow
                    currentCard
                    importCard
                    manageCard
                    aboutCard
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 30)
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.bgMid)
        .onAppear {
            center.lastError = nil
            center.lastMessage = nil
        }
    }

    // MARK: - 头部

    private var headerRow: some View {
        HStack {
            Text("解析规则热更新")
                .font(.system(size: 22, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.text)
            Spacer()
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.text)
                    .frame(width: 34, height: 34)
                    .glassCard(cornerRadius: 17)
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 18)
    }

    // MARK: - 当前规则

    private var currentCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("当前规则", systemImage: "arrow.down.circle")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.amber)
            if let bundle = center.activeBundle {
                currentSummary(bundle)
                let rules = bundle.qqResolvers ?? []
                if rules.isEmpty {
                    Text("规则包内暂未配置 QQ 解析模板。")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.subtext)
                } else {
                    ForEach(Array(rules.enumerated()), id: \.offset) { _, rule in
                        ruleRow(rule)
                    }
                }
            } else {
                Text("当前使用内置规则。从下方导入规则包后，QQ 解析将优先使用新接口，无需重装 App。")
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.subtext)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .glassCard(cornerRadius: 22)
    }

    private func currentSummary(_ bundle: SourceRuleBundle) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Pill(text: "v\(bundle.version)")
                if let updated = bundle.updatedAt, !updated.isEmpty {
                    Text(updated)
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.subtext)
                }
            }
            if let notes = bundle.notes, !notes.isEmpty {
                Text(notes)
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.92))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func ruleRow(_ rule: QQResolverRule) -> some View {
        let enabled = rule.enabled != false
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(rule.name.isEmpty ? "未命名规则" : rule.name)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.text)
                Pill(text: enabled ? "启用" : "停用", tint: enabled ? Theme.amber : Theme.subtext)
                Spacer()
            }
            Text(rule.urlTemplate)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(Theme.subtext)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.05)))
    }

    // MARK: - 导入规则包

    private var importCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("下载并启用规则包", systemImage: "square.and.arrow.down")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.amber)
            Text("支持 https / http 静态地址，也可填写本地文件路径（file:// 或普通路径）。规则包为 JSON，schema 为 misheng.source.rules。")
                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.subtext)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            linkField
            HStack(spacing: 10) {
                Spacer()
                importButton
            }
            messageBar
        }
        .padding(16)
        .glassCard(cornerRadius: 22)
    }

    private var linkField: some View {
        let fieldBackground = RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06))
        let fieldBorder = RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1)
        return TextField("", text: $draftURL, prompt: Text("https://example.com/misheng-rules.json").foregroundStyle(Theme.subtext.opacity(0.6)))
            .font(.system(size: 14, weight: .semibold, design: .monospaced))
            .foregroundStyle(Theme.text)
            .keyboardType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled(true)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(fieldBackground)
            .overlay(fieldBorder)
    }

    private var importButton: some View {
        Button {
            Task {
                isBusy = true
                let ok = await center.importBundle(from: draftURL)
                isBusy = false
                if ok { draftURL = "" }
            }
        } label: {
            HStack(spacing: 6) {
                if isBusy {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(Theme.ink)
                }
                Text(isBusy ? "正在下载…" : "下载并启用")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(Capsule().fill(Theme.accent).opacity(canImport ? 1 : 0.45))
        }
        .buttonStyle(.plain)
        .disabled(!canImport)
    }

    private var canImport: Bool {
        !isBusy && !draftURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    @ViewBuilder
    private var messageBar: some View {
        if let err = center.lastError, !err.isEmpty {
            Text(err)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.red.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
        } else if let msg = center.lastMessage, !msg.isEmpty {
            Text(msg)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.green.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - 历史与恢复

    private var manageCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("版本管理", systemImage: "clock.arrow.circlepath")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.amber)
            Text(center.history.isEmpty
                 ? "暂无历史版本。导入新规则后，上一版本会自动留档，可随时回滚。"
                 : "已留档 \(center.history.count) 个历史版本，最新在前。")
                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.subtext)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            if !center.history.isEmpty {
                historyList
            }
            HStack(spacing: 10) {
                rollbackButton
                Spacer()
                resetButton
            }
        }
        .padding(16)
        .glassCard(cornerRadius: 22)
    }

    private var historyList: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(center.history.enumerated()), id: \.offset) { _, bundle in
                HStack(spacing: 8) {
                    Pill(text: "v\(bundle.version)")
                    if let notes = bundle.notes, !notes.isEmpty {
                        Text(notes)
                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                            .foregroundStyle(Theme.subtext)
                            .lineLimit(1)
                    }
                    Spacer()
                }
            }
        }
    }

    private var rollbackButton: some View {
        Button {
            center.rollback()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.uturn.backward")
                Text("回滚上一版本")
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
            }
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Capsule().fill(Color.white.opacity(0.08)))
        }
        .buttonStyle(.plain)
        .disabled(center.history.isEmpty)
        .opacity(center.history.isEmpty ? 0.5 : 1)
    }

    private var resetButton: some View {
        Button {
            center.resetToBuiltin()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.counterclockwise")
                Text("恢复内置规则")
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
            }
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Capsule().fill(Color.white.opacity(0.08)))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 说明

    private var aboutCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("规则包说明", systemImage: "info.circle")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.amber)
            Text("规则包是 JSON（schema = misheng.source.rules），可放在任意 https 静态地址；启用后 QQ 解析优先走新接口，App 无需重装。规则包只包含解析地址模板，不保存账号、Cookie 或密钥。")
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.subtext.opacity(0.85))
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            Text("字段：version（大于 0）、updatedAt、notes、qqResolvers（name / urlTemplate / enabled）。urlTemplate 必须含 http 前缀与 {mid} 占位符。")
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.subtext.opacity(0.8))
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .glassCard(cornerRadius: 22)
    }
}

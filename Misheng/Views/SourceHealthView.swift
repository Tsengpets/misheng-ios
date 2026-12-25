import SwiftUI
import Combine

/// 音源健康与优先级：按健康中心优先级顺序展示各源状态、统计与错误，
/// 支持上下移调整优先级、启停音源、重置健康统计。
struct SourceHealthView: View {
    @EnvironmentObject var store: PlayerStore
    @Environment(\.dismiss) private var dismiss
    @State private var tick = 0

    private var order: [String] { SourceHealthCenter.shared.priorityOrder() }

    var body: some View {
        let _ = tick
        ZStack {
            Theme.background
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    headerRow
                    noteCard
                    sourceListCard
                    resetButton
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 30)
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.bgMid)
        .onReceive(NotificationCenter.default.publisher(for: SourceHealthCenter.didChangeNotification)) { _ in
            tick += 1
        }
    }

    private var headerRow: some View {
        HStack {
            Text("音源健康与优先级")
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

    private var noteCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("优先级与开关", systemImage: "slider.horizontal.3")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.amber)
            Text("列表顺序即解析/搜索优先级；关闭某音源后会自动使用下一个。")
                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.subtext)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .glassCard(cornerRadius: 22)
    }

    private var sourceListCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(order.enumerated()), id: \.element) { entry in
                sourceRow(id: entry.element, index: entry.offset)
            }
        }
    }

    private func sourceRow(id: String, index: Int) -> some View {
        let record = SourceHealthCenter.shared.record(for: id)
        let status = SourceHealthCenter.shared.status(for: id)
        let enabled = store.isSourceEnabled(id)
        return VStack(alignment: .leading, spacing: 10) {
            topRow(id: id, index: index, status: status)
            statsRow(record: record)
            if let err = record.lastError, !err.isEmpty {
                Text(err)
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.red.opacity(0.9))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            moveRow(id: id, index: index)
        }
        .padding(14)
        .glassCard(cornerRadius: 18)
        .opacity(enabled ? 1 : 0.55)
    }

    private func topRow(id: String, index: Int, status: SourceHealthStatus) -> some View {
        HStack(spacing: 10) {
            Text("\(index + 1)")
                .font(.system(size: 12, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.subtext)
                .frame(width: 18)
            Circle().fill(statusColor(status)).frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 2) {
                Text(label(for: id))
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.text)
                Text(statusText(status))
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(statusColor(status))
            }
            Spacer()
            Toggle("", isOn: Binding(
                get: { store.isSourceEnabled(id) },
                set: { store.setSourceEnabled(id, $0) }
            ))
            .labelsHidden()
            .tint(Theme.amber)
        }
    }

    private func statsRow(record: SourceHealthRecord) -> some View {
        HStack(spacing: 12) {
            Text("成功 \(record.successCount)")
            Text("失败 \(record.failureCount)")
            if let avg = record.avgLatencyMs {
                Text("平均 \(avg) ms")
            }
            if let last = record.lastSuccessAt {
                Text("上次成功 \(relativeText(last))")
            }
        }
        .font(.system(size: 11.5, weight: .medium, design: .rounded))
        .foregroundStyle(Theme.subtext)
    }

    private func moveRow(id: String, index: Int) -> some View {
        HStack(spacing: 8) {
            Button {
                SourceHealthCenter.shared.moveSource(id, up: true)
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Theme.text)
                    .frame(width: 34, height: 30)
                    .background(Capsule().fill(Color.white.opacity(0.07)))
            }
            .buttonStyle(.plain)
            .disabled(index == 0)
            Button {
                SourceHealthCenter.shared.moveSource(id, up: false)
            } label: {
                Image(systemName: "arrow.down")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Theme.text)
                    .frame(width: 34, height: 30)
                    .background(Capsule().fill(Color.white.opacity(0.07)))
            }
            .buttonStyle(.plain)
            .disabled(index == order.count - 1)
            Spacer()
        }
    }

    private var resetButton: some View {
        Button {
            SourceHealthCenter.shared.resetHealth()
        } label: {
            Text("重置健康统计")
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.text)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(Capsule().fill(Color.white.opacity(0.08)))
        }
        .buttonStyle(.plain)
    }

    private func label(for id: String) -> String {
        store.sources.first { $0.id == id }?.label ?? id
    }

    private func statusColor(_ status: SourceHealthStatus) -> Color {
        switch status {
        case .healthy: return .green
        case .degraded: return Theme.amber
        case .down: return .red
        case .unknown: return Theme.subtext
        }
    }

    private func statusText(_ status: SourceHealthStatus) -> String {
        switch status {
        case .healthy: return "正常"
        case .degraded: return "波动"
        case .down: return "不可用"
        case .unknown: return "未记录"
        }
    }

    private func relativeText(_ date: Date) -> String {
        let interval = Date().timeIntervalSince(date)
        if interval < 60 { return "刚刚" }
        if interval < 3600 { return "\(Int(interval / 60)) 分钟前" }
        if interval < 86400 { return "\(Int(interval / 3600)) 小时前" }
        return "\(Int(interval / 86400)) 天前"
    }
}

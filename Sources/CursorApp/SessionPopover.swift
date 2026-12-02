import SwiftUI
import Charts
import CursorCore

struct SessionOverview: Equatable {
    var editor = "PowerPoint"
    var model = "Codex CLI"
    var document = ""
    var phase = ""
    var detail = ""
    var primary = "开始预测"
    var enabled = false
}

final class PopoverState: ObservableObject {
    @Published var overview = SessionOverview()
    @Published var updateTitle: String?
    @Published var days: [String: EditingDay] = [:]
}

enum PopoverAction { case session, general, workspace, update, quit }

struct SessionPopover: View {
    @ObservedObject var state: PopoverState
    var perform: (PopoverAction) -> Void
    @AppStorage("showUsageDashboard") private var usage = false
    @State private var rangeIndex = 1
    @State private var showAccepted = false
    @Environment(\.colorScheme) private var scheme
    private var info: SessionOverview { state.overview }
    private var card: Color { Color(nsColor: WorkspaceTheme.card) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Office Cursor").font(.system(size: 17, weight: .semibold))
                Spacer()
                Button { perform(.general) } label: { Image(systemName: "gearshape").font(.system(size: 16)) }
                    .accessibilityLabel("通用设置")
            }
            HStack(spacing: 2) {
                tab("协作", false)
                tab("用量", true)
            }.padding(3).background(card, in: RoundedRectangle(cornerRadius: 10))
            if usage {
                usageDashboard
            } else {
                HStack(spacing: 8) {
                    tile("当前应用", info.editor, icon: "macwindow")
                    tile("会话状态", info.phase, icon: "waveform")
                }
                VStack(alignment: .leading, spacing: 7) {
                    Label(info.document.isEmpty ? "当前文稿" : info.document, systemImage: "doc.text")
                        .font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                    Text(info.detail.isEmpty ? info.model : info.detail)
                        .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(12).background(card, in: RoundedRectangle(cornerRadius: 10))
                action(info.primary, info.primary.contains("暂停") ? "pause" : (info.primary.contains("解锁") ? "lock.open" : "play"), .session)
                    .disabled(!info.enabled)
            }
            if let title = state.updateTitle { action(title, "arrow.down.circle", .update) }
            Divider()
            HStack {
                Button { perform(.workspace) } label: { Label("打开主窗口", systemImage: "macwindow") }
                Spacer()
                Button { perform(.quit) } label: { Label("退出", systemImage: "power") }
            }.padding(.vertical, 3)
        }
        .padding(16).frame(width: 320)
        .buttonStyle(.plain)
        .background(LinearGradient(colors: [Color(nsColor: WorkspaceTheme.canvas), scheme == .dark ? Color(white: 0.20) : Color(white: 0.95)], startPoint: .topLeading, endPoint: .bottomTrailing))
    }

    private var usageDashboard: some View {
        let ranges = ["当天", "近 7 天", "近 30 天", "全部"]
        let interval = EditingActivity.interval(state.days, span: [1, 7, 30, nil][rangeIndex])
        let count = interval.total
        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 2) {
                ForEach(ranges.indices, id: \.self) { index in
                    Button { rangeIndex = index } label: {
                        Text(ranges[index]).font(.system(size: 12)).frame(maxWidth: .infinity).padding(.vertical, 5)
                            .background(index == rangeIndex ? Color.primary.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 7))
                            .contentShape(Rectangle())
                    }.accessibilityAddTraits(index == rangeIndex ? .isSelected : [])
                }
            }.padding(3).background(card, in: RoundedRectangle(cornerRadius: 9))
            HStack(spacing: 7) {
                tile("生成建议", count.previews.formatted(), icon: "sparkles")
                tile("已采纳", count.accepted.formatted(), icon: "checkmark")
            }
            HStack(spacing: 7) {
                tile("Word 建议", count.word.formatted(), icon: "doc.text")
                tile("PPT 建议", count.slides.formatted(), icon: "rectangle.on.rectangle")
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("协作趋势").font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Picker("趋势指标", selection: $showAccepted) {
                        Text("建议").tag(false)
                        Text("采纳").tag(true)
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 105)
                }
                if (showAccepted ? count.accepted : count.previews) > 0 {
                    ActivityChart(interval: interval, accepted: showAccepted)
                } else {
                    Text("这段时间暂无" + (showAccepted ? "采纳记录" : "建议记录"))
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 86)
                }
            }.padding(12).background(card, in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private func tab(_ label: String, _ value: Bool) -> some View {
        Button { usage = value } label: {
            Text(label).fontWeight(.medium).frame(maxWidth: .infinity).padding(.vertical, 6)
                .background(usage == value ? Color.primary.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }.accessibilityAddTraits(usage == value ? .isSelected : [])
    }
    private func tile(_ label: String, _ value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(label, systemImage: icon).font(.system(size: 11)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 16, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(12).background(card, in: RoundedRectangle(cornerRadius: 10))
    }
    private func action(_ title: String, _ icon: String, _ target: PopoverAction) -> some View {
        Button { perform(target) } label: {
            Label(title, systemImage: icon)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10).background(card, in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }
    }
}

private struct ActivityChart: View {
    let interval: ActivityInterval
    let accepted: Bool
    var body: some View {
        VStack(spacing: 4) {
            Chart(Array(interval.buckets.enumerated()), id: \.offset) { offset, bucket in
                BarMark(x: .value("日期", String(offset)), y: .value("次数", accepted ? bucket.count.accepted : bucket.count.previews))
                    .foregroundStyle(Color.cyan).cornerRadius(3)
                    .accessibilityLabel(bucket.id.formatted(date: .abbreviated, time: .omitted))
            }
            .chartXAxis(.hidden)
            .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) }
            .frame(height: 72)
            HStack {
                Text(interval.start, format: .dateTime.month(.twoDigits).day(.twoDigits))
                Spacer()
                if interval.end != interval.start { Text(interval.end, format: .dateTime.month(.twoDigits).day(.twoDigits)) }
            }.font(.caption2).foregroundStyle(.secondary)
        }
    }
}

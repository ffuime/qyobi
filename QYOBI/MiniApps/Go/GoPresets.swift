import SwiftUI

enum GoEditTarget: Identifiable {
    case new
    case edit(GoPreset)

    var id: String {
        switch self {
        case .new: return "new"
        case .edit(let preset): return preset.id
        }
    }
}

/// プリセットの一覧。タップで使う、左スワイプで削除、右スワイプで編集、＋で追加。
struct GoPresetSheet: View {
    private let go = GoStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var editing: GoEditTarget?
    @State private var deleting: GoPreset?

    var body: some View {
        NavigationStack {
            List {
                ForEach(go.presets) { preset in
                    Button {
                        go.select(preset.id)
                        dismiss()
                    } label: {
                        row(preset)
                    }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .trailing) {
                        // 確認してから消すので、行がすぐ消える destructive にはしない
                        Button("削除", systemImage: "trash.fill") { deleting = preset }
                            .tint(.red)
                    }
                    .swipeActions(edge: .leading) {
                        Button("編集", systemImage: "pencil") { editing = .edit(preset) }
                            .tint(.gray)
                    }
                }
            }
            .listStyle(.plain)
            .contentMargins(.bottom, 96, for: .scrollContent)
            .overlay {
                if go.presets.isEmpty {
                    ContentUnavailableView(
                        "プリセットがありません",
                        systemImage: "timer",
                        description: Text("右下のボタンで追加できます。")
                    )
                }
            }
            .navigationTitle("プリセット")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
            }
            .overlay(alignment: .bottomTrailing) { fab }
            .alert(
                "「\(deleting.map { go.displayName(of: $0) } ?? "")」を削除しますか？",
                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                presenting: deleting
            ) { preset in
                Button("キャンセル", role: .cancel) {}
                Button("削除", role: .destructive) {
                    withAnimation { go.delete(preset.id) }
                }
            }
        }
        .tint(.primary)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .sheet(item: $editing) { target in
            GoEditorView(target: target)
        }
    }

    private var fab: some View {
        Button { editing = .new } label: {
            Image(systemName: "plus")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(Color(.systemBackground))
                .frame(width: 62, height: 62)
                .modifier(GoFABBackground())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .padding(.trailing, 20)
        .padding(.bottom, 16)
        .accessibilityLabel("プリセットを追加")
    }

    private func row(_ preset: GoPreset) -> some View {
        let selected = preset.id == go.state.selected
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(go.displayName(of: preset))
                    .font(.system(size: 15, weight: .bold))
                Text(preset.times.joined(separator: " - "))
                    .font(.system(size: 22, weight: .light))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            Spacer(minLength: 0)
            if selected {
                Image(systemName: "checkmark")
                    .fontWeight(.semibold)
            }
        }
        .foregroundStyle(.primary)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// 白黒の丸いボタン
private struct GoFABBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(.regular.tint(.primary).interactive(), in: .circle)
        } else {
            content
                .background(Circle().fill(Color.primary))
                .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
        }
    }
}

/// 「保存」。黒背景（ダークでは白背景）
private struct GoSaveButton: View {
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let button = Button(action: action) {
            Text("保存")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(isEnabled ? Color(.systemBackground) : Color.secondary)
                .frame(width: 140)
                .padding(.vertical, 8)
        }
        .tint(.primary)
        if #available(iOS 26, *) {
            button.buttonStyle(.glassProminent)
        } else {
            button.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
        }
    }
}

// MARK: - 編集

/// 先に時刻（1ページに1つ、10個まで）、次に名前。名前なしで保存すると一時的なプリセットになる。
struct GoEditorView: View {
    let target: GoEditTarget

    private let go = GoStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var hours: [String]
    @State private var minutes: [String]
    @State private var page = 0
    @State private var showName = false
    @State private var name: String
    @FocusState private var focus: Field?

    private enum Field: Hashable {
        case hour(Int), minute(Int)
    }

    init(target: GoEditTarget) {
        self.target = target
        let times: [String]
        switch target {
        case .new:
            // 30分後の時刻を1つ入れておく
            let date = Date.now.addingTimeInterval(30 * 60)
            let calendar = Calendar.current
            times = [GoData.format(hour: calendar.component(.hour, from: date), minute: calendar.component(.minute, from: date))]
            _name = State(initialValue: "")
        case .edit(let preset):
            times = preset.times
            _name = State(initialValue: preset.isTemporary ? "" : preset.name)
        }
        let parsed = times.prefix(GoPreset.maxTimes).map { $0.split(separator: ":").map(String.init) }
        let pad = Array(repeating: "", count: GoPreset.maxTimes - parsed.count)
        _hours = State(initialValue: parsed.map { $0.first ?? "" } + pad)
        _minutes = State(initialValue: parsed.map { $0.count > 1 ? $0[1] : "" } + pad)
    }

    private var title: String {
        if case .edit(let preset) = target { return go.displayName(of: preset) }
        return "新規プリセット"
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Text("No.\(page + 1)")
                    .font(.system(size: 26, weight: .bold))
                    .contentTransition(.numericText(value: Double(page)))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24)
                    .padding(.top, 8)

                Spacer(minLength: 0)

                TabView(selection: $page) {
                    ForEach(0..<GoPreset.maxTimes, id: \.self) { index in
                        slot(index).tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .frame(height: 150)
                .overlay(alignment: .leading) { pageButton(-1, icon: "chevron.left", label: "前の時刻") }
                .overlay(alignment: .trailing) { pageButton(1, icon: "chevron.right", label: "次の時刻") }

                if let problem {
                    Text(problem)
                        .font(.system(size: 12))
                        .foregroundStyle(.red)
                        .padding(.horizontal, 24)
                        .padding(.top, 8)
                }

                Spacer(minLength: 0)

                GoSaveButton {
                    focus = nil
                    showName = true
                }
                .disabled(problem != nil)
                .padding(.bottom, 20)
            }
            .animation(.snappy, value: page)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .tint(.primary)
        .onChange(of: focus) { _, new in
            guard new != nil else { return }
            // 欄に入ったら中身を選んでおき、そのまま打ちかえられるようにする
            DispatchQueue.main.async {
                UIApplication.shared.sendAction(#selector(UIResponder.selectAll(_:)), to: nil, from: nil, for: nil)
            }
        }
        .task {
            try? await Task.sleep(for: .milliseconds(400))
            focus = .hour(0)
        }
        .sheet(isPresented: $showName) {
            GoNameSheet(name: $name, onSave: commit)
        }
    }

    private func slot(_ index: Int) -> some View {
        HStack(spacing: 16) {
            timeField(hour: true, index)
            Text(":")
                .font(.system(size: 44, weight: .bold))
                .foregroundStyle(.secondary)
            timeField(hour: false, index)
        }
    }

    private func timeField(hour: Bool, _ index: Int) -> some View {
        VStack(spacing: 6) {
            TextField("00", text: binding(hour: hour, index))
                .font(.system(size: 72, weight: .bold))
                .monospacedDigit()
                .multilineTextAlignment(.center)
                .keyboardType(.numberPad)
                .focused($focus, equals: hour ? .hour(index) : .minute(index))
                .frame(width: 120)
                .accessibilityLabel(hour ? "時" : "分")
            Rectangle()
                .fill(Color.primary.opacity(0.3))
                .frame(width: 120, height: 2)
        }
    }

    private func pageButton(_ step: Int, icon: String, label: String) -> some View {
        let next = page + step
        let valid = (0..<GoPreset.maxTimes).contains(next)
        return Button { page = next } label: {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 44, height: 150)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(valid ? 1 : 0)
        .disabled(!valid)
        .accessibilityLabel(label)
    }

    /// 数字だけ、2けたまで。「時」が埋まれば「分」へ、「分」が埋まれば次のNo.へ進む。
    private func binding(hour: Bool, _ index: Int) -> Binding<String> {
        Binding(
            get: { hour ? hours[index] : minutes[index] },
            set: { new in
                let digits = String(new.compactMap(\.wholeNumberValue).map(String.init).joined().prefix(2))
                let old = hour ? hours[index] : minutes[index]
                if hour { hours[index] = digits } else { minutes[index] = digits }
                // 欄に入っただけでも同じ値が書かれることがあるので、変わったときだけ進む
                guard digits != old, digits.count == 2, let value = Int(digits), value <= (hour ? 23 : 59) else { return }
                if hour {
                    focus = .minute(index)
                } else if index + 1 < GoPreset.maxTimes {
                    page = index + 1
                    focus = .hour(index + 1)
                }
            }
        )
    }

    /// 1つは必要で、途中を空けず、早い順に入れる
    private var problem: String? {
        let filled = (0..<GoPreset.maxTimes).filter { !hours[$0].isEmpty || !minutes[$0].isEmpty }
        guard let last = filled.last else { return "時刻を入力してください" }
        var previous = -1
        for index in 0...last {
            guard let hour = Int(hours[index]), let minute = Int(minutes[index]), hour <= 23, minute <= 59 else {
                return "時刻を途中で空けず、00〜23時・00〜59分で入力してください"
            }
            let value = hour * 60 + minute
            if value < previous { return "左の時刻以降を入力してください" }
            previous = value
        }
        return nil
    }

    private func commit() {
        let times = (0..<GoPreset.maxTimes).compactMap { index -> String? in
            guard let hour = Int(hours[index]), let minute = Int(minutes[index]) else { return nil }
            return GoData.format(hour: hour, minute: minute)
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? GoPreset.temporaryName : trimmed
        switch target {
        case .new:
            go.save(GoPreset(id: GoData.newID(), name: finalName, times: times, createdAt: .now))
        case .edit(var preset):
            // 名前を付けると消えなくなり、名前を外すとそこから24時間
            if preset.isTemporary != (finalName == GoPreset.temporaryName) { preset.createdAt = .now }
            preset.name = finalName
            preset.times = times
            go.save(preset)
        }
        Haptics.notify(.success)
        dismiss()
    }
}

/// 2つめの手順：プリセットの名前
private struct GoNameSheet: View {
    @Binding var name: String
    var onSave: () -> Void

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 6) {
                    TextField("例：通勤時間", text: $name)
                        .font(.system(size: 34, weight: .bold))
                        .focused($focused)
                        .submitLabel(.done)
                        .onSubmit(onSave)
                    Rectangle()
                        .fill(Color.primary)
                        .frame(height: 2)
                    Text("空のまま保存すると、24時間で消えます。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 32)
                Spacer(minLength: 0)
                GoSaveButton(action: onSave)
                    .padding(.bottom, 20)
            }
            .navigationTitle("プリセット名")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .tint(.primary)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .task {
            try? await Task.sleep(for: .milliseconds(350))
            focused = true
        }
    }
}

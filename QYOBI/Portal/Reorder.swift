import SwiftUI
import UniformTypeIdentifiers

enum HomeSection: Equatable {
    case favorites
    case grid
}

/// ドラッグ中のアイテム。セクションをまたいだ並び替えを防ぐためにセクションも持つ。
struct DragToken: Equatable {
    let section: HomeSection
    let id: String
}

/// ドラッグ中のアイテムが別のアイテムに重なったら、その位置へ移動する。
struct ReorderDropDelegate: DropDelegate {
    let section: HomeSection
    let target: String
    @Binding var items: [String]
    @Binding var dragging: DragToken?

    func validateDrop(info: DropInfo) -> Bool {
        dragging?.section == section
    }

    func dropEntered(info: DropInfo) {
        guard let dragging, dragging.section == section, dragging.id != target,
              let from = items.firstIndex(of: dragging.id),
              let to = items.firstIndex(of: target) else { return }
        withAnimation(.snappy) {
            items.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        return true
    }
}

extension View {
    /// 並び替えモードのときだけ、長押しドラッグで並び替えられるようにする。
    @ViewBuilder
    func reorderable(
        _ enabled: Bool,
        section: HomeSection,
        id: String,
        items: Binding<[String]>,
        dragging: Binding<DragToken?>
    ) -> some View {
        if enabled {
            self
                .onDrag {
                    dragging.wrappedValue = DragToken(section: section, id: id)
                    return NSItemProvider(object: id as NSString)
                }
                .onDrop(
                    of: [UTType.text],
                    delegate: ReorderDropDelegate(section: section, target: id, items: items, dragging: dragging)
                )
                .opacity(dragging.wrappedValue == DragToken(section: section, id: id) ? 0.35 : 1)
        } else {
            self
        }
    }

    /// 並び替えモード中に小刻みに揺らす。angle は揺れの角度（大きいカードは小さめに）。
    @ViewBuilder
    func jiggle(_ active: Bool, angle: Double = 2) -> some View {
        if active {
            self.phaseAnimator([-angle, angle]) { content, angle in
                content.rotationEffect(.degrees(angle))
            } animation: { _ in
                .easeInOut(duration: 0.12)
            }
        } else {
            self
        }
    }
}

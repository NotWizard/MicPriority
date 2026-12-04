import AppKit
import MicPriorityCore
import SwiftUI

// AppKit owns gap insertion, scrolling and drag cancellation; ordering commits only on drop.
struct PriorityTable: NSViewRepresentable {
    static let rowHeight: CGFloat = 50

    @ObservedObject var controller: InputController

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSScrollView {
        let table = NSTableView()
        table.headerView = nil
        table.style = .plain
        table.backgroundColor = .clear
        table.rowHeight = Self.rowHeight
        table.intercellSpacing = .zero
        table.selectionHighlightStyle = .none
        table.allowsMultipleSelection = false
        table.verticalMotionCanBeginDrag = true
        table.setAccessibilityLabel("麦克风优先级，可拖动排序")
        table.draggingDestinationFeedbackStyle = .gap
        table.registerForDraggedTypes([Coordinator.dragType])
        table.setDraggingSourceOperationMask(.move, forLocal: true)
        table.setDraggingSourceOperationMask([], forLocal: false)
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("priority"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.dataSource = context.coordinator
        table.delegate = context.coordinator
        context.coordinator.table = table
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = table
        return scroll
    }
    func updateNSView(_ view: NSScrollView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.syncOrder()
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        static let dragType = NSPasteboard.PasteboardType("com.local.MicPriority.priorityUID")
        var parent: PriorityTable
        weak var table: NSTableView?
        private var dragging = false
        private var displayedUIDs: [String]
        init(_ parent: PriorityTable) {
            self.parent = parent
            displayedUIDs = parent.controller.preferences.priorities.map(\.uid)
        }
        // The hosted rows observe live state. Rebuilding their native views on every
        // device scan would discard keyboard focus and interrupt the row menu.
        func syncOrder() {
            guard !dragging else { return }
            let latest = parent.controller.preferences.priorities.map(\.uid)
            guard latest != displayedUIDs else { return }
            displayedUIDs = latest
            table?.reloadData()
        }
        func numberOfRows(in tableView: NSTableView) -> Int { displayedUIDs.count }
        func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { true }
        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard displayedUIDs.indices.contains(row) else { return nil }
            return NSHostingView(rootView: PriorityRow(controller: parent.controller, uid: displayedUIDs[row], index: row)
                .frame(maxWidth: .infinity, maxHeight: .infinity))
        }
        func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
            guard !parent.controller.configurationBlocked, displayedUIDs.indices.contains(row) else { return nil }
            let item = NSPasteboardItem()
            item.setString(displayedUIDs[row], forType: Self.dragType)
            return item
        }
        func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession,
                       willBeginAt screenPoint: NSPoint, forRowIndexes rowIndexes: IndexSet) {
            dragging = true
            session.animatesToStartingPositionsOnCancelOrFail = true
            if let index = rowIndexes.first, displayedUIDs.indices.contains(index) {
                let name = parent.controller.name(displayedUIDs[index])
                let appearance = tableView.effectiveAppearance
                let preview = NSImage(size: NSSize(width: 248, height: 34), flipped: false) { bounds in
                    appearance.performAsCurrentDrawingAppearance {
                        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 9, yRadius: 9)
                        NSColor.windowBackgroundColor.setFill()
                        shape.fill()
                        NSColor.separatorColor.withAlphaComponent(0.6).setStroke()
                        shape.lineWidth = 0.75
                        shape.stroke()

                        let style = NSMutableParagraphStyle()
                        style.lineBreakMode = .byTruncatingTail
                        let title = NSMutableAttributedString(string: "\(index + 1)   ", attributes: [
                            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold),
                            .foregroundColor: NSColor.systemBlue, .paragraphStyle: style
                        ])
                        title.append(NSAttributedString(string: name, attributes: [
                            .font: NSFont.systemFont(ofSize: 12, weight: .medium),
                            .foregroundColor: NSColor.labelColor, .paragraphStyle: style
                        ]))
                        title.draw(in: bounds.insetBy(dx: 12, dy: 9))
                    }
                    return true
                }
                session.enumerateDraggingItems(options: [], for: tableView, classes: [NSPasteboardItem.self], searchOptions: [:]) { item, _, _ in
                    item.setDraggingFrame(NSRect(origin: item.draggingFrame.origin, size: preview.size), contents: preview)
                }
            }
        }
        func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession,
                       endedAt screenPoint: NSPoint, operation: NSDragOperation) {
            dragging = false
            syncOrder()
        }
        func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo,
                       proposedRow row: Int, proposedDropOperation operation: NSTableView.DropOperation) -> NSDragOperation {
            guard dragging, info.draggingSource as? NSTableView === tableView, !parent.controller.configurationBlocked,
                  displayedUIDs == parent.controller.preferences.priorities.map(\.uid),
                  info.draggingPasteboard.string(forType: Self.dragType) != nil,
                  (0...numberOfRows(in: tableView)).contains(row) else { return [] }
            tableView.setDropRow(row, dropOperation: .above)
            return .move
        }
        func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo,
                       row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
            guard self.tableView(tableView, validateDrop: info, proposedRow: row, proposedDropOperation: dropOperation) == .move,
                  let uid = info.draggingPasteboard.string(forType: Self.dragType),
                  let index = parent.controller.preferences.priorities.firstIndex(where: { $0.uid == uid }) else { return false }
            parent.controller.move(from: IndexSet(integer: index), to: row)
            return true
        }
    }
}

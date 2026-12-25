import AppKit
import MicPriorityCore
import SwiftUI

// AppKit handles tracking, scrolling and cancellation. Only a completed drop changes preferences.
struct PriorityTable: NSViewRepresentable {
    static let rowHeight: CGFloat = 50

    @ObservedObject var controller: InputController
    @Binding var dropRank: Int?

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSScrollView {
        let table = ReorderTable()
        table.target = context.coordinator
        table.action = #selector(Coordinator.selectInput(_:))
        table.headerView = nil
        table.style = .plain
        table.backgroundColor = .clear
        table.rowHeight = Self.rowHeight
        table.intercellSpacing = .zero
        table.selectionHighlightStyle = .none
        table.allowsMultipleSelection = false
        table.verticalMotionCanBeginDrag = true
        table.setAccessibilityLabel("麦克风优先级，可拖动排序")
        table.draggingDestinationFeedbackStyle = .none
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

    private final class ReorderTable: NSTableView {
        private var coordinator: Coordinator? { delegate as? Coordinator }

        // Let the table distinguish a click from a drag. The menu at the
        // trailing edge and keyboard/VoiceOver activation stay with SwiftUI.
        override func hitTest(_ point: NSPoint) -> NSView? {
            let hit = super.hitTest(point)
            guard hit != nil, NSApp.currentEvent?.type == .leftMouseDown else { return hit }
            let location = convert(point, from: superview)
            if location.x < bounds.maxX - PriorityRow.menuInset, row(at: location) >= 0 { return self }
            return hit
        }

        // NSTableView skips validateDrop when the pointer returns to its
        // starting row. Track that move too so the slot never lags behind.
        override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
            let operation = super.draggingUpdated(sender)
            coordinator?.previewDrop(in: self, info: sender)
            return operation
        }

        override func draggingExited(_ sender: NSDraggingInfo?) {
            super.draggingExited(sender)
            coordinator?.showGap(nil)
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        static let dragType = NSPasteboard.PasteboardType("com.local.MicPriority.priorityUID")
        var parent: PriorityTable
        weak var table: NSTableView?
        private var sourceRow: Int?
        private var gap: Int?
        private var displayedUIDs: [String]
        init(_ parent: PriorityTable) {
            self.parent = parent
            displayedUIDs = parent.controller.preferences.priorities.map(\.uid)
        }
        // The hosted rows observe live state. Rebuilding their native views on every
        // device scan would discard keyboard focus and interrupt the row menu.
        func syncOrder() {
            guard sourceRow == nil else { return }
            let latest = parent.controller.preferences.priorities.map(\.uid)
            guard latest != displayedUIDs else { return }
            displayedUIDs = latest
            table?.reloadData()
        }

        @objc func selectInput(_ table: NSTableView) {
            guard let event = NSApp.currentEvent, event.type == .leftMouseUp,
                  table.convert(event.locationInWindow, from: nil).x >= PriorityRow.selectionInset,
                  sourceRow == nil, displayedUIDs.indices.contains(table.clickedRow) else { return }
            parent.controller.select(displayedUIDs[table.clickedRow])
        }

        func numberOfRows(in tableView: NSTableView) -> Int { displayedUIDs.count }
        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard displayedUIDs.indices.contains(row) else { return nil }
            var index = row
            if let gap, let sourceRow {
                if row == gap {
                    let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
                    let blue = Color(nsColor: .systemBlue)
                    let slot = shape.fill(blue.opacity(0.10))
                        .overlay { shape.strokeBorder(blue, style: StrokeStyle(lineWidth: 1, dash: [4, 3])) }
                        .padding(.vertical, 1)
                    return NSHostingView(rootView: slot)
                }
                if row >= sourceRow && row < gap { index += 1 }
                if row > gap && row <= sourceRow { index -= 1 }
            }
            return NSHostingView(rootView: PriorityRow(controller: parent.controller, uid: displayedUIDs[index], index: row)
                .frame(maxWidth: .infinity, maxHeight: .infinity))
        }

        func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
            guard displayedUIDs.count > 1, !parent.controller.configurationBlocked, displayedUIDs.indices.contains(row) else { return nil }
            let item = NSPasteboardItem()
            item.setString(displayedUIDs[row], forType: Self.dragType)
            return item
        }

        func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession,
                       willBeginAt screenPoint: NSPoint, forRowIndexes rowIndexes: IndexSet) {
            guard let index = rowIndexes.first, displayedUIDs.indices.contains(index) else { return }
            sourceRow = index
            showGap(index)
            session.animatesToStartingPositionsOnCancelOrFail = true
            let frame = tableView.rect(ofRow: index)
            let dark = tableView.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let row = PriorityRow(controller: parent.controller, uid: displayedUIDs[index], index: index, isPreview: true)
                .frame(width: frame.width, height: frame.height)
                .environment(\.colorScheme, dark ? .dark : .light)
            let renderer = ImageRenderer(content: row)
            renderer.scale = tableView.window?.backingScaleFactor ?? 2
            guard let preview = renderer.nsImage else { return }
            session.enumerateDraggingItems(options: [], for: tableView, classes: [NSPasteboardItem.self], searchOptions: [:]) { item, _, _ in
                item.setDraggingFrame(frame, contents: preview)
            }
        }

        func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession,
                       endedAt screenPoint: NSPoint, operation: NSDragOperation) {
            sourceRow = nil
            gap = nil
            parent.dropRank = nil
            // Even a cancelled drag needs to replace the placeholder with a live row.
            displayedUIDs = parent.controller.preferences.priorities.map(\.uid)
            tableView.reloadData()
        }

        func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo,
                       proposedRow row: Int, proposedDropOperation operation: NSTableView.DropOperation) -> NSDragOperation {
            guard validSource(in: tableView, info: info) != nil else { return [] }
            previewDrop(in: tableView, info: info)
            return gap == nil ? [] : .move
        }

        func previewDrop(in tableView: NSTableView, info: NSDraggingInfo) {
            guard sourceRow != nil, info.draggingSource as? NSTableView === tableView else { return }
            let row = tableView.row(at: tableView.convert(info.draggingLocation, from: nil))
            showGap(displayedUIDs.indices.contains(row) ? row : nil)
        }

        func showGap(_ target: Int?) {
            guard target != gap, let sourceRow else { return }
            let from = gap ?? sourceRow
            let to = target ?? sourceRow
            gap = target
            parent.dropRank = target.map { $0 + 1 }
            table?.reloadData(forRowIndexes: IndexSet(integersIn: min(from, to)...max(from, to)), columnIndexes: [0])
        }

        private func validSource(in tableView: NSTableView, info: NSDraggingInfo) -> Int? {
            guard let sourceRow, info.draggingSource as? NSTableView === tableView,
                  !parent.controller.configurationBlocked,
                  displayedUIDs == parent.controller.preferences.priorities.map(\.uid),
                  info.draggingPasteboard.string(forType: Self.dragType) == displayedUIDs[sourceRow] else { return nil }
            return sourceRow
        }

        func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo,
                       row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
            // Commit the displayed slot, even at a row boundary where AppKit
            // can propose an insertion before or after the hovered row.
            guard let source = validSource(in: tableView, info: info), let target = gap else { return false }
            if source != target {
                parent.controller.move(from: [source], to: target > source ? target + 1 : target)
            }
            return true
        }
    }
}

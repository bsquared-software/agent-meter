import AppKit
import MeterCore

/// The controls inside the Manage Accounts dialog: a list of the accounts
/// that can be dragged into order, and under it the selected account's name.
/// Nothing is applied until Save.
@MainActor
final class ManageForm: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    struct Edit {
        var id: String
        var label: String
    }

    static let width: CGFloat = 300
    private static let rowHeight: CGFloat = 30
    private static let rowType = NSPasteboard.PasteboardType("software.bsquared.agent-meter.account-row")

    let view: NSView
    let name = NSTextField()
    private var accounts: [Account]
    private let color: (Account) -> NSColor
    /// The account whose details are in the controls, so they can be kept when the selection moves on.
    private var showing: String?

    private let table = NSTableView()

    init(accounts: [Account], color: @escaping (Account) -> NSColor) {
        self.accounts = accounts
        self.color = color
        let listHeight = Self.rowHeight * CGFloat(min(max(accounts.count, 1), 8)) + 20
        view = NSView(frame: NSRect(x: 0, y: 0, width: Self.width, height: listHeight + 40))
        super.init()

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("account"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.headerView = nil
        table.style = .inset
        table.rowHeight = Self.rowHeight
        table.intercellSpacing = NSSize(width: 0, height: 0)
        table.allowsEmptySelection = false
        table.allowsMultipleSelection = false
        table.backgroundColor = .clear
        table.dataSource = self
        table.delegate = self
        table.registerForDraggedTypes([Self.rowType])
        table.setDraggingSourceOperationMask(.move, forLocal: true)

        let scroll = NSScrollView(frame: NSRect(x: 0, y: 40, width: Self.width, height: listHeight))
        scroll.documentView = table
        scroll.hasVerticalScroller = accounts.count > 8
        scroll.drawsBackground = true
        scroll.backgroundColor = .quaternarySystemFill
        scroll.borderType = .noBorder
        scroll.wantsLayer = true
        scroll.layer?.cornerRadius = 8
        scroll.layer?.masksToBounds = true

        name.frame = NSRect(x: 0, y: 0, width: Self.width, height: 24)
        name.placeholderString = "Name"
        [scroll, name].forEach(view.addSubview)
        table.sizeLastColumnToFit()

        table.reloadData()
        table.selectRowIndexes([0], byExtendingSelection: false)
        load()
    }

    /// Every account as edited, in the order it was dragged into.
    var edits: [Edit] {
        keep()
        return accounts.map { Edit(id: $0.id, label: $0.label) }
    }

    var selectedID: String? {
        accounts.indices.contains(table.selectedRow) ? accounts[table.selectedRow].id : nil
    }

    /// Copies what is in the controls back onto the account they belong to.
    private func keep() {
        guard let showing, let index = accounts.firstIndex(where: { $0.id == showing }) else { return }
        let typed = name.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !typed.isEmpty { accounts[index].label = typed }
        table.reloadData(forRowIndexes: IndexSet(integersIn: accounts.indices), columnIndexes: [0])
    }

    private func load() {
        guard accounts.indices.contains(table.selectedRow) else { return }
        let account = accounts[table.selectedRow]
        showing = account.id
        name.stringValue = account.label
    }

    // MARK: - List

    func numberOfRows(in tableView: NSTableView) -> Int { accounts.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let account = accounts[row]
        let text = NSMutableAttributedString(string: "● ", attributes: [.foregroundColor: color(account), .font: NSFont.systemFont(ofSize: NSFont.systemFontSize)])
        text.append(NSAttributedString(string: account.label, attributes: [.font: NSFont.systemFont(ofSize: NSFont.systemFontSize)]))
        let detail = account.email
        if !detail.isEmpty {
            text.append(NSAttributedString(string: "   " + detail, attributes: [
                .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize), .foregroundColor: NSColor.secondaryLabelColor,
            ]))
        }
        let label = NSTextField(labelWithAttributedString: text)
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines = 1
        label.cell?.usesSingleLineMode = true
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.translatesAutoresizingMaskIntoConstraints = false
        // The grip says "drag me", as in System Settings lists.
        let grip = NSImageView(image: NSImage(systemSymbolName: "line.3.horizontal", accessibilityDescription: "Drag to reorder") ?? NSImage())
        grip.contentTintColor = .tertiaryLabelColor
        grip.translatesAutoresizingMaskIntoConstraints = false
        let cell = NSTableCellView()
        cell.addSubview(label)
        cell.addSubview(grip)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            label.trailingAnchor.constraint(lessThanOrEqualTo: grip.leadingAnchor, constant: -8),
            grip.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
            grip.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        keep()
        load()
    }

    // MARK: - Dragging a row to a new place

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        let item = NSPasteboardItem()
        item.setString(String(row), forType: Self.rowType)
        return item
    }

    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation operation: NSTableView.DropOperation) -> NSDragOperation {
        operation == .above ? .move : []
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        guard let text = info.draggingPasteboard.pasteboardItems?.first?.string(forType: Self.rowType),
              let from = Int(text), accounts.indices.contains(from) else { return false }
        keep()
        let destination = from < row ? row - 1 : row
        let moved = accounts.remove(at: from)
        accounts.insert(moved, at: min(max(destination, 0), accounts.count))
        showing = nil
        table.reloadData()
        if let index = accounts.firstIndex(where: { $0.id == moved.id }) {
            table.selectRowIndexes([index], byExtendingSelection: false)
        }
        load()
        return true
    }
}

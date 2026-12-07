import AppKit
import SwiftUI

/// Keeps the native drag payload and security scopes alive until AppKit finishes.
@MainActor final class ShelfDragCoordinator: NSObject, NSDraggingSource {
    private let shelf: FileShelf
    private let state: AppState?
    private var export: ShelfExport?
    init(shelf: FileShelf, state: AppState?) { self.shelf = shelf; self.state = state }
    @discardableResult func begin(ids: [UUID], from view: NSView, event: NSEvent) -> Bool {
        guard export == nil else { return false }
        let payload = shelf.beginExport(ids: ids)
        guard !payload.urls.isEmpty else { payload.finish(); shelf.error = "The original files are unavailable. Remove their references or locate the originals."; return false }
        export = payload; state?.shelfDragActive = true; state?.dismissBalloon()
        let items = payload.urls.enumerated().map { index, url in
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            let point = view.convert(event.locationInWindow, from: nil)
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            item.setDraggingFrame(NSRect(x: point.x + CGFloat(index % 4)*4, y: point.y, width: 40, height: 40), contents: icon)
            return item
        }
        let session = view.beginDraggingSession(with: items, event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
        return true
    }
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .move, .link] : []
    }
    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        if let export { shelf.finishExport(export, operation: operation) }
        export = nil; state?.shelfDragActive = false
    }
}

@MainActor final class ShelfDragHandle: NSView {
    var ids: [UUID] = []
    var title = "" { didSet { label.stringValue = title } }
    private let label = NSTextField(labelWithString: "")
    private let coordinator: ShelfDragCoordinator
    init(shelf: FileShelf, state: AppState?) {
        coordinator = ShelfDragCoordinator(shelf: shelf, state: state)
        super.init(frame: .zero)
        label.lineBreakMode = .byTruncatingMiddle; label.maximumNumberOfLines = 1
        label.font = .systemFont(ofSize:13); label.isSelectable = false
        addSubview(label)
        setAccessibilityElement(true); setAccessibilityRole(.button)
    }
    required init?(coder: NSCoder) { fatalError("Not used") }
    override func layout() { super.layout(); label.frame = bounds.insetBy(dx:10,dy:7) }
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) != nil ? self : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}
    override func mouseDragged(with event: NSEvent) { _ = coordinator.begin(ids:ids,from:self,event:event) }
}

struct ShelfDragRow: NSViewRepresentable {
    @ObservedObject var shelf: FileShelf
    var state: AppState?
    var ids: [UUID]
    var title: String
    func makeNSView(context: Context) -> ShelfDragHandle { ShelfDragHandle(shelf:shelf,state:state) }
    func updateNSView(_ view: ShelfDragHandle, context: Context) {
        view.ids = ids; view.title = title; view.setAccessibilityLabel(title + ". Drag to transfer.")
    }
}

struct CharacterShelfPopover: View {
    @ObservedObject var shelf: FileShelf
    let state: AppState
    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            Image(systemName:"pawprint.fill").foregroundStyle(.orange).frame(maxWidth:.infinity)
            Text("Carrying \(shelf.entries.count) \(shelf.entries.count == 1 ? "item" : "items")").font(.headline)
            Text("Drop more onto your companion. Drag all below, or drag a filename.").font(.caption).foregroundStyle(.secondary)
            ShelfDragRow(shelf:shelf,state:state,ids:shelf.entries.map(\.id),title:"↗ Drag all \(shelf.entries.count) \(shelf.entries.count == 1 ? "item" : "items")")
                .frame(height:36).background(Color.orange.opacity(0.15),in:RoundedRectangle(cornerRadius:8))
            ScrollView {
                LazyVStack(spacing:4) {
                    ForEach(shelf.entries) { entry in
                        HStack(spacing:2) {
                            ShelfDragRow(shelf:shelf,state:state,ids:[entry.id],title:"📄 " + entry.name)
                                .frame(height:34).help(shelf.url(for:entry)?.path ?? entry.name)
                            Button { shelf.remove(entry.id) } label: { Image(systemName:"xmark.circle") }
                                .buttonStyle(.plain).help("Remove reference only")
                        }
                    }
                }
            }.frame(maxHeight:210)
            if let error = shelf.error { Text(error).font(.caption).foregroundStyle(.red) }
        }.padding(26).frame(width:300)
            .foregroundStyle(Color(red:0.29,green:0.19,blue:0.16))
            .background {
                let shape=DashboardCookieShape(tailOffset:0,below:false)
                ZStack {
                    shape.fill(Color(red:1,green:0.74,blue:0.55)).offset(y:4)
                    shape.fill(LinearGradient(colors:[Color(red:1,green:0.98,blue:0.92),Color(red:1,green:0.94,blue:0.84)],startPoint:.top,endPoint:.bottom))
                    shape.stroke(.orange.opacity(0.25))
                }.allowsHitTesting(false)
            }.padding(6).tint(.orange)
    }
}

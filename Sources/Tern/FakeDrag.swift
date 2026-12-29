import AppKit

/// Files held over the window by a made-up mouse, for the window test.
final class FakeDrag: NSObject, NSDraggingInfo {
    let draggingPasteboard: NSPasteboard, draggingLocation: NSPoint
    weak var draggingDestinationWindow: NSWindow?
    init(_ files: [String], at p: NSPoint, in w: NSWindow) {
        draggingPasteboard = NSPasteboard(name: .init("tern-drag-\(UUID().uuidString)"))
        draggingPasteboard.clearContents()
        draggingPasteboard.writeObjects(files.map { NSURL(fileURLWithPath: $0) })
        draggingLocation = p
        draggingDestinationWindow = w
    }
    convenience init(text: String, at p: NSPoint, in w: NSWindow) {
        self.init([], at: p, in: w)
        draggingPasteboard.setString(text, forType: .string)
    }
    let draggingSourceOperationMask: NSDragOperation = [.copy, .move, .generic]
    let draggingSequenceNumber = Int.random(in: 1 ... 1_000_000)
    var draggedImageLocation: NSPoint { draggingLocation }
    var draggedImage: NSImage? { nil }
    var draggingSource: Any? { nil }
    var draggingFormation = NSDraggingFormation.default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    let springLoadingHighlight = NSSpringLoadingHighlight.none
    func slideDraggedImage(to p: NSPoint) {}
    func resetSpringLoading() {}
    func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {
        var stop: ObjCBool = false
        for (n, o) in (draggingPasteboard.readObjects(forClasses: classes, options: searchOptions) ?? []).enumerated() where !stop.boolValue {
            if let x = o as? NSPasteboardWriting { block(NSDraggingItem(pasteboardWriter: x), n, &stop) }
        }
    }

    /// Drops the files through whatever view is under the mouse; false if nothing there takes them.
    @discardableResult func land() -> Bool {
        func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
        guard let root = draggingDestinationWindow?.contentView else { return false }
        for v in all(root).reversed() where draggingPasteboard.availableType(from: v.registeredDraggedTypes) != nil && !v.isHiddenOrHasHiddenAncestor && v.bounds.contains(v.convert(draggingLocation, from: nil)) {
            // The grid asks a real drag for things this one can't answer, so its delegate is asked directly.
            if let g = v as? NSCollectionView {
                guard let d = g.delegate, let hit = g.indexPathForItem(at: g.convert(draggingLocation, from: nil)) else { continue }
                var at = hit as NSIndexPath, how = NSCollectionView.DropOperation.on
                guard let can = d.collectionView?(g, validateDrop: self, proposedIndexPath: &at, dropOperation: &how), can != [] else { continue }
                return d.collectionView?(g, acceptDrop: self, indexPath: at as IndexPath, dropOperation: how) ?? false
            }
            guard v.draggingEntered(self) != [] || v.draggingUpdated(self) != [] else { continue }
            if v.prepareForDragOperation(self), v.performDragOperation(self) { v.concludeDragOperation(self); return true }
        }
        return false
    }
}

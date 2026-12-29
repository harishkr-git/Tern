import Foundation

/// Adds up everything inside a folder, two folders at a time: that takes less of the processor than one entry after another,
/// where more at a time would be only a little faster and take far more of it.
enum FolderSize {
    typealias Sum = (files: Int, bytes: Int64, folders: Int, unread: Int)

    /// Always called away from the main thread. Stops early when the task it runs in is canceled.
    static func measure(_ root: String) -> Sum { measure(root, within: .infinity)! }
    /// Nil if it would take more than this many seconds.
    static func measure(_ root: String, within limit: TimeInterval) -> Sum? {
        let start = ProcessInfo.processInfo.systemUptime
        func late() -> Bool { ProcessInfo.processInfo.systemUptime - start > limit }
        let gate = NSCondition()
        var queue = [root], busy = 0, sum: Sum = (0, 0, 0, 0)
        withUnsafeCurrentTask { task in
            DispatchQueue.concurrentPerform(iterations: 2) { _ in
                gate.lock()
                while task?.isCancelled != true, !late() {
                    if let d = queue.popLast() {
                        busy += 1
                        gate.unlock()
                        let r = autoreleasepool { bulk(d, stop: late) ?? plain(d, stop: late) }
                        gate.lock()
                        busy -= 1
                        if let r {
                            queue += r.inside
                            sum = (sum.files + r.files, sum.bytes + r.bytes, sum.folders + r.inside.count, sum.unread)
                        } else { sum.unread += 1 }
                        gate.broadcast()
                    } else if busy == 0 { break } else { gate.wait() }
                }
                gate.broadcast()
                gate.unlock()
            }
        }
        return late() ? nil : sum
    }

    typealias Level = (inside: [String], files: Int, bytes: Int64)

    /// One folder, entry by entry. Nil if it can't be read.
    static func plain(_ dir: String, stop: () -> Bool = { false }) -> Level? {
        guard let l = try? Lister.list(dir, stop: stop) else { return nil }
        var out: Level = ([], 0, 0)
        for i in l { if i.isDir && !i.isLink { out.inside.append(i.path) } else { out.files += 1; out.bytes += i.size } }
        return out
    }
    /// One folder, many entries per call to the system. Nil if its disk can't do that.
    static func bulk(_ dir: String, stop: () -> Bool = { false }) -> Level? {
        let fd = open(dir, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        let named = attrgroup_t(bitPattern: ATTR_CMN_NAME) | attrgroup_t(bitPattern: ATTR_CMN_OBJTYPE), length = attrgroup_t(bitPattern: ATTR_FILE_DATALENGTH)
        var ask = attrlist()
        ask.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
        ask.commonattr = attrgroup_t(ATTR_CMN_RETURNED_ATTRS) | named
        ask.fileattr = length
        let room = 1 << 16, buffer = UnsafeMutableRawPointer.allocate(byteCount: room, alignment: 8)
        defer { buffer.deallocate() }
        var out: Level = ([], 0, 0)
        while true {
            let n = getattrlistbulk(fd, &ask, buffer, room, 0)
            if n == 0 || stop() { return out }
            if n < 0 { return nil }
            var entry = buffer
            for _ in 0..<n {
                // Each entry: its length, which attributes follow, then the name's place, the kind and, for files, the size.
                var p = entry + 4
                let got = p.loadUnaligned(as: attribute_set_t.self)
                guard got.commonattr & named == named else { return nil }
                p += MemoryLayout<attribute_set_t>.size
                let name = p + Int(p.loadUnaligned(as: attrreference_t.self).attr_dataoffset)
                p += MemoryLayout<attrreference_t>.size
                let kind = p.loadUnaligned(as: fsobj_type_t.self)
                p += MemoryLayout<fsobj_type_t>.size
                func path() -> String { Paths.join(dir, String(cString: name.assumingMemoryBound(to: CChar.self))) }
                if kind == VDIR.rawValue { out.inside.append(path()) }
                else {
                    out.files += 1
                    if kind == VREG.rawValue {
                        guard got.fileattr & length != 0 else { return nil }
                        out.bytes += p.loadUnaligned(as: Int64.self)
                    } else if kind == VLNK.rawValue { out.bytes += Lister.item(path())?.size ?? 0 }
                }
                entry += Int(entry.loadUnaligned(as: UInt32.self))
            }
        }
    }
}

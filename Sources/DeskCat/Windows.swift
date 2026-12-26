import AppKit

/// Reads where other apps' windows are. Positions need no special permission; titles and contents would, and are not read.
enum Windows {
    /// AppKit measures up from the bottom of the primary screen, the window server down from its top.
    private static var flip: Double { Double(NSScreen.screens.first?.frame.maxY ?? 0) }

    private static func frame(_ info: [String: Any]) -> WindowFrame? {
        guard info[kCGWindowLayer as String] as? Int == 0,
              info[kCGWindowIsOnscreen as String] as? Bool == true,
              (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.1,
              let id = info[kCGWindowNumber as String] as? Int,
              let b = info[kCGWindowBounds as String] as? NSDictionary,
              let r = CGRect(dictionaryRepresentation: b), r.width > 120, r.height > 60 else { return nil }
        return WindowFrame(id: id, minX: r.minX, minY: flip - r.maxY, maxX: r.maxX, maxY: flip - r.minY)
    }

    static func one(_ id: Int) -> WindowFrame? {
        let list = CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(id)) as? [[String: Any]]
        return list?.first.flatMap(frame)
    }

    /// Window tops with enough screen above them for the cat to fit.
    static func ledges(headroom: Double) -> [Ledge] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let screens = NSScreen.screens.map(\.frame)
        return visibleLedges(list.compactMap(frame)).flatMap { l in
            screens.compactMap { s in
                guard l.y > s.minY + 20, l.y + headroom <= s.maxY else { return nil }
                let part = Ledge(id: l.id, y: l.y, minX: max(l.minX, s.minX), maxX: min(l.maxX, s.maxX))
                return part.maxX - part.minX > 20 ? part : nil
            }
        }
    }
}

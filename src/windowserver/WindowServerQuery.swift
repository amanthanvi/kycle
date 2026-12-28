import Cocoa

/// Batch-query the WindowServer for a set of windows and read the requested fields from the
/// returned iterator snapshot (no per-field IPC). Feeds the pure `WsWindowState` decoder. Impure (Mach IPC),
/// so no Specs/Tests triad — verified at runtime. MUST run off the main thread: the query blocks while the
/// WindowServer is busy (measured up to ~27ms during a Space transition vs ~84µs idle for the whole screen).
enum WindowServerQuery {
    /// One batched query → a decoded snapshot per wid. The iterator getters read the local snapshot the
    /// query returned, so the cost is one IPC for the batch, not one per field.
    static func query(_ wids: [CGWindowID]) -> [WsRawWindow] {
        query(wids, includeTitles: true)
    }

    /// For transient reads only. These rows have empty titles and must never feed inventory,
    /// admission or title fallback (#6089).
    static func queryWithoutTitles(_ wids: [CGWindowID]) -> [WsRawWindow] {
        query(wids, includeTitles: false)
    }

    private static func query(_ wids: [CGWindowID], includeTitles: Bool) -> [WsRawWindow] {
        guard !wids.isEmpty else { return [] }
        let options = includeTitles ? SLSWindowQueryOptions.titles : 0
        let result = SLSWindowQueryWindows(CGS_CONNECTION, wids as CFArray, options).takeRetainedValue()
        let iterator = SLSWindowQueryResultCopyWindows(result).takeRetainedValue()
        var out: [WsRawWindow] = []
        var guardrail = WindowQueryGuard(wids)
        out.reserveCapacity(Set(wids).count)
        while guardrail.canReadAnotherRow && SLSWindowIteratorAdvance(iterator) {
            guard guardrail.beginRow() else { break }
            let wid = SLSWindowIteratorGetWindowID(iterator)
            guard guardrail.accepts(wid) else { continue }
            out.append(WsRawWindow(
                wid: wid,
                pid: SLSWindowIteratorGetPID(iterator),
                attributes: SLSWindowIteratorGetAttributes(iterator),
                level: SLSWindowIteratorGetLevel(iterator),
                spaceTypeMask: SLSWindowIteratorGetSpaceTypeMask(iterator),
                title: includeTitles
                    ? (SLSWindowIteratorCopyTitle(iterator)?.takeRetainedValue() as String? ?? "")
                    : "",
                parentWid: SLSWindowIteratorGetParentID(iterator),
                alpha: SLSWindowIteratorGetAlpha(iterator),
                bounds: SLSWindowIteratorGetBounds(iterator),
                tags: SLSWindowIteratorGetTags(iterator)
            ))
        }
        return out
    }
}

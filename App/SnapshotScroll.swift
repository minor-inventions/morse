#if DEBUG
    import AppKit

    extension NSWindow {
        /// For snapshots: scrolls every scroll view in the window to its end, to show what's
        /// below the fold, then waits a moment for it to draw. Debug builds only.
        func snapshotScrollToBottom() async {
            func scrollViews(in view: NSView) -> [NSScrollView] {
                let own = (view as? NSScrollView).map { [$0] } ?? []
                return own + view.subviews.flatMap(scrollViews)
            }
            for scroll in contentView.map(scrollViews) ?? [] {
                guard let document = scroll.documentView else { continue }
                let overflow = max(0, document.bounds.height - scroll.contentView.bounds.height)
                scroll.contentView.scroll(to: NSPoint(x: 0, y: document.isFlipped ? overflow : 0))
                scroll.reflectScrolledClipView(scroll.contentView)
            }
            try? await Task.sleep(for: .milliseconds(300))
        }
    }
#endif

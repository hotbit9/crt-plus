// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

// The system translation popover, for text chosen in a Qt-drawn window.
//
// Apple offers that popover only as a SwiftUI modifier, so a tiny transparent
// NSHostingView is placed over the spot it should point at, inside the window's
// view; its SwiftUI content presents the popover at once, and the hosting view
// removes itself when the popover closes. It never takes a click.
//
// Called from C++ (translationpopover.cpp) through the two C functions below.

import AppKit
import SwiftUI
import Translation

@available(macOS 14.4, *)
private struct TranslationAnchor: View {
    let text: String
    let onClose: @MainActor () -> Void
    @State private var isPresented = false

    var body: some View {
        Color.clear
            .translationPresentation(isPresented: $isPresented, text: text)
            .onAppear { isPresented = true }
            .onChange(of: isPresented) { _, presented in
                if !presented { onClose() }
            }
    }
}

@available(macOS 14.4, *)
private final class TranslationAnchorView: NSHostingView<TranslationAnchor> {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Whether this macOS has the translation popover (14.4 and later).
@_cdecl("crt_translation_popover_available")
public func crtTranslationPopoverAvailable() -> Bool {
    if #available(macOS 14.4, *) { return true }
    return false
}

/// Shows the translation popover for `length` bytes of UTF-8 at `utf8`,
/// pointing at the rect (x, y, width, height) in `nsView`'s coordinates, origin
/// at the top left. `nsView` is an NSView that is in a window. Main thread only.
/// Returns false, showing nothing, when the popover is unavailable, the text is
/// empty or the view has no window.
@_cdecl("crt_show_translation_popover")
@MainActor
public func crtShowTranslationPopover(_ nsView: UnsafeMutableRawPointer?,
                                      _ utf8: UnsafePointer<UInt8>?, _ length: Int,
                                      _ x: Double, _ y: Double,
                                      _ width: Double, _ height: Double) -> Bool {
    guard #available(macOS 14.4, *), let nsView, let utf8, length > 0 else { return false }
    let text = String(decoding: UnsafeBufferPointer(start: utf8, count: length), as: UTF8.self)
    let view = Unmanaged<NSView>.fromOpaque(nsView).takeUnretainedValue()
    guard view.window != nil else { return false }

    var frame = NSRect(x: x, y: y, width: max(width, 1), height: max(height, 1))
    if !view.isFlipped { frame.origin.y = view.bounds.height - frame.maxY }

    let anchor = TranslationAnchorView(rootView: TranslationAnchor(text: text, onClose: {}))
    anchor.sizingOptions = []
    anchor.frame = frame
    // Removed on the next turn: the close is reported while SwiftUI is still
    // updating this very view.
    anchor.rootView = TranslationAnchor(text: text, onClose: { [weak anchor] in
        DispatchQueue.main.async { anchor?.removeFromSuperview() }
    })
    view.addSubview(anchor)
    return true
}

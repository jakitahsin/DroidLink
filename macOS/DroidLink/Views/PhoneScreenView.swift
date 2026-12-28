import AVFoundation
import SwiftUI

/// Shows the phone's picture and turns Mac input into touches and keys.
struct PhoneScreenView: NSViewRepresentable {
    let model: MirroringViewModel
    let pictureSize: CGSize

    func makeNSView(context: Context) -> PhoneScreenNSView { PhoneScreenNSView(model: model) }

    func updateNSView(_ view: PhoneScreenNSView, context: Context) {
        view.pictureSize = pictureSize
    }
}

final class PhoneScreenNSView: NSView {
    private let model: MirroringViewModel
    private var isTouching = false
    private var pinch: (center: CGPoint, distance: CGFloat)?
    private var marked = ""
    private var isShiftDown = false

    var pictureSize = CGSize.zero {
        didSet {
            guard pictureSize != oldValue, pictureSize != .zero else { return }
            isTouching = false
            fitWindow(longestSide: oldValue == .zero ? nil : max(bounds.width, bounds.height))
        }
    }

    init(model: MirroringViewModel) {
        self.model = model
        super.init(frame: .zero)
        layer = CALayer()
        wantsLayer = true
        layer?.addSublayer(model.layer)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("Phone screen")
    }

    required init?(coder: NSCoder) { fatalError("Not used") }

    override var acceptsFirstResponder: Bool { true }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        model.layer.frame = bounds
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(self)
        NotificationCenter.default.removeObserver(self)
        if let window {
            NotificationCenter.default.addObserver(
                self, selector: #selector(liveResizeEnded), name: NSWindow.didEndLiveResizeNotification, object: window)
        }
    }

    // MARK: Window size

    @objc private func liveResizeEnded(_ notification: Notification) {
        fitWindow(longestSide: max(bounds.width, bounds.height))
    }

    /// Gives the window the shape of the phone, so there are no black bars.
    private func fitWindow(longestSide: CGFloat?) {
        guard let window, let screen = window.screen, pictureSize != .zero, bounds.width > 0,
              !window.styleMask.contains(.fullScreen) else { return }
        let extra = CGSize(width: window.frame.width - bounds.width, height: window.frame.height - bounds.height)
        let available = screen.visibleFrame.insetBy(dx: 10, dy: 10)
        let longest = max(pictureSize.width, pictureSize.height)
        let scale = min(
            (longestSide ?? available.height * 0.8) / longest,
            (available.width - extra.width) / pictureSize.width,
            (available.height - extra.height) / pictureSize.height)
        var frame = CGRect(
            x: 0, y: 0,
            width: (pictureSize.width * scale + extra.width).rounded(),
            height: (pictureSize.height * scale + extra.height).rounded())
        frame.origin.x = min(max(window.frame.midX - frame.width / 2, available.minX), available.maxX - frame.width)
        frame.origin.y = min(max(window.frame.maxY - frame.height, available.minY), available.maxY - frame.height)
        window.setFrame(frame, display: true, animate: false)
    }

    // MARK: Positions

    private var pictureFrame: CGRect {
        pictureSize == .zero ? .zero : AVMakeRect(aspectRatio: pictureSize, insideRect: bounds)
    }

    private func location(of event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }

    /// Points outside the picture are moved to its edge, so a drag can leave the window.
    static func phonePoint(for point: CGPoint, picture: CGSize, frame: CGRect) -> PhonePoint {
        let x = (point.x - frame.minX) / frame.width * picture.width
        // AppKit counts from the bottom, Android from the top.
        let y = (frame.maxY - point.y) / frame.height * picture.height
        return PhonePoint(
            x: Int32(min(max(x, 0), picture.width - 1)), y: Int32(min(max(y, 0), picture.height - 1)),
            width: UInt16(picture.width), height: UInt16(picture.height))
    }

    private func phonePoint(for point: CGPoint) -> PhonePoint {
        Self.phonePoint(for: point, picture: pictureSize, frame: pictureFrame)
    }

    // MARK: Mouse and trackpad

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let point = location(of: event)
        guard pictureFrame.contains(point) else { return }
        isTouching = true
        model.send(.touch(.down, .first, phonePoint(for: point)))
    }

    override func mouseDragged(with event: NSEvent) {
        guard isTouching else { return }
        model.send(.touch(.move, .first, phonePoint(for: location(of: event))))
    }

    override func mouseUp(with event: NSEvent) {
        guard isTouching else { return }
        isTouching = false
        model.send(.touch(.up, .first, phonePoint(for: location(of: event))))
    }

    override func rightMouseDown(with event: NSEvent) { model.goBack() }

    override func otherMouseDown(with event: NSEvent) { model.press(.home) }

    override func scrollWheel(with event: NSEvent) {
        let point = location(of: event)
        guard pictureFrame.contains(point) else { return }
        // One Android scroll step moves about 64 points on the phone's screen.
        let step = event.hasPreciseScrollingDeltas ? 64.0 : 1
        let horizontal = -event.scrollingDeltaX / step
        let vertical = event.scrollingDeltaY / step
        guard horizontal != 0 || vertical != 0 else { return }
        model.send(.scroll(phonePoint(for: point), horizontal: horizontal, vertical: vertical))
    }

    override func magnify(with event: NSEvent) {
        switch event.phase {
        case .began:
            let point = location(of: event)
            guard pictureFrame.contains(point), !isTouching else { return }
            pinch = (point, pictureFrame.width * 0.15)
            sendPinch(.down)
        case .changed:
            guard let pinch else { return }
            self.pinch?.distance = max(8, pinch.distance * (1 + event.magnification))
            sendPinch(.move)
        case .ended, .cancelled:
            sendPinch(.up)
            pinch = nil
        default: break
        }
    }

    private func sendPinch(_ action: ControlMessage.Action) {
        guard let pinch else { return }
        for (finger, side) in [(ControlMessage.Finger.first, -1.0), (.second, 1.0)] {
            let point = CGPoint(x: pinch.center.x + side * pinch.distance, y: pinch.center.y + side * pinch.distance)
            model.send(.touch(action, finger, phonePoint(for: point)))
        }
    }

    // MARK: Keyboard

    private static let keys: [UInt16: PhoneKey] = [
        36: .enter, 76: .enter, 48: .tab, 51: .delete, 117: .forwardDelete, 53: .back,
        123: .left, 124: .right, 125: .down, 126: .up,
        115: .moveHome, 119: .moveEnd, 116: .pageUp, 121: .pageDown,
    ]

    private static func modifiers(of event: NSEvent) -> KeyModifiers {
        var result: KeyModifiers = []
        if event.modifierFlags.contains(.shift) { result.insert(.shift) }
        if event.modifierFlags.contains(.option) { result.insert(.alt) }
        if event.modifierFlags.contains(.control) { result.insert(.control) }
        return result
    }

    override func keyDown(with event: NSEvent) {
        // Catches a Shift key that was released while another app was in front.
        setShift(event.modifierFlags.contains(.shift))
        guard !event.modifierFlags.contains(.command) else { return super.keyDown(with: event) }
        // While an input method is composing a word, it needs keys such as Return itself.
        if marked.isEmpty, let key = Self.keys[event.keyCode] {
            model.send(.key(.down, key, repeatCount: event.isARepeat ? 1 : 0, modifiers: Self.modifiers(of: event)))
        } else {
            interpretKeyEvents([event])
        }
    }

    override func keyUp(with event: NSEvent) {
        guard let key = Self.keys[event.keyCode], marked.isEmpty else { return }
        model.send(.key(.up, key, modifiers: Self.modifiers(of: event)))
    }

    /// Android selects text with Shift only when it has seen the Shift key itself go down.
    override func flagsChanged(with event: NSEvent) {
        setShift(event.modifierFlags.contains(.shift))
    }

    override func resignFirstResponder() -> Bool {
        setShift(false)
        return super.resignFirstResponder()
    }

    private func setShift(_ isDown: Bool) {
        guard isDown != isShiftDown else { return }
        isShiftDown = isDown
        model.send(.key(isDown ? .down : .up, .shift, modifiers: isDown ? .shift : []))
    }

    override func doCommand(by selector: Selector) {
        // Other editing commands have no meaning here, and the default would beep.
    }

    // The Edit menu calls these for ⌘C, ⌘X, ⌘V and ⌘A.
    @objc func copy(_ sender: Any?) { model.copy() }
    @objc func cut(_ sender: Any?) { model.copy(cut: true) }
    @objc func paste(_ sender: Any?) { model.paste() }
    override func selectAll(_ sender: Any?) { model.selectAll() }
}

/// Lets input methods work, for example phonetic Bangla.
extension PhoneScreenNSView: @preconcurrency NSTextInputClient {
    func insertText(_ string: Any, replacementRange: NSRange) {
        marked = ""
        model.type(Self.plain(string))
    }

    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        marked = Self.plain(string)
    }

    func unmarkText() {
        let text = marked
        marked = ""
        model.type(text)
    }

    func hasMarkedText() -> Bool { !marked.isEmpty }
    func markedRange() -> NSRange {
        marked.isEmpty ? NSRange(location: NSNotFound, length: 0) : NSRange(location: 0, length: marked.utf16.count)
    }
    func selectedRange() -> NSRange { NSRange(location: marked.utf16.count, length: 0) }
    func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? { nil }
    func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }
    func characterIndex(for point: NSPoint) -> Int { NSNotFound }

    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        // The phone does not report its cursor, so suggestions appear near the bottom.
        let corner = NSRect(x: bounds.midX, y: bounds.minY + 40, width: 1, height: 20)
        return window?.convertToScreen(convert(corner, to: nil)) ?? .zero
    }

    private static func plain(_ string: Any) -> String {
        (string as? NSAttributedString)?.string ?? (string as? String) ?? ""
    }
}

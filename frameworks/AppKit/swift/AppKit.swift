// AppKit's Swift part, linked into the framework with the Objective-C
// objects (as Foundation's is): Swift-only API over the Objective-C
// classes.

@_exported import AppKit
@_exported import Foundation
import CoreGraphics

@_silgen_name("NSApplicationMain")
private func _bitten_NSApplicationMain(_ argc: Int32, _ argv: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> Int32

public func NSApplicationMain(_ argc: Int32, _ argv: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> Int32 {
  return _bitten_NSApplicationMain(argc, argv)
}

extension NSImage {
  public convenience init(imageLiteralResourceName name: String) {
    if let img = NSImage(named: NSImage.Name(name)) {
      self.init(size: img.size)
      for rep in img.representations { addRepresentation(rep) }
      isTemplate = img.isTemplate
    } else {
      self.init(size: NSSize(width: 1, height: 1))
    }
  }
}

// MARK: - drawing helpers

extension CGRect {
  /// Fills the rectangle with the current fill colour.
  public func fill(using operation: NSCompositingOperation = .sourceOver) {
    NSRectFillUsingOperation(self, operation)
  }
  /// Intersects the current clip with the rectangle.
  public func clip() {
    NSRectClip(self)
  }
  public func frame(withWidth width: CGFloat = 1.0, using operation: NSCompositingOperation = .sourceOver) {
    NSFrameRectWithWidth(self, width)
  }
}

extension NSGradient {
  public convenience init?(colorsAndLocations objects: (NSColor, CGFloat)...) {
    self.init(colors: objects.map { $0.0 }, locations: objects.map { NSNumber(value: Double($0.1)) })
  }
}

extension NSSound {
  /// The system alert sound (silent here).
  public static func beep() {
    NSBeep()
  }
}

extension NSMenuItem {
  /// A non-selectable item titling the items after it.
  public static func sectionHeader(title: String) -> NSMenuItem {
    let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
    item.isEnabled = false
    return item
  }
}

// MARK: - resize cursors

public enum NSHorizontalDirection: Int, Sendable {
  case left, right
  public struct Set: OptionSet, Sendable, Hashable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static var left: Set { return Set(rawValue: 1) }
    public static var right: Set { return Set(rawValue: 2) }
    public static var all: Set { return [.left, .right] }
  }
}

public enum NSVerticalDirection: Int, Sendable {
  case up, down
  public struct Set: OptionSet, Sendable, Hashable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static var up: Set { return Set(rawValue: 1) }
    public static var down: Set { return Set(rawValue: 2) }
    public static var all: Set { return [.up, .down] }
  }
}

extension NSCursor {
  public enum FrameResizeDirection: Int, Sendable {
    case inward, outward
    public struct Set: OptionSet, Sendable, Hashable {
      public let rawValue: Int
      public init(rawValue: Int) { self.rawValue = rawValue }
      public static var inward: Set { return Set(rawValue: 1) }
      public static var outward: Set { return Set(rawValue: 2) }
      public static var all: Set { return [.inward, .outward] }
    }
  }
  public static func columnResize(directions: NSHorizontalDirection.Set = .all) -> NSCursor {
    let c: NSCursor = NSCursor.columnResize
    return c
  }
  public static func rowResize(directions: NSVerticalDirection.Set = .all) -> NSCursor {
    let c: NSCursor = NSCursor.rowResize
    return c
  }
  /// Edges resize along their axis; corners get the crosshair.
  public static func frameResize(position: NSCursorFrameResizePosition,
                                 directions: FrameResizeDirection.Set = .all) -> NSCursor {
    let horizontal = position.contains(.left) || position.contains(.right)
    let vertical = position.contains(.top) || position.contains(.bottom)
    if horizontal && vertical { return NSCursor.crosshair }
    return horizontal ? NSCursor.resizeLeftRight : NSCursor.resizeUpDown
  }
}

extension NSCursorFrameResizePosition {
  private static func flip(_ p: NSCursorFrameResizePosition, _ d: NSUserInterfaceLayoutDirection) -> NSCursorFrameResizePosition {
    guard d == .rightToLeft else { return p }
    var r = p
    if p.contains(.left) { r.remove(.left); r.insert(.right) } else if p.contains(.right) { r.remove(.right); r.insert(.left) }
    return r
  }
  public static func topLeading(relativeTo direction: NSUserInterfaceLayoutDirection) -> NSCursorFrameResizePosition {
    return flip([.top, .left], direction)
  }
  public static func topTrailing(relativeTo direction: NSUserInterfaceLayoutDirection) -> NSCursorFrameResizePosition {
    return flip([.top, .right], direction)
  }
  public static func bottomLeading(relativeTo direction: NSUserInterfaceLayoutDirection) -> NSCursorFrameResizePosition {
    return flip([.bottom, .left], direction)
  }
  public static func bottomTrailing(relativeTo direction: NSUserInterfaceLayoutDirection) -> NSCursorFrameResizePosition {
    return flip([.bottom, .right], direction)
  }
}

// MARK: - NSEvent.SpecialKey

extension NSEvent {
  public struct SpecialKey: RawRepresentable, Equatable, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public var unicodeScalar: Unicode.Scalar {
      return Unicode.Scalar(rawValue) ?? Unicode.Scalar(0)
    }

    public static let upArrow = SpecialKey(rawValue: 0xF700)
    public static let downArrow = SpecialKey(rawValue: 0xF701)
    public static let leftArrow = SpecialKey(rawValue: 0xF702)
    public static let rightArrow = SpecialKey(rawValue: 0xF703)
    public static let f1 = SpecialKey(rawValue: 0xF704)
    public static let f2 = SpecialKey(rawValue: 0xF705)
    public static let f3 = SpecialKey(rawValue: 0xF706)
    public static let f4 = SpecialKey(rawValue: 0xF707)
    public static let f5 = SpecialKey(rawValue: 0xF708)
    public static let f6 = SpecialKey(rawValue: 0xF709)
    public static let f7 = SpecialKey(rawValue: 0xF70A)
    public static let f8 = SpecialKey(rawValue: 0xF70B)
    public static let f9 = SpecialKey(rawValue: 0xF70C)
    public static let f10 = SpecialKey(rawValue: 0xF70D)
    public static let f11 = SpecialKey(rawValue: 0xF70E)
    public static let f12 = SpecialKey(rawValue: 0xF70F)
    public static let f13 = SpecialKey(rawValue: 0xF710)
    public static let f14 = SpecialKey(rawValue: 0xF711)
    public static let f15 = SpecialKey(rawValue: 0xF712)
    public static let f16 = SpecialKey(rawValue: 0xF713)
    public static let f17 = SpecialKey(rawValue: 0xF714)
    public static let f18 = SpecialKey(rawValue: 0xF715)
    public static let f19 = SpecialKey(rawValue: 0xF716)
    public static let f20 = SpecialKey(rawValue: 0xF717)
    public static let f21 = SpecialKey(rawValue: 0xF718)
    public static let f22 = SpecialKey(rawValue: 0xF719)
    public static let f23 = SpecialKey(rawValue: 0xF71A)
    public static let f24 = SpecialKey(rawValue: 0xF71B)
    public static let f25 = SpecialKey(rawValue: 0xF71C)
    public static let f26 = SpecialKey(rawValue: 0xF71D)
    public static let f27 = SpecialKey(rawValue: 0xF71E)
    public static let f28 = SpecialKey(rawValue: 0xF71F)
    public static let f29 = SpecialKey(rawValue: 0xF720)
    public static let f30 = SpecialKey(rawValue: 0xF721)
    public static let f31 = SpecialKey(rawValue: 0xF722)
    public static let f32 = SpecialKey(rawValue: 0xF723)
    public static let f33 = SpecialKey(rawValue: 0xF724)
    public static let f34 = SpecialKey(rawValue: 0xF725)
    public static let f35 = SpecialKey(rawValue: 0xF726)
    public static let insert = SpecialKey(rawValue: 0xF727)
    public static let deleteForward = SpecialKey(rawValue: 0xF728)
    public static let home = SpecialKey(rawValue: 0xF729)
    public static let begin = SpecialKey(rawValue: 0xF72A)
    public static let end = SpecialKey(rawValue: 0xF72B)
    public static let pageUp = SpecialKey(rawValue: 0xF72C)
    public static let pageDown = SpecialKey(rawValue: 0xF72D)
    public static let printScreen = SpecialKey(rawValue: 0xF72E)
    public static let scrollLock = SpecialKey(rawValue: 0xF72F)
    public static let pause = SpecialKey(rawValue: 0xF730)
    public static let sysReq = SpecialKey(rawValue: 0xF731)
    public static let `break` = SpecialKey(rawValue: 0xF732)
    public static let reset = SpecialKey(rawValue: 0xF733)
    public static let stop = SpecialKey(rawValue: 0xF734)
    public static let menu = SpecialKey(rawValue: 0xF735)
    public static let user = SpecialKey(rawValue: 0xF736)
    public static let system = SpecialKey(rawValue: 0xF737)
    public static let print = SpecialKey(rawValue: 0xF738)
    public static let clearLine = SpecialKey(rawValue: 0xF739)
    public static let clearDisplay = SpecialKey(rawValue: 0xF73A)
    public static let insertLine = SpecialKey(rawValue: 0xF73B)
    public static let deleteLine = SpecialKey(rawValue: 0xF73C)
    public static let insertCharacter = SpecialKey(rawValue: 0xF73D)
    public static let deleteCharacter = SpecialKey(rawValue: 0xF73E)
    public static let prev = SpecialKey(rawValue: 0xF73F)
    public static let next = SpecialKey(rawValue: 0xF740)
    public static let select = SpecialKey(rawValue: 0xF741)
    public static let execute = SpecialKey(rawValue: 0xF742)
    public static let undo = SpecialKey(rawValue: 0xF743)
    public static let redo = SpecialKey(rawValue: 0xF744)
    public static let find = SpecialKey(rawValue: 0xF745)
    public static let help = SpecialKey(rawValue: 0xF746)
    public static let modeSwitch = SpecialKey(rawValue: 0xF747)
    public static let enter = SpecialKey(rawValue: 0x0003)
    public static let backspace = SpecialKey(rawValue: 0x0008)
    public static let tab = SpecialKey(rawValue: 0x0009)
    public static let newline = SpecialKey(rawValue: 0x000A)
    public static let formFeed = SpecialKey(rawValue: 0x000C)
    public static let carriageReturn = SpecialKey(rawValue: 0x000D)
    public static let backTab = SpecialKey(rawValue: 0x0019)
    public static let delete = SpecialKey(rawValue: 0x007F)
  }

  public var specialKey: SpecialKey? {
    guard let s = self.charactersIgnoringModifiers, s.utf16.count == 1,
          let code = s.utf16.first else { return nil }
    return SpecialKey(rawValue: Int(code))
  }
}

public protocol _AppKitKitNumericRawRepresentable: RawRepresentable, Comparable
  where RawValue: Comparable, RawValue: Numeric {}

extension _AppKitKitNumericRawRepresentable {
  public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
  public static func + (lhs: Self, rhs: RawValue) -> Self { Self(rawValue: lhs.rawValue + rhs)! }
  public static func + (lhs: RawValue, rhs: Self) -> Self { Self(rawValue: lhs + rhs.rawValue)! }
  public static func - (lhs: Self, rhs: RawValue) -> Self { Self(rawValue: lhs.rawValue - rhs)! }
  public static func - (lhs: Self, rhs: Self) -> RawValue { lhs.rawValue - rhs.rawValue }
  public static func += (lhs: inout Self, rhs: RawValue) { lhs = Self(rawValue: lhs.rawValue + rhs)! }
  public static func -= (lhs: inout Self, rhs: RawValue) { lhs = Self(rawValue: lhs.rawValue - rhs)! }
}

extension NSLayoutConstraint.Priority: _AppKitKitNumericRawRepresentable {}

extension NSScreen {
  public var auxiliaryTopLeftArea: CGRect? { nil }
  public var auxiliaryTopRightArea: CGRect? { nil }
}

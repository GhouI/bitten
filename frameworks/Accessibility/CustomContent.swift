// AXCustomContent: more about an element than its label, for whoever asks.
import Foundation

@objc(AXCustomContentImportance) public enum AXCustomContentImportance: UInt, Sendable {
  case `default` = 0
  case high = 1
}

@objc(AXCustomContent) public final class AXCustomContent: NSObject, NSCopying {
  @objc public let attributedLabel: NSAttributedString
  @objc public let attributedValue: NSAttributedString
  @objc public var importance: AXCustomContentImportance = .default
  @objc public var label: String { return attributedLabel.string }
  @objc public var value: String { return attributedValue.string }

  private init(_ label: NSAttributedString, _ value: NSAttributedString) {
    attributedLabel = label
    attributedValue = value
    super.init()
  }
  @objc(initWithLabel:value:) public convenience init(label: String, value: String) {
    self.init(NSAttributedString(string: label), NSAttributedString(string: value))
  }
  @objc(customContentWithLabel:value:) public static func _make(label: String, value: String) -> AXCustomContent {
    return AXCustomContent(label: label, value: value)
  }
  @objc(customContentWithAttributedLabel:attributedValue:)
  public static func _make(attributedLabel: NSAttributedString, attributedValue: NSAttributedString) -> AXCustomContent {
    return AXCustomContent(attributedLabel, attributedValue)
  }
  @objc(copyWithZone:) public func copy(with zone: NSZone? = nil) -> Any {
    let c = AXCustomContent(attributedLabel, attributedValue)
    c.importance = importance
    return c
  }
}

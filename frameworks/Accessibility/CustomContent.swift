// AXCustomContent: more about an element than its label says, for an
// assistive technology to read when asked.
import Foundation

@objc public enum AXCustomContentImportance: UInt, Sendable { case `default` = 0, high = 1 }

@objc(AXCustomContent)
open class AXCustomContent: NSObject, NSCopying, NSSecureCoding {
  @objc public let attributedLabel: NSAttributedString
  @objc public let attributedValue: NSAttributedString
  @objc public var importance: AXCustomContentImportance = .default
  @objc public var label: String { return attributedLabel.string }
  @objc public var value: String { return attributedValue.string }

  @objc(initWithAttributedLabel:attributedValue:)
  public init(attributedLabel label: NSAttributedString, attributedValue value: NSAttributedString) {
    attributedLabel = label
    attributedValue = value
    super.init()
  }
  public convenience init(label: String, value: String) {
    self.init(attributedLabel: NSAttributedString(string: label), attributedValue: NSAttributedString(string: value))
  }
  @objc(customContentWithLabel:value:) class func _content(label: String, value: String) -> AXCustomContent {
    return AXCustomContent(label: label, value: value)
  }
  @objc(customContentWithAttributedLabel:attributedValue:)
  class func _content(attributedLabel: NSAttributedString, attributedValue: NSAttributedString) -> AXCustomContent {
    return AXCustomContent(attributedLabel: attributedLabel, attributedValue: attributedValue)
  }

  @objc(copyWithZone:) open func copy(with zone: NSZone? = nil) -> Any {
    let copy = AXCustomContent(attributedLabel: attributedLabel, attributedValue: attributedValue)
    copy.importance = importance
    return copy
  }
  @objc open class var supportsSecureCoding: Bool { return true }
  @objc(encodeWithCoder:) open func encode(with coder: NSCoder) {
    coder.encode(attributedLabel, forKey: "label")
    coder.encode(attributedValue, forKey: "value")
    coder.encode(Int(importance.rawValue), forKey: "importance")
  }
  @objc(initWithCoder:) public required init?(coder: NSCoder) {
    guard let label = coder.decodeObject(of: NSAttributedString.self, forKey: "label") as? NSAttributedString,
          let value = coder.decodeObject(of: NSAttributedString.self, forKey: "value") as? NSAttributedString else { return nil }
    attributedLabel = label
    attributedValue = value
    importance = AXCustomContentImportance(rawValue: UInt(coder.decodeInteger(forKey: "importance"))) ?? .default
    super.init()
  }
}

// Times and time ranges as NSValue, for dictionaries and arrays.
import AVFoundation
import CoreMedia
import Foundation

extension CMTime: _ObjectiveCBridgeable {
  public func _bridgeToObjectiveC() -> NSValue { return NSValue(cmTime: self) }
  public static func _forceBridgeFromObjectiveC(_ source: NSValue, result: inout CMTime?) { result = source.cmTimeValue }
  @discardableResult
  public static func _conditionallyBridgeFromObjectiveC(_ source: NSValue, result: inout CMTime?) -> Bool {
    guard strcmp(source.objCType, NSValue(cmTime: kCMTimeZero).objCType) == 0 else { return false }
    result = source.cmTimeValue
    return true
  }
  public static func _unconditionallyBridgeFromObjectiveC(_ source: NSValue?) -> CMTime { return source?.cmTimeValue ?? CMTime() }
}
extension CMTimeRange: _ObjectiveCBridgeable {
  public func _bridgeToObjectiveC() -> NSValue { return NSValue(cmTimeRange: self) }
  public static func _forceBridgeFromObjectiveC(_ source: NSValue, result: inout CMTimeRange?) { result = source.cmTimeRangeValue }
  @discardableResult
  public static func _conditionallyBridgeFromObjectiveC(_ source: NSValue, result: inout CMTimeRange?) -> Bool {
    guard strcmp(source.objCType, NSValue(cmTimeRange: kCMTimeRangeZero).objCType) == 0 else { return false }
    result = source.cmTimeRangeValue
    return true
  }
  public static func _unconditionallyBridgeFromObjectiveC(_ source: NSValue?) -> CMTimeRange { return source?.cmTimeRangeValue ?? CMTimeRange() }
}

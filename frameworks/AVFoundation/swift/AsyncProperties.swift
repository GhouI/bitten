// Loading the properties of assets and tracks that may have to be read from
// a file first: try await asset.load(.duration).
@_exported import AVFoundation
import CoreMedia
import Foundation
import _Concurrency

public class AVAnyAsyncProperty: CustomStringConvertible, @unchecked Sendable {
  let key: String
  init(key: String) { self.key = key }
  public var description: String { return key }
}
public class AVPartialAsyncProperty<Root>: AVAnyAsyncProperty, @unchecked Sendable {
  /// The name for loadValuesAsynchronously(forKeys:), which copies of load()
  /// inside programs call.
  public final var backDeployedKey: String { return key }
  public final var keyFromDescription: String { return key }
  public var usableFromInlineKey: String { return key }
}
public class AVAsyncProperty<Root, Value>: AVPartialAsyncProperty<Root>, @unchecked Sendable {
  let read: (Root) -> Value
  init(_ key: String, _ read: @escaping (Root) -> Value) {
    self.read = read
    super.init(key: key)
  }
  public enum Status: CustomStringConvertible {
    case notYetLoaded
    case loading
    case loaded(Value)
    case failed(NSError)
    public var description: String {
      switch self {
      case .notYetLoaded: return "notYetLoaded"
      case .loading: return "loading"
      case .loaded(let value): return "loaded(\(value))"
      case .failed(let error): return "failed(\(error))"
      }
    }
  }
}
extension AVAsyncProperty.Status: Equatable where Value: Equatable {}

extension AVAsynchronousKeyValueLoading {
  public func status<T>(of property: AVAsyncProperty<Self, T>) -> AVAsyncProperty<Self, T>.Status {
    var error: NSError?
    switch statusOfValue(forKey: property.key, error: &error) {
    case .loading: return .loading
    case .loaded: return .loaded(property.read(self))
    case .failed: return .failed(error ?? NSError(domain: AVFoundationErrorDomain, code: AVErrorUnknown))
    case .cancelled: return .failed(NSError(domain: AVFoundationErrorDomain, code: -11878))
    default: return .notYetLoaded
    }
  }
  /// The value of a property that has been loaded.
  public func value<T>(of property: AVAsyncProperty<Self, T>) throws -> T {
    switch status(of: property) {
    case .loaded(let value): return value
    case .failed(let error): throw error
    default: throw NSError(domain: AVFoundationErrorDomain, code: AVErrorUnknown)
    }
  }
  func _load(_ keys: [String], isolation: isolated (any Actor)?) async {
    await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
      loadValuesAsynchronously(forKeys: keys) { done.resume() }
    }
  }
  public func load<T>(_ property: AVAsyncProperty<Self, T>, isolation: isolated (any Actor)? = #isolation) async throws -> T {
    await _load([property.key], isolation: isolation)
    try Task.checkCancellation()
    return try value(of: property)
  }
  public func load<A, B, each C>(_ a: AVAsyncProperty<Self, A>, _ b: AVAsyncProperty<Self, B>, _ c: repeat AVAsyncProperty<Self, each C>,
                                 isolation: isolated (any Actor)? = #isolation) async throws -> (A, B, repeat each C) {
    var keys = [a.key, b.key]
    repeat keys.append((each c).key)
    await _load(keys, isolation: isolation)
    try Task.checkCancellation()
    return (try value(of: a), try value(of: b), repeat try value(of: each c))
  }
}

extension AVPartialAsyncProperty where Root: AVAsset {
  public static var duration: AVAsyncProperty<Root, CMTime> { return .init("duration") { $0.duration } }
  public static var preferredRate: AVAsyncProperty<Root, Float> { return .init("preferredRate") { $0.preferredRate } }
  public static var preferredVolume: AVAsyncProperty<Root, Float> { return .init("preferredVolume") { $0.preferredVolume } }
  public static var preferredTransform: AVAsyncProperty<Root, CGAffineTransform> { return .init("preferredTransform") { $0.preferredTransform } }
  public static var tracks: AVAsyncProperty<Root, [AVAssetTrack]> { return .init("tracks") { $0.tracks } }
  public static var metadata: AVAsyncProperty<Root, [AVMetadataItem]> { return .init("metadata") { $0.metadata as! [AVMetadataItem] } }
  public static var commonMetadata: AVAsyncProperty<Root, [AVMetadataItem]> {
    return .init("commonMetadata") { $0.commonMetadata as! [AVMetadataItem] }
  }
  public static var availableMediaCharacteristicsWithMediaSelectionOptions: AVAsyncProperty<Root, [AVMediaCharacteristic]> {
    return .init("availableMediaCharacteristicsWithMediaSelectionOptions") { $0.availableMediaCharacteristicsWithMediaSelectionOptions }
  }
  public static var isPlayable: AVAsyncProperty<Root, Bool> { return .init("playable") { $0.isPlayable } }
  public static var isExportable: AVAsyncProperty<Root, Bool> { return .init("exportable") { $0.isExportable } }
  public static var isReadable: AVAsyncProperty<Root, Bool> { return .init("readable") { $0.isReadable } }
  public static var isComposable: AVAsyncProperty<Root, Bool> { return .init("composable") { $0.isComposable } }
  public static var hasProtectedContent: AVAsyncProperty<Root, Bool> { return .init("hasProtectedContent") { $0.hasProtectedContent } }
  public static var providesPreciseDurationAndTiming: AVAsyncProperty<Root, Bool> {
    return .init("providesPreciseDurationAndTiming") { $0.providesPreciseDurationAndTiming }
  }
}
extension AVPartialAsyncProperty where Root: AVURLAsset {
  @_disfavoredOverload
  public static var tracks: AVAsyncProperty<Root, [AVAssetTrack]> { return .init("tracks") { $0.tracks } }
}
extension AVPartialAsyncProperty where Root: AVAssetTrack {
  public static var formatDescriptions: AVAsyncProperty<Root, [CMFormatDescription]> {
    return .init("formatDescriptions") { $0.formatDescriptions as! [CMFormatDescription] }
  }
  public static var isPlayable: AVAsyncProperty<Root, Bool> { return .init("playable") { $0.isPlayable } }
  public static var isDecodable: AVAsyncProperty<Root, Bool> { return .init("decodable") { $0.isDecodable } }
  public static var isEnabled: AVAsyncProperty<Root, Bool> { return .init("enabled") { $0.isEnabled } }
  public static var isSelfContained: AVAsyncProperty<Root, Bool> { return .init("selfContained") { $0.isSelfContained } }
  public static var totalSampleDataLength: AVAsyncProperty<Root, Int64> { return .init("totalSampleDataLength") { $0.totalSampleDataLength } }
  public static var timeRange: AVAsyncProperty<Root, CMTimeRange> { return .init("timeRange") { $0.timeRange } }
  public static var naturalTimeScale: AVAsyncProperty<Root, CMTimeScale> { return .init("naturalTimeScale") { $0.naturalTimeScale } }
  public static var estimatedDataRate: AVAsyncProperty<Root, Float> { return .init("estimatedDataRate") { $0.estimatedDataRate } }
  public static var preferredVolume: AVAsyncProperty<Root, Float> { return .init("preferredVolume") { $0.preferredVolume } }
  public static var nominalFrameRate: AVAsyncProperty<Root, Float> { return .init("nominalFrameRate") { $0.nominalFrameRate } }
  public static var naturalSize: AVAsyncProperty<Root, CGSize> { return .init("naturalSize") { $0.naturalSize } }
  public static var preferredTransform: AVAsyncProperty<Root, CGAffineTransform> { return .init("preferredTransform") { $0.preferredTransform } }
  public static var languageCode: AVAsyncProperty<Root, String?> { return .init("languageCode") { $0.languageCode } }
  public static var extendedLanguageTag: AVAsyncProperty<Root, String?> { return .init("extendedLanguageTag") { $0.extendedLanguageTag } }
  public static var commonMetadata: AVAsyncProperty<Root, [AVMetadataItem]> { return .init("commonMetadata") { $0.commonMetadata } }
  public static var metadata: AVAsyncProperty<Root, [AVMetadataItem]> { return .init("metadata") { $0.metadata } }
}

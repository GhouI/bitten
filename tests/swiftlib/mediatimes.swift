// Swift's side of CoreMedia and AVFoundation: times as numbers, and loading
// an asset's properties.
import AVFoundation
import CoreMedia
import Foundation

func times() -> Int {
  var bad = 0
  let half = CMTime(value: 1, timescale: 2), same = CMTime(value: 300, timescale: 600), one = CMTime(seconds: 1, preferredTimescale: 600)
  if half.seconds != 0.5 || half != same || half.hashValue != same.hashValue || !(half < one) || max(half, one) != one { bad |= 1 }
  if half + same != one || one - half != half || !half.isNumeric || !half.isValid { bad |= 2 }
  if CMTime().isValid || !kCMTimeIndefinite.isIndefinite || kCMTimeIndefinite.isNumeric || !CMTIME_IS_POSITIVEINFINITY(kCMTimePositiveInfinity) { bad |= 4 }
  if CMTime(value: 1, timescale: 3).convertScale(10, method: kCMTimeRoundingMethod_RoundAwayFromZero).value != 4 { bad |= 8 }
  if CMTime(value: -4, timescale: 8).hashValue != CMTime(value: -1, timescale: 2).hashValue { bad |= 0x10 }
  let r = CMTimeRange(start: half, end: one)
  if r.end != one || r.duration != half || !r.containsTime(half) || r.containsTime(one) || r.isEmpty { bad |= 0x20 }
  if r.union(CMTimeRange(start: CMTime(value: 0, timescale: 1), end: half)).duration != one { bad |= 0x40 }
  if !r.intersection(CMTimeRange(start: one, end: one)).isEmpty || Set([r, r]).count != 1 { bad |= 0x80 }
  let boxed = [half, one] as NSArray
  if (boxed as? [CMTime]) != [half, one] || (r as Any as AnyObject as? CMTimeRange) != r || (NSNumber(value: 1) as Any as? CMTime) != nil { bad |= 0x100 }
  return bad
}

/// Half a second of silence.
func wave() throws -> URL {
  func le<T: FixedWidthInteger>(_ v: T) -> Data { 
    var x = v.littleEndian
    return withUnsafeBytes(of: &x) { Data($0) }
   }
  var d = Data("RIFF".utf8) + le(UInt32(36 + 8000))
  d += Data("WAVEfmt ".utf8) + le(UInt32(16)) + le(UInt16(1)) + le(UInt16(1))
  d += le(UInt32(8000)) + le(UInt32(16000)) + le(UInt16(2)) + le(UInt16(16))
  d += Data("data".utf8) + le(UInt32(8000)) + Data(count: 8000)
  let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("bitten-\(UUID().uuidString).wav")
  try d.write(to: url)
  return url
}
func loading() async -> Int {
  var bad = 0
  do {
    let url = try wave()
    defer { try? FileManager.default.removeItem(at: url) }
    let asset = AVURLAsset(url: url, options: nil)
    if case .notYetLoaded = asset.status(of: .duration) {} else { bad |= 1 }
    let d = try await asset.load(.duration)
    if d.seconds != 0.5 || asset.status(of: .duration) != .loaded(d) { bad |= 2 }
    if try asset.value(of: .duration) != d { bad |= 4 }
    let (playable, tracks, options) = try await asset.load(.isPlayable, .tracks, .availableMediaCharacteristicsWithMediaSelectionOptions)
    if !playable || tracks.count != 1 || !options.isEmpty { bad |= 8 }
    let formats = try await tracks[0].load(.formatDescriptions)
    if formats.first?.mediaType != .audio || formats.first?.mediaSubType != .linearPCM || formats.first?.audioStreamBasicDescription?.mSampleRate != 8000 { bad |= 0x10 }
    let sounds = await withCheckedContinuation { (c: CheckedContinuation<Int, Never>) in
      asset.loadTracks(withMediaType: .audio) { found, _ in c.resume(returning: found?.count ?? -1) }
    }
    if sounds != 1 { bad |= 0x20 }
  } catch {
    print(error)
    bad |= 0x40
  }
  do {
    _ = try await AVURLAsset(url: URL(fileURLWithPath: "/no/such.wav"), options: nil).load(.duration)
    bad |= 0x80
  } catch {}
  return bad
}

@_silgen_name("swl_mediatimes") public func mediatimes(_ done: @escaping @convention(c) (Int) -> Void) {
  Task { done(times() | (await loading()) << 16) }
  RunLoop.main.run()
}

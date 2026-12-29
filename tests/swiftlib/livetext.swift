// VisionKit without a recogniser: it says so, throws when used all the same,
// and its overlay leaves the mouse alone. AXCustomContent as a value.
import Accessibility
import AppKit
import ImageIO
import VisionKit

final class Watcher: ImageAnalysisOverlayViewDelegate {}

@_silgen_name("swl_livetext") public func liveText(_ done: @escaping @convention(c) (Int) -> Void) {
  Task { @MainActor in
    var bad = 0
    if ImageAnalyzer.isSupported || !ImageAnalyzer.supportedTextRecognitionLanguages.isEmpty { bad |= 1 }
    let configuration = ImageAnalyzer.Configuration([.text, .machineReadableCode])
    if !configuration.analysisTypes.contains(.text) || configuration.analysisTypes.contains(.visualLookUp) { bad |= 2 }
    do {
      _ = try await ImageAnalyzer().analyze(NSImage(size: NSMakeSize(4, 4)), orientation: .up, configuration: configuration)
      bad |= 4
    } catch { if error.localizedDescription.isEmpty { bad |= 8 } }
    let overlay = ImageAnalysisOverlayView(frame: NSMakeRect(0, 0, 10, 10)), watcher = Watcher()
    overlay.delegate = watcher
    overlay.preferredInteractionTypes = .automatic
    if overlay.hitTest(NSMakePoint(5, 5)) != nil || overlay.hasActiveTextSelection || overlay.analysis != nil { bad |= 16 }
    if watcher.contentsRect(for: overlay).width != 1 || watcher.contentView(for: overlay) != nil { bad |= 32 }

    let content = AXCustomContent(label: "Size", value: "2 MB")
    content.importance = .high
    let copy = content.copy() as! AXCustomContent
    if copy.label != "Size" || copy.value != "2 MB" || copy.importance != .high { bad |= 64 }
    let data = try? NSKeyedArchiver.archivedData(withRootObject: content, requiringSecureCoding: true)
    let back = data.flatMap { try? NSKeyedUnarchiver.unarchivedObject(ofClass: AXCustomContent.self, from: $0) }
    if back?.value != "2 MB" || back?.importance != .high { bad |= 128 }
    done(bad)
  }
}

// VisionKit where images cannot be analysed: it says so beforehand, throws
// when asked anyway, and its overlay has nothing selected.
import AppKit
import ImageIO
import VisionKit

final class Watcher: ImageAnalysisOverlayViewDelegate {
  func contentsRect(for overlayView: ImageAnalysisOverlayView) -> CGRect { return CGRect(x: 0, y: 0, width: 2, height: 2) }
}

@_silgen_name("vk_overlay") public func overlay() -> Int32 {
  let watcher = Watcher()
  let v = ImageAnalysisOverlayView(frame: NSRect(x: 0, y: 0, width: 10, height: 10))
  v.delegate = watcher
  v.preferredInteractionTypes = .automatic
  v.supplementaryInterfaceContentInsets = NSEdgeInsets(top: 1, left: 0, bottom: 0, right: 0)
  guard v.delegate === watcher, v.preferredInteractionTypes == .automatic, !v.hasActiveTextSelection, v.analysis == nil else { return 1 }
  let d: ImageAnalysisOverlayViewDelegate = watcher
  guard d.contentsRect(for: v).width == 2, d.contentView(for: v) == nil else { return 2 }
  return ImageAnalyzer.isSupported ? 3 : 0
}

nonisolated(unsafe) var thrown: Int32 = -1
@_silgen_name("vk_analyze") public func analyze() {
  Task.detached {
    do {
      _ = try await ImageAnalyzer().analyze(NSImage(size: NSSize(width: 4, height: 4)), orientation: .up, configuration: .init([.text]))
      thrown = 0
    } catch { thrown = 1 }
  }
}
@_silgen_name("vk_thrown") public func result() -> Int32 { return thrown }

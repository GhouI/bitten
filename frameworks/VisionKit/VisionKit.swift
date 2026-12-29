// VisionKit on a Mac without Live Text: images cannot be analysed, which
// isSupported says beforehand and analyze says by throwing. The overlay is a
// view that keeps what it is told and has nothing to select.
import AppKit
import Foundation
import ImageIO

public final class ImageAnalyzer {
  public struct AnalysisTypes: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static var text: AnalysisTypes { return AnalysisTypes(rawValue: 1) }
    public static var machineReadableCode: AnalysisTypes { return AnalysisTypes(rawValue: 2) }
    public static var visualLookUp: AnalysisTypes { return AnalysisTypes(rawValue: 4) }
  }
  public struct Configuration: Sendable {
    public let analysisTypes: AnalysisTypes
    public var locales: [String] = []
    public init(_ types: AnalysisTypes) { analysisTypes = types }
  }
  public static var isSupported: Bool { return false }
  public static var supportedTextRecognitionLanguages: [String] { return [] }
  public init() {}

  private func unavailable() -> Error {
    return NSError(domain: "com.apple.VisionKit", code: 1,
                   userInfo: [NSLocalizedDescriptionKey: "Image analysis is not supported on this device."])
  }
  public func analyze(_ image: NSImage, orientation: CGImagePropertyOrientation, configuration: Configuration) async throws -> ImageAnalysis {
    throw unavailable()
  }
}

public final class ImageAnalysis {
  public let transcript: String
  internal init(transcript: String) { self.transcript = transcript }
  public func hasResults(for types: ImageAnalyzer.AnalysisTypes) -> Bool { return types.contains(.text) && !transcript.isEmpty }
}

open class ImageAnalysisOverlayView: NSView {
  public struct InteractionTypes: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static var automatic: InteractionTypes { return InteractionTypes(rawValue: 1) }
    public static var textSelection: InteractionTypes { return InteractionTypes(rawValue: 2) }
    public static var dataDetectors: InteractionTypes { return InteractionTypes(rawValue: 4) }
    public static var imageSubject: InteractionTypes { return InteractionTypes(rawValue: 8) }
    public static var visualLookUp: InteractionTypes { return InteractionTypes(rawValue: 16) }
    public static var automaticTextOnly: InteractionTypes { return InteractionTypes(rawValue: 32) }
  }
  public final var analysis: ImageAnalysis?
  public final weak var delegate: ImageAnalysisOverlayViewDelegate?
  public final var preferredInteractionTypes: InteractionTypes = []
  public final var supplementaryInterfaceContentInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
  public final var isSupplementaryInterfaceHidden = false
  public final var selectableItemsHighlighted = false
  public final weak var trackingImageView: NSImageView?
  public final var activeInteractionTypes: InteractionTypes { return [] }
  public final var hasActiveTextSelection: Bool { return false }
  public final var selectedText: String { return "" }
  public final var text: String { return analysis?.transcript ?? "" }
  public final func resetSelection() {}
  public final func beginSubjectAnalysisIfNecessary() {}

  public override init(frame: NSRect) { super.init(frame: frame) }
  public convenience init(_ delegate: ImageAnalysisOverlayViewDelegate) {
    self.init(frame: .zero)
    self.delegate = delegate
  }
}

public protocol ImageAnalysisOverlayViewDelegate: AnyObject {
  func overlayView(_ overlayView: ImageAnalysisOverlayView, shouldBeginAt point: CGPoint,
                   forAnalysisType analysisType: ImageAnalysisOverlayView.InteractionTypes) -> Bool
  func contentsRect(for overlayView: ImageAnalysisOverlayView) -> CGRect
  func contentView(for overlayView: ImageAnalysisOverlayView) -> NSView?
  func overlayView(_ overlayView: ImageAnalysisOverlayView, liveTextButtonDidChangeToVisible visible: Bool)
  func overlayView(_ overlayView: ImageAnalysisOverlayView, highlightSelectedItemsDidChange highlightSelectedItems: Bool)
  func textSelectionDidChange(_ overlayView: ImageAnalysisOverlayView)
  func overlayView(_ overlayView: ImageAnalysisOverlayView, updatedMenuFor menu: NSMenu, for event: NSEvent, at point: CGPoint) -> NSMenu
  func overlayView(_ overlayView: ImageAnalysisOverlayView, shouldShowMenuForEvent event: NSEvent, atPoint point: CGPoint) -> Bool
  func overlayView(_ overlayView: ImageAnalysisOverlayView, shouldHandleKeyDownEvent event: NSEvent) -> Bool
  func overlayView(_ overlayView: ImageAnalysisOverlayView, willOpen menu: NSMenu)
  func overlayView(_ overlayView: ImageAnalysisOverlayView, didClose menu: NSMenu)
  func overlayView(_ overlayView: ImageAnalysisOverlayView, needsUpdate menu: NSMenu)
  func overlayView(_ overlayView: ImageAnalysisOverlayView, menu: NSMenu, willHighlight item: NSMenuItem?)
}
extension ImageAnalysisOverlayViewDelegate {
  public func overlayView(_ overlayView: ImageAnalysisOverlayView, shouldBeginAt point: CGPoint,
                          forAnalysisType analysisType: ImageAnalysisOverlayView.InteractionTypes) -> Bool { return true }
  public func contentsRect(for overlayView: ImageAnalysisOverlayView) -> CGRect { return CGRect(x: 0, y: 0, width: 1, height: 1) }
  public func contentView(for overlayView: ImageAnalysisOverlayView) -> NSView? { return nil }
  public func overlayView(_ overlayView: ImageAnalysisOverlayView, liveTextButtonDidChangeToVisible visible: Bool) {}
  public func overlayView(_ overlayView: ImageAnalysisOverlayView, highlightSelectedItemsDidChange highlightSelectedItems: Bool) {}
  public func textSelectionDidChange(_ overlayView: ImageAnalysisOverlayView) {}
  public func overlayView(_ overlayView: ImageAnalysisOverlayView, updatedMenuFor menu: NSMenu, for event: NSEvent, at point: CGPoint)
    -> NSMenu { return menu }
  public func overlayView(_ overlayView: ImageAnalysisOverlayView, shouldShowMenuForEvent event: NSEvent, atPoint point: CGPoint) -> Bool {
    return true
  }
  public func overlayView(_ overlayView: ImageAnalysisOverlayView, shouldHandleKeyDownEvent event: NSEvent) -> Bool { return true }
  public func overlayView(_ overlayView: ImageAnalysisOverlayView, willOpen menu: NSMenu) {}
  public func overlayView(_ overlayView: ImageAnalysisOverlayView, didClose menu: NSMenu) {}
  public func overlayView(_ overlayView: ImageAnalysisOverlayView, needsUpdate menu: NSMenu) {}
  public func overlayView(_ overlayView: ImageAnalysisOverlayView, menu: NSMenu, willHighlight item: NSMenuItem?) {}
}

// VisionKit's Live Text, without a recogniser: an image analyzer says that it
// is not supported, as on Macs too old for it, and analyzing anything throws.
// The overlay a program puts over its picture is there, and finds nothing.
import AppKit
import ImageIO

public final class ImageAnalyzer {
  public struct AnalysisTypes: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static var text: AnalysisTypes { return AnalysisTypes(rawValue: 1) }
    public static var machineReadableCode: AnalysisTypes { return AnalysisTypes(rawValue: 2) }
    public static var visualLookUp: AnalysisTypes { return AnalysisTypes(rawValue: 16) }
  }
  public struct Configuration: Sendable {
    public let analysisTypes: AnalysisTypes
    public var locales: [String] = []
    public init(_ types: AnalysisTypes) { analysisTypes = types }
  }
  /// What analyzing fails with here.
  struct Unsupported: LocalizedError {
    var errorDescription: String? { return "Image analysis is not supported on this computer." }
  }

  public init() {}
  public class var isSupported: Bool { return false }
  public class var supportedTextRecognitionLanguages: [String] { return [] }
  public func analyze(_ image: NSImage, orientation: CGImagePropertyOrientation, configuration: Configuration) async throws -> ImageAnalysis {
    throw Unsupported()
  }
  public func analyze(_ image: CGImage, orientation: CGImagePropertyOrientation, configuration: Configuration) async throws -> ImageAnalysis {
    throw Unsupported()
  }
  public func analyze(imageAt url: URL, orientation: CGImagePropertyOrientation, configuration: Configuration) async throws -> ImageAnalysis {
    throw Unsupported()
  }
}

/// What an analyzer finds; none is ever made here.
public final class ImageAnalysis {
  init() {}
  public func hasResults(for analysisTypes: ImageAnalyzer.AnalysisTypes) -> Bool { return false }
  public var transcript: String { return "" }
}

public final class ImageAnalysisOverlayView: NSView {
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
  public weak var delegate: (any ImageAnalysisOverlayViewDelegate)?
  public var analysis: ImageAnalysis?
  public var preferredInteractionTypes: InteractionTypes = []
  /// Those that the analysis has something for.
  public var activeInteractionTypes: InteractionTypes { return [] }
  public var supplementaryInterfaceContentInsets = NSEdgeInsets()
  public var isSupplementaryInterfaceHidden = false
  public var selectableItemsHighlighted = false
  public weak var trackingImageView: NSImageView?
  public var hasActiveTextSelection: Bool { return false }
  public var selectedText: String { return "" }
  public var text: String { return "" }
  public func resetSelection() {}
  public func beginSubjectAnalysisIfNecessary() {}
  public convenience init(_ delegate: any ImageAnalysisOverlayViewDelegate) {
    self.init(frame: .zero)
    self.delegate = delegate
  }
  /// With nothing to select, the mouse is for the view below.
  public override func hitTest(_ point: NSPoint) -> NSView? { return nil }
}

public protocol ImageAnalysisOverlayViewDelegate: AnyObject {
  func overlayView(_ overlayView: ImageAnalysisOverlayView, shouldBeginAt point: CGPoint,
                   forAnalysisType analysisType: ImageAnalysisOverlayView.InteractionTypes) -> Bool
  func contentsRect(for overlayView: ImageAnalysisOverlayView) -> CGRect
  func contentView(for overlayView: ImageAnalysisOverlayView) -> NSView?
  func overlayView(_ overlayView: ImageAnalysisOverlayView, liveTextButtonDidChangeToVisible visible: Bool)
  func overlayView(_ overlayView: ImageAnalysisOverlayView, highlightSelectedItemsDidChange highlightSelectedItems: Bool)
  func textSelectionDidChange(_ overlayView: ImageAnalysisOverlayView)
  func overlayView(_ overlayView: ImageAnalysisOverlayView, shouldHandleKeyDownEvent event: NSEvent) -> Bool
  func overlayView(_ overlayView: ImageAnalysisOverlayView, shouldShowMenuForEvent event: NSEvent, atPoint point: CGPoint) -> Bool
  func overlayView(_ overlayView: ImageAnalysisOverlayView, updatedMenuFor menu: NSMenu, for event: NSEvent, at point: CGPoint) -> NSMenu
  func overlayView(_ overlayView: ImageAnalysisOverlayView, needsUpdate menu: NSMenu)
  func overlayView(_ overlayView: ImageAnalysisOverlayView, willOpen menu: NSMenu)
  func overlayView(_ overlayView: ImageAnalysisOverlayView, didClose menu: NSMenu)
  func overlayView(_ overlayView: ImageAnalysisOverlayView, menu: NSMenu, willHighlight item: NSMenuItem?)
}
extension ImageAnalysisOverlayViewDelegate {
  public func overlayView(_ overlayView: ImageAnalysisOverlayView, shouldBeginAt point: CGPoint,
                          forAnalysisType analysisType: ImageAnalysisOverlayView.InteractionTypes) -> Bool { return true }
  /// The whole view, in its unit coordinates.
  public func contentsRect(for overlayView: ImageAnalysisOverlayView) -> CGRect { return CGRect(x: 0, y: 0, width: 1, height: 1) }
  public func contentView(for overlayView: ImageAnalysisOverlayView) -> NSView? { return nil }
  public func overlayView(_ overlayView: ImageAnalysisOverlayView, liveTextButtonDidChangeToVisible visible: Bool) {}
  public func overlayView(_ overlayView: ImageAnalysisOverlayView, highlightSelectedItemsDidChange highlightSelectedItems: Bool) {}
  public func textSelectionDidChange(_ overlayView: ImageAnalysisOverlayView) {}
  public func overlayView(_ overlayView: ImageAnalysisOverlayView, shouldHandleKeyDownEvent event: NSEvent) -> Bool { return true }
  public func overlayView(_ overlayView: ImageAnalysisOverlayView, shouldShowMenuForEvent event: NSEvent, atPoint point: CGPoint) -> Bool { return true }
  public func overlayView(_ overlayView: ImageAnalysisOverlayView, updatedMenuFor menu: NSMenu, for event: NSEvent, at point: CGPoint) -> NSMenu { return menu }
  public func overlayView(_ overlayView: ImageAnalysisOverlayView, needsUpdate menu: NSMenu) {}
  public func overlayView(_ overlayView: ImageAnalysisOverlayView, willOpen menu: NSMenu) {}
  public func overlayView(_ overlayView: ImageAnalysisOverlayView, didClose menu: NSMenu) {}
  public func overlayView(_ overlayView: ImageAnalysisOverlayView, menu: NSMenu, willHighlight item: NSMenuItem?) {}
}

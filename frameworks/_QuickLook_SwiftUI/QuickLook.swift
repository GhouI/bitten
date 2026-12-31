// Quick Look for SwiftUI's views: the preview panel, open while a binding has
// a URL. Closing the panel empties the binding.
import AppKit
import Foundation
import QuickLookUI
import SwiftUI

@MainActor private final class PreviewSource: NSObject, @preconcurrency QLPreviewPanelDataSource, @preconcurrency QLPreviewPanelDelegate {
  var urls: [URL] = []
  var moved: (Int) -> Void = { _ in }
  var closed: () -> Void = {}
  private var watching: NSKeyValueObservation?

  func numberOfPreviewItems(in panel: QLPreviewPanel) -> Int { return urls.count }
  func previewPanel(_ panel: QLPreviewPanel, previewItemAt index: Int) -> QLPreviewItem? {
    return urls.indices.contains(index) ? urls[index] as NSURL : nil
  }
  func windowWillClose(_ notification: Notification) {
    watching = nil
    closed()
  }

  func show(_ index: Int?, of urls: [URL]) {
    self.urls = urls
    guard let index = index else {
      guard QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared(), panel.dataSource === self else { return }
      panel.dataSource = nil
      panel.delegate = nil
      watching = nil
      panel.close()
      return
    }
    guard let panel = QLPreviewPanel.shared() else { return }
    let isMine = panel.isVisible && panel.dataSource === self
    if !isMine {
      panel.makeKeyAndOrderFront(nil)
      panel.dataSource = self
      panel.delegate = self
    }
    if !isMine || panel.currentPreviewItemIndex != index || panel.currentPreviewItem?.previewItemURL != urls[index] {
      panel.currentPreviewItemIndex = index
    }
    watching = panel.observe(\.currentPreviewItemIndex) { [weak self] panel, _ in
      MainActor.assumeIsolated { self?.moved(panel.currentPreviewItemIndex) }
    }
  }
}

private struct PreviewModifier<Items: RandomAccessCollection>: ViewModifier where Items.Element == URL {
  @Binding var selection: URL?
  let items: Items
  @State private var source: PreviewSource

  @MainActor init(selection: Binding<URL?>, items: Items) {
    _selection = selection
    self.items = items
    _source = State(wrappedValue: PreviewSource())
  }

  func body(content: Content) -> some View {
    content.onChange(of: selection, initial: true) { _, url in
      let urls = Array(items)
      source.closed = { selection = nil }
      source.moved = { if urls.indices.contains($0), selection != urls[$0] { selection = urls[$0] } }
      // One that is not among the items is shown by itself.
      if let url = url, !urls.contains(url) { source.show(0, of: [url]) } else { source.show(url.flatMap { urls.firstIndex(of: $0) }, of: urls) }
    }
  }
}

extension View {
  public func quickLookPreview(_ item: Binding<URL?>) -> some View {
    return modifier(PreviewModifier(selection: item, items: item.wrappedValue.map { [$0] } ?? []))
  }
  public func quickLookPreview<Items: RandomAccessCollection>(_ selection: Binding<Items.Element?>, in items: Items) -> some View
  where Items.Element == URL {
    return modifier(PreviewModifier(selection: selection, items: items))
  }
}

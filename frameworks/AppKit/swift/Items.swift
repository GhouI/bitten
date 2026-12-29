// Items by section, symbols that change, and the puff of smoke.

import CoreGraphics
import Symbols

extension IndexPath {
  /// An item of a collection view.
  public init(item: Int, section: Int) { self.init(indexes: [section, item]) }
  public var item: Int {
    get {
      precondition(count == 2, "Invalid index path for use with UITableView or NSCollectionView")
      return self[1]
    }
    set {
      precondition(count == 2, "Invalid index path for use with UITableView or NSCollectionView")
      self[1] = newValue
    }
  }
  public var section: Int {
    get {
      precondition(count == 2, "Invalid index path for use with UITableView or NSCollectionView")
      return self[0]
    }
    set {
      precondition(count == 2, "Invalid index path for use with UITableView or NSCollectionView")
      self[0] = newValue
    }
  }
}

extension NSImageView {
  /// Shows the image at once: symbols do not move here, as in SwiftUI.
  public func setSymbolImage<T>(_ image: NSImage, contentTransition: T, options: SymbolEffectOptions = .default)
  where T: ContentTransitionSymbolEffect, T: SymbolEffect {
    self.image = image
  }
}

private final class _EffectEnd: NSObject {
  let then: () -> Void
  init(_ then: @escaping () -> Void) { self.then = then }
  @objc func ended(_ context: UnsafeMutableRawPointer?) { then() }
}

extension NSAnimationEffect {
  public func show(centeredAt centerLocation: NSPoint, size: NSSize, completionHandler: @escaping () -> Void = {}) {
    NSShowAnimationEffect(self, centerLocation, size, _EffectEnd(completionHandler), #selector(_EffectEnd.ended(_:)), nil)
  }
}

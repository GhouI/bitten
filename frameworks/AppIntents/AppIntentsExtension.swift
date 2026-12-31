// An app extension that offers App Intents.

import ExtensionFoundation
import Foundation

public protocol AppIntentsExtension: AppExtension {}
extension AppIntentsExtension {
  public var configuration: some AppExtensionConfiguration { return ConnectionHandler { _ in false } }
}

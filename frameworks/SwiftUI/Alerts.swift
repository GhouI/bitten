// Alerts described as values, alerts and dialogs about an item or an error,
// popovers about an item, PresentationMode, and the panels that open, save
// and move files.

import AppKit
import CoreGraphics
import Dispatch
import Foundation
import UniformTypeIdentifiers

public struct Alert {
  public struct Button {
    let label: Text
    let action: (() -> Void)?
    let role: ButtonRole?
    public static func `default`(_ label: Text, action: (() -> Void)? = {}) -> Button { return Button(label: label, action: action, role: nil) }
    public static func cancel(_ label: Text, action: (() -> Void)? = {}) -> Button { return Button(label: label, action: action, role: .cancel) }
    public static func cancel(_ action: (() -> Void)? = {}) -> Button { return Button(label: Text("Cancel"), action: action, role: .cancel) }
    public static func destructive(_ label: Text, action: (() -> Void)? = {}) -> Button {
      return Button(label: label, action: action, role: .destructive)
    }
  }
  let title: Text
  let message: Text?
  let buttons: [Button]
  public init(title: Text, message: Text? = nil, dismissButton: Button? = nil) {
    self.title = title
    self.message = message
    buttons = [dismissButton ?? .default(Text("OK"))]
  }
  public init(title: Text, message: Text? = nil, primaryButton: Button, secondaryButton: Button) {
    self.title = title
    self.message = message
    buttons = [primaryButton, secondaryButton]
  }
  public static func sideBySideButtons(title: Text, message: Text? = nil, primaryButton: Button, secondaryButton: Button) -> Alert {
    return Alert(title: title, message: message, primaryButton: primaryButton, secondaryButton: secondaryButton)
  }
}

/// An alert's message over its buttons.
private struct _AlertContent: View {
  let alert: Alert
  var body: some View {
    VStack(spacing: 10) {
      if let m = alert.message { m }
      HStack(spacing: 8) {
        ForEach(alert.buttons.indices, id: \.self) { i in
          let b = alert.buttons[i]
          SwiftUI.Button(role: b.role, action: { b.action?() }) { b.label }
        }
      }
    }
  }
}

extension Binding {
  /// Whether the optional has a value; setting false clears it.
  fileprivate func _isPresent<W>() -> Binding<Bool> where Value == W? {
    return Binding<Bool>(get: { self.wrappedValue != nil }, set: { if !$0 { self.wrappedValue = nil } })
  }
}

extension View {
  fileprivate func _dialog<C: View>(_ title: String?, _ isPresented: Binding<Bool>, _ style: _PresentationModifier<C>.Style = .alert,
                                         @ViewBuilder _ content: @escaping () -> C) -> some View {
    return modifier(_PresentationModifier(isPresented: isPresented, title: title, presented: content, onDismiss: nil, style: style))
  }

  public func alert(isPresented: Binding<Bool>, content: () -> Alert) -> some View {
    let alert = isPresented.wrappedValue ? content() : nil
    return _dialog(alert?.title._string, isPresented) { if let a = alert { _AlertContent(alert: a) } }
  }
  public func alert<Item: Identifiable>(item: Binding<Item?>, content: (Item) -> Alert) -> some View {
    let alert = item.wrappedValue.map { content($0) }
    return _dialog(alert?.title._string, item._isPresent()) { if let a = alert { _AlertContent(alert: a) } }
  }

  public func alert<A: View>(_ title: Text, isPresented: Binding<Bool>, @ViewBuilder actions: () -> A) -> some View {
    let a = actions()
    return _dialog(title._string, isPresented) { a }
  }
  @_disfavoredOverload
  public func alert<S: StringProtocol, A: View>(_ title: S, isPresented: Binding<Bool>, @ViewBuilder actions: () -> A) -> some View {
    return alert(Text(title), isPresented: isPresented, actions: actions)
  }
  public func alert<A: View, M: View>(_ title: Text, isPresented: Binding<Bool>, @ViewBuilder actions: () -> A,
                                      @ViewBuilder message: () -> M) -> some View {
    let a = actions(), m = message()
    return _dialog(title._string, isPresented) { VStack(spacing: 10) { m; a } }
  }
  @_disfavoredOverload
  public func alert<S: StringProtocol, A: View, M: View>(_ title: S, isPresented: Binding<Bool>, @ViewBuilder actions: () -> A,
                                                         @ViewBuilder message: () -> M) -> some View {
    return alert(Text(title), isPresented: isPresented, actions: actions, message: message)
  }
  public func alert<A: View, T>(_ title: Text, isPresented: Binding<Bool>, presenting data: T?, @ViewBuilder actions: (T) -> A) -> some View {
    let a = data.map { actions($0) }
    return _dialog(title._string, isPresented) { a }
  }
  public func alert<A: View, M: View, T>(_ title: Text, isPresented: Binding<Bool>, presenting data: T?, @ViewBuilder actions: (T) -> A,
                                         @ViewBuilder message: (T) -> M) -> some View {
    let a = data.map { actions($0) }, m = data.map { message($0) }
    return _dialog(title._string, isPresented) { VStack(spacing: 10) { m; a } }
  }
  public func alert<A: View, M: View, T>(_ titleKey: LocalizedStringKey, isPresented: Binding<Bool>, presenting data: T?,
                                         @ViewBuilder actions: (T) -> A, @ViewBuilder message: (T) -> M) -> some View {
    return alert(Text(titleKey), isPresented: isPresented, presenting: data, actions: actions, message: message)
  }
  public func alert<E: LocalizedError, A: View>(isPresented: Binding<Bool>, error: E?, @ViewBuilder actions: () -> A) -> some View {
    let a = actions()
    return _dialog(error?.errorDescription ?? error?.localizedDescription, isPresented) { a }
  }
  public func alert<E: LocalizedError, A: View, M: View>(isPresented: Binding<Bool>, error: E?, @ViewBuilder actions: (E) -> A,
                                                         @ViewBuilder message: (E) -> M) -> some View {
    let a = error.map { actions($0) }, m = error.map { message($0) }
    return _dialog(error?.errorDescription ?? error?.localizedDescription, isPresented) { VStack(spacing: 10) { m; a } }
  }

  public func confirmationDialog<A: View, T>(_ title: Text, isPresented: Binding<Bool>, titleVisibility: Visibility = .automatic,
                                             presenting data: T?, @ViewBuilder actions: (T) -> A) -> some View {
    let a = data.map { actions($0) }
    return _dialog(title._string, isPresented, .dialog) { a }
  }
  public func confirmationDialog<A: View, T>(_ titleKey: LocalizedStringKey, isPresented: Binding<Bool>, titleVisibility: Visibility = .automatic,
                                             presenting data: T?, @ViewBuilder actions: (T) -> A) -> some View {
    return confirmationDialog(Text(titleKey), isPresented: isPresented, titleVisibility: titleVisibility, presenting: data, actions: actions)
  }
  public func confirmationDialog<A: View, M: View, T>(_ title: Text, isPresented: Binding<Bool>, titleVisibility: Visibility = .automatic,
                                                      presenting data: T?, @ViewBuilder actions: (T) -> A,
                                                      @ViewBuilder message: (T) -> M) -> some View {
    let a = data.map { actions($0) }, m = data.map { message($0) }
    return _dialog(title._string, isPresented, .dialog) { VStack(spacing: 10) { m; a } }
  }
  public func confirmationDialog<A: View, M: View, T>(_ titleKey: LocalizedStringKey, isPresented: Binding<Bool>,
                                                      titleVisibility: Visibility = .automatic, presenting data: T?,
                                                      @ViewBuilder actions: (T) -> A, @ViewBuilder message: (T) -> M) -> some View {
    return confirmationDialog(Text(titleKey), isPresented: isPresented, titleVisibility: titleVisibility, presenting: data, actions: actions, message: message)
  }
  @_disfavoredOverload
  public func confirmationDialog<S: StringProtocol, A: View, M: View, T>(_ title: S, isPresented: Binding<Bool>,
                                                                         titleVisibility: Visibility = .automatic, presenting data: T?,
                                                                         @ViewBuilder actions: (T) -> A,
                                                                         @ViewBuilder message: (T) -> M) -> some View {
    return confirmationDialog(Text(title), isPresented: isPresented, titleVisibility: titleVisibility, presenting: data, actions: actions, message: message)
  }

  public func popover<Item: Identifiable, C: View>(item: Binding<Item?>, attachmentAnchor: PopoverAttachmentAnchor = .rect(.bounds),
                                                   arrowEdge: Edge = .top, @ViewBuilder content: @escaping (Item) -> C) -> some View {
    return popoverCore(item: item, attachmentAnchor: attachmentAnchor, arrowEdges: .init(arrowEdge), content: content)
  }
  /// What the popover modifiers compile to in programs.
  public func popoverCore<Item: Identifiable, C: View>(item: Binding<Item?>, attachmentAnchor: PopoverAttachmentAnchor, arrowEdges: Edge.Set?,
                                                       @ViewBuilder content: @escaping (Item) -> C) -> some View {
    return modifier(_PresentationModifier(isPresented: item._isPresent(), title: nil, presented: { item.wrappedValue.map { content($0) } },
                                          onDismiss: nil, style: .popover))
  }
  public func popoverCore<C: View>(isPresented: Binding<Bool>, attachmentAnchor: PopoverAttachmentAnchor, arrowEdges: Edge.Set?,
                                   isDetachable: Bool, @ViewBuilder content: @escaping () -> C) -> some View {
    return modifier(_PresentationModifier(isPresented: isPresented, title: nil, presented: content, onDismiss: nil, style: .popover))
  }
  public func presentationDragIndicator(_ visibility: Visibility) -> some View { return self }
}

// MARK: - PresentationMode

public struct PresentationMode {
  public internal(set) var isPresented: Bool
  public mutating func dismiss() { isPresented = false }
}
extension EnvironmentValues {
  public var presentationMode: Binding<PresentationMode> {
    let dismiss = self[_DismissKey.self]
    return Binding(get: { PresentationMode(isPresented: dismiss != nil) }, set: { mode in
      if !mode.isPresented { MainActor.assumeIsolated { (dismiss ?? DismissAction())() } }
    })
  }
}

// MARK: - files

public struct FileDocumentReadConfiguration {
  public let contentType: UTType
  public let file: FileWrapper
}
public struct FileDocumentWriteConfiguration {
  public let contentType: UTType
  public let existingFile: FileWrapper?
}
public protocol FileDocument {
  static var readableContentTypes: [UTType] { get }
  static var writableContentTypes: [UTType] { get }
  typealias ReadConfiguration = FileDocumentReadConfiguration
  typealias WriteConfiguration = FileDocumentWriteConfiguration
  init(configuration: Self.ReadConfiguration) throws
  func fileWrapper(configuration: Self.WriteConfiguration) throws -> FileWrapper
}
extension FileDocument {
  public static var writableContentTypes: [UTType] { return readableContentTypes }
}

/// Runs a panel once per presentation, over the view's window.
struct _FilePanelModifier: ViewModifier {
  let isPresented: Binding<Bool>
  let panel: () -> NSSavePanel
  let completion: (NSSavePanel?) -> Void
  typealias Body = Never
  func body(content: Content) -> Never { fatalError("no body") }
  static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                        body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let m = modifier.value
    // (Rebuilds before the panel's answer comes don't present it again.)
    let box = inputs.base.context.store(inputs.base.path + "#panel") { _PanelBox() }
    if m.isPresented.wrappedValue && !box.presenting {
      box.presenting = true
      let host = inputs.base.context.hostView
      DispatchQueue.main.async { [weak box, weak host] in
        MainActor.assumeIsolated {
          let panel = m.panel()
          let answer: (NSApplication.ModalResponse) -> Void = { response in
            m.isPresented.wrappedValue = false
            box?.presenting = false
            m.completion(response == .OK ? panel : nil)
          }
          if let window = host?.window { panel.beginSheetModal(for: window, completionHandler: answer) } else { answer(panel.runModal()) }
        }
      }
    }
    return body(_Graph(), inputs)
  }
}

extension View {
  private func _export<D: FileDocument>(_ isPresented: Binding<Bool>, _ document: D?, _ types: [UTType], _ name: String?,
                                        _ done: @escaping (Result<URL, Error>) -> Void, _ cancelled: @escaping () -> Void) -> some View {
    return modifier(_FilePanelModifier(isPresented: isPresented, panel: {
      let panel = NSSavePanel()
      panel.allowedContentTypes = types
      if let n = name { panel.nameFieldStringValue = n }
      return panel
    }, completion: { panel in
      guard let url = panel?.url, let d = document else { return cancelled() }
      done(Result {
        let type = UTType(filenameExtension: url.pathExtension) ?? types.first ?? .data
        try d.fileWrapper(configuration: FileDocumentWriteConfiguration(contentType: type, existingFile: nil))
          .write(to: url, options: .atomic, originalContentsURL: nil)
        return url
      })
    }))
  }
  private func _import(_ isPresented: Binding<Bool>, _ types: [UTType], _ multiple: Bool, _ done: @escaping ([URL]) -> Void,
                       _ cancelled: @escaping () -> Void) -> some View {
    return modifier(_FilePanelModifier(isPresented: isPresented, panel: {
      let panel = NSOpenPanel()
      panel.allowsMultipleSelection = multiple
      // Folders are chosen when asked for, by themselves or among files.
      let folders = types.filter { $0.conforms(to: .directory) && !$0.conforms(to: .package) }
      panel.canChooseDirectories = !folders.isEmpty
      panel.canChooseFiles = folders.count < types.count || types.isEmpty
      panel.allowedContentTypes = types.filter { !folders.contains($0) }
      return panel
    }, completion: { panel in
      let urls = (panel as? NSOpenPanel)?.urls ?? []
      if urls.isEmpty { cancelled() } else { done(urls) }
    }))
  }
  public func fileImporter(isPresented: Binding<Bool>, allowedContentTypes: [UTType],
                           onCompletion: @escaping (Result<URL, Error>) -> Void) -> some View {
    return _import(isPresented, allowedContentTypes, false, { onCompletion(.success($0[0])) }, {})
  }
  public func fileImporter(isPresented: Binding<Bool>, allowedContentTypes: [UTType], allowsMultipleSelection: Bool,
                           onCompletion: @escaping (Result<[URL], Error>) -> Void) -> some View {
    return _import(isPresented, allowedContentTypes, allowsMultipleSelection, { onCompletion(.success($0)) }, {})
  }
  public func fileImporter(isPresented: Binding<Bool>, allowedContentTypes: [UTType], allowsMultipleSelection: Bool,
                           onCompletion: @escaping (Result<[URL], Error>) -> Void, onCancellation: @escaping () -> Void) -> some View {
    return _import(isPresented, allowedContentTypes, allowsMultipleSelection, { onCompletion(.success($0)) }, onCancellation)
  }
  /// Moves `file` into the folder that is chosen.
  public func fileMover(isPresented: Binding<Bool>, file: URL?, onCompletion: @escaping (Result<URL, Error>) -> Void) -> some View {
    return _import(isPresented, [.folder], false, { chosen in
      guard let file = file else { return }
      onCompletion(Result {
        let to = chosen[0].appendingPathComponent(file.lastPathComponent)
        try FileManager.default.moveItem(at: file, to: to)
        return to
      })
    }, {})
  }
  public func fileExporter<D: FileDocument>(isPresented: Binding<Bool>, document: D?, contentType: UTType, defaultFilename: String? = nil,
                                            onCompletion: @escaping (Result<URL, Error>) -> Void) -> some View {
    return _export(isPresented, document, [contentType], defaultFilename, onCompletion, {})
  }
  public func fileExporter<D: FileDocument>(isPresented: Binding<Bool>, document: D?, contentTypes: [UTType] = [], defaultFilename: String? = nil,
                                            onCompletion: @escaping (Result<URL, Error>) -> Void,
                                            onCancellation: @escaping () -> Void = {}) -> some View {
    return _export(isPresented, document, contentTypes.isEmpty ? D.writableContentTypes : contentTypes, defaultFilename, onCompletion, onCancellation)
  }
}

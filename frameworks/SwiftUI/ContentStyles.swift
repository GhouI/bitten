// The styles of Label, LabeledContent and ProgressView.

public struct LabelStyleConfiguration {
  public struct Title: View {
    let node: () -> AnyView
    public typealias Body = Never
    public var body: Never { return fatalError("no body") }
    public static func _makeView(view: _GraphValue<Title>, inputs: _ViewInputs) -> _ViewOutputs {
      return AnyView._makeView(view: _GraphValue({ view.value.node() }), inputs: inputs)
    }
  }
  public struct Icon: View {
    let node: () -> AnyView
    public typealias Body = Never
    public var body: Never { return fatalError("no body") }
    public static func _makeView(view: _GraphValue<Icon>, inputs: _ViewInputs) -> _ViewOutputs {
      return AnyView._makeView(view: _GraphValue({ view.value.node() }), inputs: inputs)
    }
  }
  public var title: Title
  public var icon: Icon
}

public protocol LabelStyle {
  associatedtype Body: View
  @ViewBuilder @MainActor func makeBody(configuration: Configuration) -> Body
  typealias Configuration = LabelStyleConfiguration
}

public struct LabeledContentStyleConfiguration {
  public struct Label: View {
    let content: AnyView
    public typealias Body = Never
    public var body: Never { return fatalError("no body") }
    public static func _makeView(view: _GraphValue<Label>, inputs: _ViewInputs) -> _ViewOutputs {
      return AnyView._makeView(view: _GraphValue({ view.value.content }), inputs: inputs)
    }
  }
  public struct Content: View {
    let content: AnyView
    public typealias Body = Never
    public var body: Never { return fatalError("no body") }
    public static func _makeView(view: _GraphValue<Content>, inputs: _ViewInputs) -> _ViewOutputs {
      return AnyView._makeView(view: _GraphValue({ view.value.content }), inputs: inputs)
    }
  }
  public let label: Label
  public let content: Content
}

public protocol LabeledContentStyle {
  associatedtype Body: View
  @ViewBuilder @MainActor func makeBody(configuration: Configuration) -> Body
  typealias Configuration = LabeledContentStyleConfiguration
}

public struct ProgressViewStyleConfiguration {
  public struct Label: View {
    let content: AnyView
    public typealias Body = Never
    public var body: Never { return fatalError("no body") }
    public static func _makeView(view: _GraphValue<Label>, inputs: _ViewInputs) -> _ViewOutputs {
      return AnyView._makeView(view: _GraphValue({ view.value.content }), inputs: inputs)
    }
  }
  public struct CurrentValueLabel: View {
    let content: AnyView
    public typealias Body = Never
    public var body: Never { fatalError("no body") }
    public static func _makeView(view: _GraphValue<CurrentValueLabel>, inputs: _ViewInputs) -> _ViewOutputs {
      return AnyView._makeView(view: _GraphValue({ view.value.content }), inputs: inputs)
    }
  }
  public let fractionCompleted: Double?
  public var label: Label?
  public var currentValueLabel: CurrentValueLabel?
}

public protocol ProgressViewStyle {
  associatedtype Body: View
  @ViewBuilder @MainActor func makeBody(configuration: Configuration) -> Body
  typealias Configuration = ProgressViewStyleConfiguration
}

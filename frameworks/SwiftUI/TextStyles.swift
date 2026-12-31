// How views set the text inside them: line spacing, scaling down to fit,
// tracking, letter case, and what text fields correct.

import CoreGraphics

struct _LineSpacingKey: EnvironmentKey { static let defaultValue: CGFloat = 0 }
struct _MinimumScaleKey: EnvironmentKey { static let defaultValue: CGFloat = 1 }
struct _AllowsTighteningKey: EnvironmentKey { static let defaultValue = false }
struct _TrackingKey: EnvironmentKey { static let defaultValue: CGFloat = 0 }
struct _TextCaseKey: EnvironmentKey { static let defaultValue: Text.Case? = nil }
struct _AutocorrectionKey: EnvironmentKey { static let defaultValue: Bool? = nil }
struct _LeastLinesKey: EnvironmentKey { static let defaultValue: Int? = nil }

extension EnvironmentValues {
  /// Points between the bottom of a line and the top of the next.
  public var lineSpacing: CGFloat {
    get { return self[_LineSpacingKey.self] }
    set { self[_LineSpacingKey.self] = newValue }
  }
  /// How small text may get, as a part of its size, to fit its room.
  public var minimumScaleFactor: CGFloat {
    get { return self[_MinimumScaleKey.self] }
    set { self[_MinimumScaleKey.self] = newValue }
  }
  public var allowsTightening: Bool {
    get { return self[_AllowsTighteningKey.self] }
    set { self[_AllowsTighteningKey.self] = newValue }
  }
  public var textCase: Text.Case? {
    get { return self[_TextCaseKey.self] }
    set { self[_TextCaseKey.self] = newValue }
  }
  public var autocorrectionDisabled: Bool {
    get { return self[_AutocorrectionKey.self] ?? false }
    set { self[_AutocorrectionKey.self] = newValue }
  }
  public var disableAutocorrection: Bool? {
    get { return self[_AutocorrectionKey.self] }
    set { self[_AutocorrectionKey.self] = newValue }
  }
  internal var _tracking: CGFloat {
    get { return self[_TrackingKey.self] }
    set { self[_TrackingKey.self] = newValue }
  }
  /// The lines text has room for even when it needs fewer.
  internal var _leastLines: Int? {
    get { return self[_LeastLinesKey.self] }
    set { self[_LeastLinesKey.self] = newValue }
  }
}

extension View {
  public func lineSpacing(_ lineSpacing: CGFloat) -> some View { return environment(\.lineSpacing, lineSpacing) }
  public func minimumScaleFactor(_ factor: CGFloat) -> some View { return environment(\.minimumScaleFactor, factor) }
  public func allowsTightening(_ flag: Bool) -> some View { return environment(\.allowsTightening, flag) }
  public func tracking(_ tracking: CGFloat) -> some View { return environment(\._tracking, tracking) }
  public func kerning(_ kerning: CGFloat) -> some View { return environment(\._tracking, kerning) }
  public func textCase(_ textCase: Text.Case?) -> some View { return environment(\.textCase, textCase) }
  public func autocorrectionDisabled(_ disable: Bool = true) -> some View { return environment(\.autocorrectionDisabled, disable) }
  public func disableAutocorrection(_ disable: Bool?) -> some View { return environment(\.disableAutocorrection, disable) }

  public func lineLimit(_ number: Int?) -> some View { return _lines(nil, number) }
  public func lineLimit(_ limit: Int, reservesSpace: Bool) -> some View { return _lines(reservesSpace ? limit : nil, limit) }
  public func lineLimit(_ limit: PartialRangeFrom<Int>) -> some View { return _lines(limit.lowerBound, nil) }
  public func lineLimit(_ limit: PartialRangeThrough<Int>) -> some View { return _lines(nil, limit.upperBound) }
  public func lineLimit(_ limit: ClosedRange<Int>) -> some View { return _lines(limit.lowerBound, limit.upperBound) }
  private func _lines(_ least: Int?, _ most: Int?) -> some View {
    return environment(\._leastLines, least).environment(\.lineLimit, most)
  }
}

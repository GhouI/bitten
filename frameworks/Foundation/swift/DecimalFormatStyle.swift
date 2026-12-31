// Formatting and parsing Decimal.

extension Decimal {
  public struct FormatStyle: Foundation.FormatStyle, Sendable, _BittenNumberStyle {
    public var locale: Locale
    public var _settings = _NumberSettings()

  public func precision(_ p: NumberFormatStyleConfiguration.Precision) -> Self { return _with { $0.precision = p } }
  public func grouping(_ g: NumberFormatStyleConfiguration.Grouping) -> Self { return _with { $0.grouping = g.on } }
  public func sign(strategy: NumberFormatStyleConfiguration.SignDisplayStrategy) -> Self { return _with { $0.sign = strategy } }
  public func notation(_ n: NumberFormatStyleConfiguration.Notation) -> Self { return _with { $0.notation = n } }
  public func decimalSeparator(strategy: NumberFormatStyleConfiguration.DecimalSeparatorDisplayStrategy) -> Self {
    return _with { $0.decimalAlways = strategy.always }
  }
  public func rounded(rule: FloatingPointRoundingRule = .toNearestOrEven, increment: Double? = nil) -> Self {
    return _with { $0.roundingRule = _ruleCode(rule); $0.roundingIncrement = increment }
  }
  public func scale(_ multiplicand: Double) -> Self { return _with { $0.scale = multiplicand } }
    public init(locale: Locale = .autoupdatingCurrent) { self.locale = locale }
    public func format(_ value: Decimal) -> String {
      // from the Decimal's own digits, which a Double would round
      return _formatNumber(NSDecimalNumber(decimal: value).doubleValue, _settings, locale: locale, defaultMaxFraction: 6,
                           exact: value.description)
    }
    public func locale(_ locale: Locale) -> FormatStyle { var s = self; s.locale = locale; return s }

    public struct Percent: Foundation.FormatStyle, Sendable, _BittenNumberStyle {
      public var locale: Locale
      public var _settings = _NumberSettings()

  public func precision(_ p: NumberFormatStyleConfiguration.Precision) -> Self { return _with { $0.precision = p } }
  public func grouping(_ g: NumberFormatStyleConfiguration.Grouping) -> Self { return _with { $0.grouping = g.on } }
  public func sign(strategy: NumberFormatStyleConfiguration.SignDisplayStrategy) -> Self { return _with { $0.sign = strategy } }
  public func notation(_ n: NumberFormatStyleConfiguration.Notation) -> Self { return _with { $0.notation = n } }
  public func decimalSeparator(strategy: NumberFormatStyleConfiguration.DecimalSeparatorDisplayStrategy) -> Self {
    return _with { $0.decimalAlways = strategy.always }
  }
  public func rounded(rule: FloatingPointRoundingRule = .toNearestOrEven, increment: Double? = nil) -> Self {
    return _with { $0.roundingRule = _ruleCode(rule); $0.roundingIncrement = increment }
  }
  public func scale(_ multiplicand: Double) -> Self { return _with { $0.scale = multiplicand } }
      public init(locale: Locale = .autoupdatingCurrent) { self.locale = locale }
      /// 0.12 is "12%": the value times 100, from its own digits.
      public func format(_ value: Decimal) -> String {
        return _formatNumber(NSDecimalNumber(decimal: value).doubleValue * 100, _settings, locale: locale, defaultMaxFraction: 6,
                             prefix: locale._percentAffixes.0, suffix: locale._percentAffixes.1, exact: value.description,
                             exactShift: 2)
      }
      public func locale(_ locale: Locale) -> Percent { var s = self; s.locale = locale; return s }
    }

    public struct Currency: Foundation.FormatStyle, Sendable, _BittenNumberStyle {
      public var locale: Locale
      public let currencyCode: String
      public var _settings = _NumberSettings()

  public func precision(_ p: NumberFormatStyleConfiguration.Precision) -> Self { return _with { $0.precision = p } }
  public func grouping(_ g: NumberFormatStyleConfiguration.Grouping) -> Self { return _with { $0.grouping = g.on } }
  public func sign(strategy: NumberFormatStyleConfiguration.SignDisplayStrategy) -> Self { return _with { $0.sign = strategy } }
  public func notation(_ n: NumberFormatStyleConfiguration.Notation) -> Self { return _with { $0.notation = n } }
  public func decimalSeparator(strategy: NumberFormatStyleConfiguration.DecimalSeparatorDisplayStrategy) -> Self {
    return _with { $0.decimalAlways = strategy.always }
  }
  public func rounded(rule: FloatingPointRoundingRule = .toNearestOrEven, increment: Double? = nil) -> Self {
    return _with { $0.roundingRule = _ruleCode(rule); $0.roundingIncrement = increment }
  }
  public func scale(_ multiplicand: Double) -> Self { return _with { $0.scale = multiplicand } }
      public init(code: String, locale: Locale = .autoupdatingCurrent) { currencyCode = code; self.locale = locale }
      public func format(_ value: Decimal) -> String {
        return _formatCurrency(NSDecimalNumber(decimal: value).doubleValue, currencyCode, _settings, locale, exact: value)
      }
      public func locale(_ locale: Locale) -> Currency { var s = self; s.locale = locale; return s }
    }
  }
  public func formatted() -> String { return FormatStyle().format(self) }
  public func formatted<S: Foundation.FormatStyle>(_ style: S) -> S.FormatOutput where S.FormatInput == Decimal {
    return style.format(self)
  }
  public init(_ value: String, format: FormatStyle, lenient: Bool = true) throws {
    guard let n = _parse(value, .number, locale: format.locale, lenient: lenient), let d = Decimal(string: n.text) else {
      throw _numberError(value, "String should adhere to the specified format, such as \(format.format(Decimal(3.14)))")
    }
    self = d
  }
  public init(_ value: String, format: FormatStyle.Percent, lenient: Bool = true) throws {
    guard let n = _parse(value, .percent, locale: format.locale, lenient: lenient), let d = Decimal(string: n.text) else {
      throw _numberError(value, "String should adhere to the specified format, such as \(format.format(Decimal(3.14)))")
    }
    self = d / 100
  }
  public init(_ value: String, format: FormatStyle.Currency, lenient: Bool = true) throws {
    guard let n = _parse(value, .currency(format.currencyCode), locale: format.locale, lenient: lenient), let d = Decimal(string: n.text) else {
      throw _numberError(value, "String should adhere to the specified format, such as \(format.format(Decimal(3.14)))")
    }
    self = d
  }
}
extension FormatStyle where Self == Decimal.FormatStyle {
  public static var number: Decimal.FormatStyle { return Decimal.FormatStyle() }
}
extension FormatStyle where Self == Decimal.FormatStyle.Percent {
  public static var percent: Decimal.FormatStyle.Percent { return Decimal.FormatStyle.Percent() }
}
extension FormatStyle where Self == Decimal.FormatStyle.Currency {
  public static func currency(code: String) -> Decimal.FormatStyle.Currency { return .init(code: code) }
}

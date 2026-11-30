// Decimal.FormatStyle (number, percent, currency, precision) on long and
// small decimals in three locales; NSDecimalNumber, the NSDecimal functions
// and Decimal division; expected from the native toolchain.
import Foundation

func dcbehaviourCases() -> [String] {
  var out: [String] = []
  let values = ["0", "1.5", "-0.001", "12345678901234567890.123456789", "0.1", "99.995", "-1234.5678", "1e20", "0.000000000123", "3.14159265358979323846"]
  for id in ["en_US", "de_DE", "fr_FR"] {
    let l = Locale(identifier: id)
    for v in values {
      let d = Decimal(string: v)!
      out.append("\(id) \(v): \(d.formatted(.number.locale(l))) | \(d.formatted(.percent.locale(l))) | \(d.formatted(.currency(code: "EUR").locale(l))) | \(d.formatted(.number.precision(.fractionLength(2)).locale(l))) | \(d.formatted(.number.precision(.significantDigits(3)).locale(l))) | \(d.formatted(.percent.precision(.fractionLength(1)).locale(l)))")
    }
  }
  out.append("description: \(Decimal(string: "12345678901234567890.123456789")!) \(Decimal(string: "-0.001")!) \(Decimal(string: "1e20")!)")
  out.append("parse: \(String(describing: try? Decimal("1,234.5", format: .number.locale(Locale(identifier: "en_US"))))) \(String(describing: try? Decimal("12%", format: .percent.locale(Locale(identifier: "en_US")))))")
  let big = NSDecimalNumber(string: "12345678901234567890.123456789"), small = NSDecimalNumber(string: "0.000000000000000001")
  out.append("nsdecimal: \(big) \(big.adding(small)) \(big.subtracting(big)) \(big.multiplying(by: NSDecimalNumber(string: "10"))) \(NSDecimalNumber(string: "1").dividing(by: NSDecimalNumber(string: "3")))")
  out.append("nsdecimal2: \(NSDecimalNumber(mantissa: 12345, exponent: -3, isNegative: true)) \(NSDecimalNumber(string: "2").raising(toPower: 70)) \(big.compare(big.adding(small)).rawValue) \(big.doubleValue) \(NSDecimalNumber(string: "abc")) \(big.decimalValue == Decimal(string: "12345678901234567890.123456789")!)")
  var a = Decimal(string: "1.25")!, b = Decimal(string: "-3.5")!, r = Decimal()
  let e1 = NSDecimalAdd(&r, &a, &b, .plain); out.append("add: \(r) \(e1.rawValue)")
  let e2 = NSDecimalMultiply(&r, &a, &b, .plain); out.append("mul: \(r) \(e2.rawValue)")
  var z = Decimal(0); let e3 = NSDecimalDivide(&r, &a, &z, .plain); out.append("div0: \(e3.rawValue)")
  let e4 = NSDecimalMultiplyByPowerOf10(&r, &a, 5, .plain); out.append("pow10: \(r) \(e4.rawValue)")
  out.append("cmp: \(NSDecimalCompare(&a, &b).rawValue) \(NSDecimalCompare(&b, &a).rawValue) \(NSDecimalCompare(&a, &a).rawValue)")
  out.append("currency big: \(Decimal(string: "98765432109876543210.98")!.formatted(.currency(code: "USD").locale(Locale(identifier: "en_US"))))")
  out.append("negzero: \((-0.001).formatted(.number.precision(.fractionLength(2)).locale(Locale(identifier: "en_US")))) \((-0.001).formatted(.currency(code: "USD").locale(Locale(identifier: "en_US"))))")
  out.append("divide: \(Decimal(2) / Decimal(3)) \(Decimal(1) / Decimal(7)) \(Decimal(string: "1e-20")! / Decimal(3)) \(Decimal(10) / Decimal(4)) \(Decimal(-1) / Decimal(3))")
  out.append("big: \(Decimal(string: String(repeating: "3", count: 39))!) \(Decimal(string: "18446744073709551615")! * Decimal(string: "18446744073709551615")!)")
  return out
}

let expected_dcbehaviour: [String] = [
  "en_US 0: 0 | 0% | €0.00 | 0.00 | 0.00 | 0.0%",
  "en_US 1.5: 1.5 | 150% | €1.50 | 1.50 | 1.50 | 150.0%",
  "en_US -0.001: -0.001 | -0.1% | -€0.00 | -0.00 | -0.00100 | -0.1%",
  "en_US 12345678901234567890.123456789: 12,345,678,901,234,567,890.123457 | 1,234,567,890,123,456,789,012.345679% | €12,345,678,901,234,567,890.12 | 12,345,678,901,234,567,890.12 | 12,300,000,000,000,000,000 | 1,234,567,890,123,456,789,012.3%",
  "en_US 0.1: 0.1 | 10% | €0.10 | 0.10 | 0.100 | 10.0%",
  "en_US 99.995: 99.995 | 9,999.5% | €100.00 | 100.00 | 100 | 9,999.5%",
  "en_US -1234.5678: -1,234.5678 | -123,456.78% | -€1,234.57 | -1,234.57 | -1,230 | -123,456.8%",
  "en_US 1e20: 100,000,000,000,000,000,000 | 10,000,000,000,000,000,000,000% | €100,000,000,000,000,000,000.00 | 100,000,000,000,000,000,000.00 | 100,000,000,000,000,000,000 | 10,000,000,000,000,000,000,000.0%",
  "en_US 0.000000000123: 0 | 0% | €0.00 | 0.00 | 0.000000000123 | 0.0%",
  "en_US 3.14159265358979323846: 3.141593 | 314.159265% | €3.14 | 3.14 | 3.14 | 314.2%",
  "de_DE 0: 0 | 0 % | 0,00 € | 0,00 | 0,00 | 0,0 %",
  "de_DE 1.5: 1,5 | 150 % | 1,50 € | 1,50 | 1,50 | 150,0 %",
  "de_DE -0.001: -0,001 | -0,1 % | -0,00 € | -0,00 | -0,00100 | -0,1 %",
  "de_DE 12345678901234567890.123456789: 12.345.678.901.234.567.890,123457 | 1.234.567.890.123.456.789.012,345679 % | 12.345.678.901.234.567.890,12 € | 12.345.678.901.234.567.890,12 | 12.300.000.000.000.000.000 | 1.234.567.890.123.456.789.012,3 %",
  "de_DE 0.1: 0,1 | 10 % | 0,10 € | 0,10 | 0,100 | 10,0 %",
  "de_DE 99.995: 99,995 | 9.999,5 % | 100,00 € | 100,00 | 100 | 9.999,5 %",
  "de_DE -1234.5678: -1.234,5678 | -123.456,78 % | -1.234,57 € | -1.234,57 | -1.230 | -123.456,8 %",
  "de_DE 1e20: 100.000.000.000.000.000.000 | 10.000.000.000.000.000.000.000 % | 100.000.000.000.000.000.000,00 € | 100.000.000.000.000.000.000,00 | 100.000.000.000.000.000.000 | 10.000.000.000.000.000.000.000,0 %",
  "de_DE 0.000000000123: 0 | 0 % | 0,00 € | 0,00 | 0,000000000123 | 0,0 %",
  "de_DE 3.14159265358979323846: 3,141593 | 314,159265 % | 3,14 € | 3,14 | 3,14 | 314,2 %",
  "fr_FR 0: 0 | 0 % | 0,00 € | 0,00 | 0,00 | 0,0 %",
  "fr_FR 1.5: 1,5 | 150 % | 1,50 € | 1,50 | 1,50 | 150,0 %",
  "fr_FR -0.001: -0,001 | -0,1 % | -0,00 € | -0,00 | -0,00100 | -0,1 %",
  "fr_FR 12345678901234567890.123456789: 12 345 678 901 234 567 890,123457 | 1 234 567 890 123 456 789 012,345679 % | 12 345 678 901 234 567 890,12 € | 12 345 678 901 234 567 890,12 | 12 300 000 000 000 000 000 | 1 234 567 890 123 456 789 012,3 %",
  "fr_FR 0.1: 0,1 | 10 % | 0,10 € | 0,10 | 0,100 | 10,0 %",
  "fr_FR 99.995: 99,995 | 9 999,5 % | 100,00 € | 100,00 | 100 | 9 999,5 %",
  "fr_FR -1234.5678: -1 234,5678 | -123 456,78 % | -1 234,57 € | -1 234,57 | -1 230 | -123 456,8 %",
  "fr_FR 1e20: 100 000 000 000 000 000 000 | 10 000 000 000 000 000 000 000 % | 100 000 000 000 000 000 000,00 € | 100 000 000 000 000 000 000,00 | 100 000 000 000 000 000 000 | 10 000 000 000 000 000 000 000,0 %",
  "fr_FR 0.000000000123: 0 | 0 % | 0,00 € | 0,00 | 0,000000000123 | 0,0 %",
  "fr_FR 3.14159265358979323846: 3,141593 | 314,159265 % | 3,14 € | 3,14 | 3,14 | 314,2 %",
  "description: 12345678901234567890.123456789 -0.001 100000000000000000000",
  "parse: Optional(1234.5) Optional(0.12)",
  "nsdecimal: 12345678901234567890.123456789 12345678901234567890.123456789000000001 0 123456789012345678901.23456789 0.33333333333333333333333333333333333333",
  "nsdecimal2: -12.345 1180591620717411303424 -1 1.234567890123457e+19 NaN true",
  "add: -2.25 0",
  "mul: -4.375 0",
  "div0: 4",
  "pow10: 125000 0",
  "cmp: 1 -1 0",
  "currency big: $98,765,432,109,876,543,210.98",
  "negzero: -0.00 -$0.00",
  "divide: 0.66666666666666666666666666666666666666 0.14285714285714285714285714285714285714 0.0000000000000000000033333333333333333333333333333333333333 2.5 -0.33333333333333333333333333333333333333",
  "big: 333333333333333333333333333333333333333 340282366920938463426481119284349108225",
]


@_silgen_name("swl_dcbehaviour_all") public func dcbehaviourAll() -> Int {
  let got = dcbehaviourCases()
  if got.count != expected_dcbehaviour.count {
    print("dcbehaviour: \(got.count) cases, \(expected_dcbehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_dcbehaviour).enumerated() where g != e {
    print("dcbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}

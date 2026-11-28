// Number parsing and printing, integer and floating-point arithmetic, rounding,
// strides, ranges and SIMD vectors, against Swift 6.3 on Linux (expected strings
// made by running the same cases there).
func numericCases() -> [String] {
  var out: [String] = []
  func add(_ s: String) { out.append(s) }
  // parsing
  for s in ["42", "-0", "+7", " 1", "1_000", "0x1F", "9223372036854775807", "9223372036854775808", "-9223372036854775808", "", "-", "12a"] {
    add("Int(\(s.debugDescription)) = \(Int(s).map(String.init) ?? "nil")")
  }
  for (s, r) in [("ff", 16), ("-101", 2), ("zz", 36), ("Z", 36), ("8", 8), ("7fffffffffffffff", 16)] {
    add("Int(\(s), radix: \(r)) = \(Int(s, radix: r).map(String.init) ?? "nil")")
  }
  add("UInt8 \(UInt8("255").map(String.init) ?? "nil") \(UInt8("256").map(String.init) ?? "nil") \(UInt8("-0").map(String.init) ?? "nil")")
  for s in ["1.5", "-0.0", "1e3", "1E-3", ".5", "5.", "inf", "-infinity", "nan", "NaN", "0x1p4", "0x1.8p1", "1_0", " 1", "1e400", "4.9e-324", "2.5e-324", "abc", "", "+3.25", "1.7976931348623157e308"] {
    add("Double(\(s.debugDescription)) = \(Double(s).map { "\($0)" } ?? "nil")")
  }
  for s in ["3.4028235e38", "3.5e38", "1e-46", "0.1"] { add("Float(\(s)) = \(Float(s).map { "\($0)" } ?? "nil")") }
  // printing
  let doubles: [Double] = [0, -0.0, 1, 0.1, 0.2 + 0.1, 1e16, 1e15, 123456789012345680, 1e-5, 0.0001, 5e-324, .greatestFiniteMagnitude, .leastNormalMagnitude, .pi, -.infinity, .nan, 100, 1.0 / 3, 2.5e-8, 12345.678]
  add(doubles.map { "\($0)" }.joined(separator: " "))
  add(doubles.map { $0.debugDescription }.joined(separator: " "))
  let floats: [Float] = [0.1, 1e10, 16777216, 1.0 / 3, .greatestFiniteMagnitude, 1e-45, 3.14159]
  add(floats.map { "\($0)" }.joined(separator: " "))
  add(String(255, radix: 16) + " " + String(255, radix: 16, uppercase: true) + " " + String(-5, radix: 2) + " " + String(UInt64.max, radix: 36))
  add("\(Int8.min) \(Int16.max) \(UInt32.max) \(Int64.min) \(UInt.max)")
  // integer arithmetic
  add("\(7 / -2) \(7 % -2) \(-7 / 2) \(-7 % 2) \((-7).quotientAndRemainder(dividingBy: 2))")
  add("\(Int8(100).addingReportingOverflow(100)) \(UInt8(3).subtractingReportingOverflow(5)) \(Int.max.multipliedReportingOverflow(by: 2))")
  add("\(Int8(-128) &* -1) \(UInt8(200) &+ 100) \(1 << 70) \(-1 >> 70) \(Int8(1) << 7) \(UInt8(255) >> 9)")
  add("\(Int.max.multipliedFullWidth(by: 3)) \(UInt8(200).dividingFullWidth((1, 44)))")
  add("\(255.leadingZeroBitCount) \(Int8(-1).nonzeroBitCount) \(UInt16(0x0100).byteSwapped) \(12.trailingZeroBitCount) \(Int32(-8).magnitude)")
  add("\(abs(-5)) \(Int.max.signum()) \((-3).signum()) \(0.signum()) \(10.isMultiple(of: 5)) \(0.isMultiple(of: 0))")
  add("\(Int(exactly: 2.5) as Any) \(Int(exactly: 2.0) as Any) \(Int8(exactly: 300) as Any) \(UInt(exactly: -Double(1)) as Any) \(Int(truncatingIfNeeded: UInt64.max)) \(UInt8(truncatingIfNeeded: 513)) \(Int16(clamping: 100000))")
  add("\(Int(2.9)) \(Int(-2.9)) \(Int((2.5).rounded())) \(Int((-2.5).rounded())) \((2.5).rounded(.toNearestOrEven)) \((-2.5).rounded(.towardZero)) \((2.1).rounded(.up)) \((-2.1).rounded(.down)) \((2.5).rounded(.awayFromZero))")
  // floating point
  let x = 10.0
  add("\(x.squareRoot()) \(x.ulp) \(x.nextUp) \(x.nextDown) \(x.exponent) \(x.significand) \(x.sign) \(Double.ulpOfOne)")
  add("\((7.5).truncatingRemainder(dividingBy: 2)) \((7.5).remainder(dividingBy: 2)) \((-7.5).truncatingRemainder(dividingBy: 2)) \(Double.minimum(1, .nan)) \(Double.maximum(.nan, 2)) \(Double.minimumMagnitude(-3, 2))")
  add("\(Double(sign: .minus, exponent: 3, significand: 1.5)) \(Double(bitPattern: 0x7FF0000000000001).isSignalingNaN) \((0.1).bitPattern) \(Float(1).bitPattern) \(Double.nan.isNaN) \((-0.0).isZero) \((1e-310).isSubnormal)")
  add("\(1.0.isLess(than: 2)) \(Double.nan == .nan) \(Double.infinity > .greatestFiniteMagnitude) \((-0.0) == 0.0) \([3.0, .nan, 1].sorted { $0.isTotallyOrdered(belowOrEqualTo: $1) })")
  add("\((2.0).addingProduct(3, 4)) \(Double(Int64.max)) \(Double(UInt64.max)) \(Float(Int.max)) \(Double(Float(0.1)))")
  add("\(Int.random(in: 5...5)) \(Double.random(in: 1..<1.0000000000000002)) \(Bool.random() || true)")
  // strides and ranges
  add("\(Array(stride(from: 0, to: 10, by: 3))) \(Array(stride(from: 1.0, through: 2.0, by: 0.25))) \(Array(stride(from: 5, through: 1, by: -2)))")
  add("\((1...5).reduce(0, +)) \((1..<1).isEmpty) \((0...10).clamped(to: 3...5)) \((1..<5).overlaps(4..<9)) \((1...3).contains(3)) \((0..<10).relative(to: [Int](repeating: 0, count: 20)))")
  add("\((0.0...1.0).contains(0.5)) \(Array((1...4).reversed())) \((1...).prefix(3).map { $0 }) \(Array(zip(1..., "ab")).map { "\($0)\($1)" })")
  // SIMD
  let v = SIMD4<Float>(1, 2, 3, 4)
  add("\(v) \(v * 2) \(v.sum()) \(v.max()) \(SIMD2<Int>(3, -4) &* 2) \(v[2]) \(v.indices) \(SIMD3<Double>(repeating: 1.5))")
  add("\(SIMD4<Int32>(1, 5, 3, 2) .< SIMD4<Int32>(2, 2, 2, 2)) \(any(SIMD2<Int>(0, 1) .== 1)) \(all(SIMD2<Int>(1, 1) .== 1)) \(pointwiseMin(SIMD2(1.0, 5), SIMD2(3.0, 2)))")
  add("\(v.lowHalf) \(v.highHalf) \(v.evenHalf) \(v.oddHalf) \(SIMD2<Float>(1, 2).replacing(with: 0, where: SIMD2<Float>(1, 2) .> 1))")
  return out
}

let expected_numbehaviour: [String] = [
  "Int(\"42\") = 42",
  "Int(\"-0\") = 0",
  "Int(\"+7\") = 7",
  "Int(\" 1\") = nil",
  "Int(\"1_000\") = nil",
  "Int(\"0x1F\") = nil",
  "Int(\"9223372036854775807\") = 9223372036854775807",
  "Int(\"9223372036854775808\") = nil",
  "Int(\"-9223372036854775808\") = -9223372036854775808",
  "Int(\"\") = nil",
  "Int(\"-\") = nil",
  "Int(\"12a\") = nil",
  "Int(ff, radix: 16) = 255",
  "Int(-101, radix: 2) = -5",
  "Int(zz, radix: 36) = 1295",
  "Int(Z, radix: 36) = 35",
  "Int(8, radix: 8) = nil",
  "Int(7fffffffffffffff, radix: 16) = 9223372036854775807",
  "UInt8 255 nil 0",
  "Double(\"1.5\") = 1.5",
  "Double(\"-0.0\") = -0.0",
  "Double(\"1e3\") = 1000.0",
  "Double(\"1E-3\") = 0.001",
  "Double(\".5\") = 0.5",
  "Double(\"5.\") = 5.0",
  "Double(\"inf\") = inf",
  "Double(\"-infinity\") = -inf",
  "Double(\"nan\") = nan",
  "Double(\"NaN\") = nan",
  "Double(\"0x1p4\") = 16.0",
  "Double(\"0x1.8p1\") = 3.0",
  "Double(\"1_0\") = nil",
  "Double(\" 1\") = nil",
  "Double(\"1e400\") = inf",
  "Double(\"4.9e-324\") = 5e-324",
  "Double(\"2.5e-324\") = 5e-324",
  "Double(\"abc\") = nil",
  "Double(\"\") = nil",
  "Double(\"+3.25\") = 3.25",
  "Double(\"1.7976931348623157e308\") = 1.7976931348623157e+308",
  "Float(3.4028235e38) = 3.4028235e+38",
  "Float(3.5e38) = inf",
  "Float(1e-46) = 0.0",
  "Float(0.1) = 0.1",
  "0.0 -0.0 1.0 0.1 0.30000000000000004 1e+16 1000000000000000.0 1.2345678901234568e+17 1e-05 0.0001 5e-324 1.7976931348623157e+308 2.2250738585072014e-308 3.141592653589793 -inf nan 100.0 0.3333333333333333 2.5e-08 12345.678",
  "0.0 -0.0 1.0 0.1 0.30000000000000004 1e+16 1000000000000000.0 1.2345678901234568e+17 1e-05 0.0001 5e-324 1.7976931348623157e+308 2.2250738585072014e-308 3.141592653589793 -inf nan 100.0 0.3333333333333333 2.5e-08 12345.678",
  "0.1 1e+10 16777216.0 0.33333334 3.4028235e+38 1e-45 3.14159",
  "ff FF -101 3w5e11264sgsf",
  "-128 32767 4294967295 -9223372036854775808 18446744073709551615",
  "-3 1 -3 -1 (quotient: -3, remainder: -1)",
  "(partialValue: -56, overflow: true) (partialValue: 254, overflow: true) (partialValue: -2, overflow: true)",
  "-128 44 0 -1 -128 0",
  "(high: 1, low: 9223372036854775805) (quotient: 1, remainder: 100)",
  "56 8 1 2 8",
  "5 1 -1 0 true true",
  "nil Optional(2) nil nil -1 1 32767",
  "2 -2 3 -3 2.0 -2.0 3.0 -3.0 3.0",
  "3.1622776601683795 1.7763568394002505e-15 10.000000000000002 9.999999999999998 3 1.25 plus 2.220446049250313e-16",
  "1.5 -0.5 -1.5 1.0 2.0 2.0",
  "-12.0 true 4591870180066957722 1065353216 true true true",
  "true false true true [1.0, 3.0, nan]",
  "14.0 9.223372036854776e+18 1.8446744073709552e+19 9.223372e+18 0.10000000149011612",
  "5 1.0 true",
  "[0, 3, 6, 9] [1.0, 1.25, 1.5, 1.75, 2.0] [5, 3, 1]",
  "15 true 3...5 true true 0..<10",
  "true [4, 3, 2, 1] [1, 2, 3] [\"1a\", \"2b\"]",
  "SIMD4<Float>(1.0, 2.0, 3.0, 4.0) SIMD4<Float>(2.0, 4.0, 6.0, 8.0) 10.0 4.0 SIMD2<Int>(6, -8) 3.0 0..<4 SIMD3<Double>(1.5, 1.5, 1.5)",
  "SIMDMask<SIMD4<Int32>>(true, false, false, false) true true SIMD2<Double>(1.0, 2.0)",
  "SIMD2<Float>(1.0, 2.0) SIMD2<Float>(3.0, 4.0) SIMD2<Float>(1.0, 3.0) SIMD2<Float>(2.0, 4.0) SIMD2<Float>(1.0, 0.0)",
]

@_silgen_name("swl_numbehaviour_all") public func numbehaviourAll() -> Int {
  let got = numericCases()
  if got.count != expected_numbehaviour.count {
    print("numbehaviour: \(got.count) cases, \(expected_numbehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_numbehaviour).enumerated() where g != e {
    print("numbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}

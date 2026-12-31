// Numeric values that are not small integers: fractions such as ½ and large
// values such as Ⅿ, 𐄳 or 億. The main numeric table holds the integers 0...62.

internal let _numericExtraTable: [UInt32: Double] = {
  var table: [UInt32: Double] = [:]
  let raw = _ucdNumericExtra
  let text = String(decoding: UnsafeBufferPointer(start: raw.utf8Start, count: raw.utf8CodeUnitCount), as: UTF8.self)
  for entry in text.split(separator: ";") {
    let parts = entry.split(separator: ":")
    guard parts.count == 2, let scalar = UInt32(parts[0], radix: 16) else { continue }
    let value = parts[1]
    if let slash = value.firstIndex(of: "/"),
       let n = Double(value[..<slash]), let d = Double(value[value.index(after: slash)...]) {
      table[scalar] = n / d
    } else if let v = Double(value) {
      table[scalar] = v
    }
  }
  return table
}()

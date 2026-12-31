// Message authentication and key derivation: HMAC (RFC 2104), HKDF (RFC
// 5869) and the keys derived from a shared secret.
import Foundation

/// Compares without stopping at the first difference.
func _sameBytes(_ a: [UInt8], _ b: [UInt8]) -> Bool {
  if a.count != b.count { return false }
  var diff: UInt8 = 0
  for i in 0..<a.count { diff |= a[i] ^ b[i] }
  return diff == 0
}

extension Digest {
  public func makeIterator() -> Array<UInt8>.Iterator { return _bytes(contiguous: self).makeIterator() }
  public static func == <D: DataProtocol>(lhs: Self, rhs: D) -> Bool { return _sameBytes(_bytes(contiguous: lhs), _bytes(of: rhs)) }
  public static func != <D: DataProtocol>(lhs: Self, rhs: D) -> Bool { return !(lhs == rhs) }
}

public protocol MessageAuthenticationCode: Hashable, ContiguousBytes, CustomStringConvertible, Sequence where Element == UInt8 {
  var byteCount: Int { get }
}
extension MessageAuthenticationCode {
  public func makeIterator() -> Array<UInt8>.Iterator { return _bytes(contiguous: self).makeIterator() }
  public static func == (lhs: Self, rhs: Self) -> Bool { return _sameBytes(_bytes(contiguous: lhs), _bytes(contiguous: rhs)) }
  public static func == <D: DataProtocol>(lhs: Self, rhs: D) -> Bool { return _sameBytes(_bytes(contiguous: lhs), _bytes(of: rhs)) }
  public static func != <D: DataProtocol>(lhs: Self, rhs: D) -> Bool { return !(lhs == rhs) }
}

public struct HashedAuthenticationCode<H: HashFunction>: MessageAuthenticationCode {
  let bytes: [UInt8]
  public var byteCount: Int { return bytes.count }
  public var description: String { return "HMAC with \(H.self): " + _hex(bytes) }
  public func withUnsafeBytes<R>(_ body: (UnsafeRawBufferPointer) throws -> R) rethrows -> R { return try bytes.withUnsafeBytes(body) }
  public func hash(into hasher: inout Hasher) { bytes.withUnsafeBytes { hasher.combine(bytes: $0) } }
}

public struct HMAC<H: HashFunction> {
  public typealias Key = SymmetricKey
  public typealias MAC = HashedAuthenticationCode<H>
  var outer: H
  var inner: H

  public init(key: SymmetricKey) {
    var k = key.bytes
    if k.count > H.blockByteCount { k = _bytes(contiguous: H.hash(data: k)) }
    k += [UInt8](repeating: 0, count: H.blockByteCount - k.count)
    inner = H()
    outer = H()
    inner.update(data: k.map { $0 ^ 0x36 })
    outer.update(data: k.map { $0 ^ 0x5c })
  }
  public mutating func update<D: DataProtocol>(data: D) { inner.update(data: data) }
  public func finalize() -> HashedAuthenticationCode<H> {
    var o = outer
    o.update(data: _bytes(contiguous: inner.finalize()))
    return HashedAuthenticationCode(bytes: _bytes(contiguous: o.finalize()))
  }

  public static func authenticationCode<D: DataProtocol>(for data: D, using key: SymmetricKey) -> HashedAuthenticationCode<H> {
    var h = HMAC(key: key)
    h.update(data: data)
    return h.finalize()
  }
  public static func isValidAuthenticationCode<D: DataProtocol>(_ authenticationCode: HashedAuthenticationCode<H>,
                                                                authenticating authenticatedData: D, using key: SymmetricKey) -> Bool {
    return HMAC.authenticationCode(for: authenticatedData, using: key) == authenticationCode
  }
  public static func isValidAuthenticationCode<C: ContiguousBytes, D: DataProtocol>(_ authenticationCode: C,
                                                                                    authenticating authenticatedData: D,
                                                                                    using key: SymmetricKey) -> Bool {
    return _sameBytes(HMAC.authenticationCode(for: authenticatedData, using: key).bytes, _bytes(contiguous: authenticationCode))
  }
}
extension HMAC: @unchecked Sendable {}

public struct HKDF<H: HashFunction> {
  public static func extract<Salt: DataProtocol>(inputKeyMaterial: SymmetricKey, salt: Salt?) -> HashedAuthenticationCode<H> {
    let key = salt.map { SymmetricKey(data: _bytes(of: $0)) } ?? SymmetricKey(data: [UInt8]())
    return HMAC<H>.authenticationCode(for: inputKeyMaterial.bytes, using: key)
  }
  public static func expand<PRK: ContiguousBytes, Info: DataProtocol>(pseudoRandomKey prk: PRK, info: Info?,
                                                                      outputByteCount: Int) -> SymmetricKey {
    let key = SymmetricKey(data: prk), info = info.map { _bytes(of: $0) } ?? []
    var out: [UInt8] = [], last: [UInt8] = [], n = 0
    while out.count < outputByteCount {
      n += 1
      precondition(n <= 255, "HKDF: more bytes asked for than 255 hashes hold")
      last = HMAC<H>.authenticationCode(for: last + info + [UInt8(n)], using: key).bytes
      out += last
    }
    return SymmetricKey(data: Array(out.prefix(outputByteCount)))
  }

  public static func deriveKey<Salt: DataProtocol, Info: DataProtocol>(inputKeyMaterial: SymmetricKey, salt: Salt, info: Info,
                                                                       outputByteCount: Int) -> SymmetricKey {
    return expand(pseudoRandomKey: extract(inputKeyMaterial: inputKeyMaterial, salt: salt), info: info, outputByteCount: outputByteCount)
  }
  public static func deriveKey<Info: DataProtocol>(inputKeyMaterial: SymmetricKey, info: Info, outputByteCount: Int) -> SymmetricKey {
    return deriveKey(inputKeyMaterial: inputKeyMaterial, salt: [UInt8](), info: info, outputByteCount: outputByteCount)
  }
  public static func deriveKey<Salt: DataProtocol>(inputKeyMaterial: SymmetricKey, salt: Salt, outputByteCount: Int) -> SymmetricKey {
    return deriveKey(inputKeyMaterial: inputKeyMaterial, salt: salt, info: [UInt8](), outputByteCount: outputByteCount)
  }
  public static func deriveKey(inputKeyMaterial: SymmetricKey, outputByteCount: Int) -> SymmetricKey {
    return deriveKey(inputKeyMaterial: inputKeyMaterial, salt: [UInt8](), info: [UInt8](), outputByteCount: outputByteCount)
  }
}

extension SharedSecret: Hashable, CustomStringConvertible {
  public static func == (lhs: SharedSecret, rhs: SharedSecret) -> Bool { return _sameBytes(lhs.bytes, rhs.bytes) }
  public static func == <D: DataProtocol>(lhs: SharedSecret, rhs: D) -> Bool { return _sameBytes(lhs.bytes, _bytes(of: rhs)) }
  public static func != <D: DataProtocol>(lhs: SharedSecret, rhs: D) -> Bool { return !(lhs == rhs) }
  public func hash(into hasher: inout Hasher) { bytes.withUnsafeBytes { hasher.combine(bytes: $0) } }
  public var description: String { return "SharedSecret: " + _hex(bytes) }

  public func hkdfDerivedSymmetricKey<H: HashFunction, Salt: DataProtocol, SI: DataProtocol>(
    using hashFunction: H.Type, salt: Salt, sharedInfo: SI, outputByteCount: Int
  ) -> SymmetricKey {
    return HKDF<H>.deriveKey(inputKeyMaterial: SymmetricKey(data: bytes), salt: salt, info: sharedInfo, outputByteCount: outputByteCount)
  }
  /// ANSI X9.63's derivation: hashes of the secret, a counter and the shared info.
  public func x963DerivedSymmetricKey<H: HashFunction, SI: DataProtocol>(using hashFunction: H.Type, sharedInfo: SI,
                                                                         outputByteCount: Int) -> SymmetricKey {
    let info = _bytes(of: sharedInfo)
    var out: [UInt8] = [], n: UInt32 = 0
    while out.count < outputByteCount {
      n += 1
      let counter = [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: n >> UInt32($0)) }
      out += _bytes(contiguous: H.hash(data: bytes + counter + info))
    }
    return SymmetricKey(data: Array(out.prefix(outputByteCount)))
  }
}

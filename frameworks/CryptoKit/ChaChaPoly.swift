// ChaCha20-Poly1305 (RFC 8439), computed by src/frameworks/cryptokit/chacha.c.
import Foundation

public enum ChaChaPoly {
  public struct Nonce: ContiguousBytes, Sequence, Sendable {
    let bytes: [UInt8]
    public init() { bytes = _randomBytes(12) }
    public init<D: DataProtocol>(data: D) throws {
      bytes = _bytes(of: data)
      if bytes.count != 12 { throw CryptoKitError.incorrectParameterSize }
    }
    public func withUnsafeBytes<R>(_ body: (UnsafeRawBufferPointer) throws -> R) rethrows -> R { return try bytes.withUnsafeBytes(body) }
    public func makeIterator() -> Array<UInt8>.Iterator { return bytes.makeIterator() }
  }

  /// nonce || ciphertext || tag
  public struct SealedBox: Sendable {
    public let combined: Data
    public var nonce: ChaChaPoly.Nonce { return try! Nonce(data: combined.prefix(12)) }
    public var ciphertext: Data { return combined.dropFirst(12).dropLast(16) }
    public var tag: Data { return combined.suffix(16) }

    public init<D: DataProtocol>(combined: D) throws {
      if combined.count < 28 { throw CryptoKitError.incorrectParameterSize }
      self.combined = Data(_bytes(of: combined))
    }
    public init<C: DataProtocol, T: DataProtocol>(nonce: ChaChaPoly.Nonce, ciphertext: C, tag: T) throws {
      if tag.count != 16 { throw CryptoKitError.incorrectParameterSize }
      combined = Data(nonce.bytes + _bytes(of: ciphertext) + _bytes(of: tag))
    }
  }

  static func _run(_ op: Int32, key: SymmetricKey, nonce: [UInt8], aad: [UInt8], input: [UInt8], tag: inout [UInt8]) throws -> [UInt8] {
    if key.bytes.count != 32 { throw CryptoKitError.incorrectKeySize }
    return try _aead(_ck_chachapoly, op, key: key, nonce: nonce, aad: aad, input: input, tag: &tag)
  }

  public static func seal<Plaintext: DataProtocol, AuthenticatedData: DataProtocol>(
    _ message: Plaintext, using key: SymmetricKey, nonce: ChaChaPoly.Nonce? = nil,
    authenticating authenticatedData: AuthenticatedData
  ) throws -> ChaChaPoly.SealedBox {
    let n = nonce ?? Nonce()
    var tag = [UInt8](repeating: 0, count: 16)
    let ct = try _run(0, key: key, nonce: n.bytes, aad: _bytes(of: authenticatedData), input: _bytes(of: message), tag: &tag)
    return try SealedBox(nonce: n, ciphertext: ct, tag: tag)
  }
  public static func seal<Plaintext: DataProtocol>(_ message: Plaintext, using key: SymmetricKey,
                                                   nonce: ChaChaPoly.Nonce? = nil) throws -> ChaChaPoly.SealedBox {
    return try seal(message, using: key, nonce: nonce, authenticating: [UInt8]())
  }
  public static func open<AuthenticatedData: DataProtocol>(_ sealedBox: ChaChaPoly.SealedBox, using key: SymmetricKey,
                                                           authenticating authenticatedData: AuthenticatedData) throws -> Data {
    var tag = _bytes(of: sealedBox.tag)
    return Data(try _run(1, key: key, nonce: sealedBox.nonce.bytes, aad: _bytes(of: authenticatedData),
                         input: _bytes(of: sealedBox.ciphertext), tag: &tag))
  }
  public static func open(_ sealedBox: ChaChaPoly.SealedBox, using key: SymmetricKey) throws -> Data {
    return try open(sealedBox, using: key, authenticating: [UInt8]())
  }
}

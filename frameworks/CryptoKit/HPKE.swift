// Hybrid public key encryption (RFC 9180): a key agreement with a fresh key,
// whose secret feeds HKDF, whose output keys an authenticated cipher.
import Foundation

public protocol HPKEPublicKeySerialization {
  init<D: ContiguousBytes>(_ serialization: D, kem: HPKE.KEM) throws
  func hpkeRepresentation(kem: HPKE.KEM) throws -> Data
}
public protocol DiffieHellmanKeyAgreement {
  associatedtype PublicKey
  var publicKey: PublicKey { get }
  func sharedSecretFromKeyAgreement(with publicKeyShare: PublicKey) throws -> SharedSecret
}
public protocol HPKEDiffieHellmanPublicKey: HPKEPublicKeySerialization where EphemeralPrivateKey.PublicKey == Self {
  associatedtype EphemeralPrivateKey: HPKEDiffieHellmanPrivateKeyGeneration
}
public protocol HPKEDiffieHellmanPrivateKey: DiffieHellmanKeyAgreement where PublicKey: HPKEDiffieHellmanPublicKey {}
public protocol HPKEDiffieHellmanPrivateKeyGeneration: HPKEDiffieHellmanPrivateKey {
  init()
}

extension Curve25519.KeyAgreement.PublicKey: HPKEDiffieHellmanPublicKey {
  public typealias EphemeralPrivateKey = Curve25519.KeyAgreement.PrivateKey
  public init<D: ContiguousBytes>(_ serialization: D, kem: HPKE.KEM) throws {
    if kem != .Curve25519_HKDF_SHA256 { throw HPKE.Errors.inconsistentCiphersuiteAndKey }
    try self.init(rawRepresentation: serialization)
  }
  public func hpkeRepresentation(kem: HPKE.KEM) throws -> Data {
    if kem != .Curve25519_HKDF_SHA256 { throw HPKE.Errors.inconsistentCiphersuiteAndKey }
    return rawRepresentation
  }
}
extension Curve25519.KeyAgreement.PrivateKey: HPKEDiffieHellmanPrivateKeyGeneration {}

func _i2osp(_ v: Int, _ n: Int) -> [UInt8] {
  return (0..<n).reversed().map { UInt8(truncatingIfNeeded: v >> ($0 * 8)) }
}

public enum HPKE {
  public enum Errors: Error {
    case invalidParameters
    case inconsistentParameters
    case inconsistentPSKInputs
    case expectedPSK
    case unexpectedPSK
    case outOfRangeSequenceNumber
    case ciphertextTooShort
    case exportOnlyMode
    case inconsistentCiphersuiteAndKey
  }

  public enum KEM: CaseIterable, Hashable, Sendable {
    case P256_HKDF_SHA256
    case P384_HKDF_SHA384
    case P521_HKDF_SHA512
    case Curve25519_HKDF_SHA256
    var id: Int {
      switch self {
      case .P256_HKDF_SHA256: return 0x10
      case .P384_HKDF_SHA384: return 0x11
      case .P521_HKDF_SHA512: return 0x12
      case .Curve25519_HKDF_SHA256: return 0x20
      }
    }
    var kdf: KDF {
      switch self {
      case .P256_HKDF_SHA256, .Curve25519_HKDF_SHA256: return .HKDF_SHA256
      case .P384_HKDF_SHA384: return .HKDF_SHA384
      case .P521_HKDF_SHA512: return .HKDF_SHA512
      }
    }
  }

  public enum KDF: CaseIterable, Hashable, Sendable {
    case HKDF_SHA256
    case HKDF_SHA384
    case HKDF_SHA512
    var id: Int { return self == .HKDF_SHA256 ? 1 : self == .HKDF_SHA384 ? 2 : 3 }
    var size: Int { return self == .HKDF_SHA256 ? 32 : self == .HKDF_SHA384 ? 48 : 64 }

    func extract(salt: [UInt8], suite: [UInt8], label: String, _ ikm: [UInt8]) -> [UInt8] {
      let key = SymmetricKey(data: Array("HPKE-v1".utf8) + suite + Array(label.utf8) + ikm)
      switch self {
      case .HKDF_SHA256: return HKDF<SHA256>.extract(inputKeyMaterial: key, salt: salt).bytes
      case .HKDF_SHA384: return HKDF<SHA384>.extract(inputKeyMaterial: key, salt: salt).bytes
      case .HKDF_SHA512: return HKDF<SHA512>.extract(inputKeyMaterial: key, salt: salt).bytes
      }
    }
    func expand(_ prk: [UInt8], suite: [UInt8], label: String, _ info: [UInt8], _ count: Int) -> [UInt8] {
      let whole = _i2osp(count, 2) + Array("HPKE-v1".utf8) + suite + Array(label.utf8) + info
      switch self {
      case .HKDF_SHA256: return HKDF<SHA256>.expand(pseudoRandomKey: prk, info: whole, outputByteCount: count).bytes
      case .HKDF_SHA384: return HKDF<SHA384>.expand(pseudoRandomKey: prk, info: whole, outputByteCount: count).bytes
      case .HKDF_SHA512: return HKDF<SHA512>.expand(pseudoRandomKey: prk, info: whole, outputByteCount: count).bytes
      }
    }
  }

  public enum AEAD: CaseIterable, Hashable, Sendable {
    case AES_GCM_128
    case AES_GCM_256
    case chaChaPoly
    case exportOnly
    var id: Int {
      switch self {
      case .AES_GCM_128: return 1
      case .AES_GCM_256: return 2
      case .chaChaPoly: return 3
      case .exportOnly: return 0xffff
      }
    }
    var keySize: Int { return self == .AES_GCM_128 ? 16 : 32 }
  }

  public struct Ciphersuite: Sendable {
    public let kem: HPKE.KEM
    public let kdf: HPKE.KDF
    public let aead: HPKE.AEAD
    public init(kem: HPKE.KEM, kdf: HPKE.KDF, aead: HPKE.AEAD) {
      self.kem = kem
      self.kdf = kdf
      self.aead = aead
    }
    public static var P256_SHA256_AES_GCM_256: Ciphersuite { return Ciphersuite(kem: .P256_HKDF_SHA256, kdf: .HKDF_SHA256, aead: .AES_GCM_256) }
    public static var P384_SHA384_AES_GCM_256: Ciphersuite { return Ciphersuite(kem: .P384_HKDF_SHA384, kdf: .HKDF_SHA384, aead: .AES_GCM_256) }
    public static var P521_SHA512_AES_GCM_256: Ciphersuite { return Ciphersuite(kem: .P521_HKDF_SHA512, kdf: .HKDF_SHA512, aead: .AES_GCM_256) }
    public static var Curve25519_SHA256_ChachaPoly: Ciphersuite {
      return Ciphersuite(kem: .Curve25519_HKDF_SHA256, kdf: .HKDF_SHA256, aead: .chaChaPoly)
    }
  }

  // ---- the key schedule, the same for both sides -------------------------------

  struct Context: Sendable {
    let suite: Ciphersuite
    let id: [UInt8]
    var key: [UInt8] = [], baseNonce: [UInt8] = []
    let exporterSecret: [UInt8]
    var sequence: UInt64 = 0

    /// `mode`: 0 base, 1 pre-shared key, 2 authenticated, 3 both.
    init(_ suite: Ciphersuite, mode: UInt8, secret: [UInt8], info: Data, psk: SymmetricKey?, pskID: Data?) throws {
      if (psk == nil) != (pskID == nil) || psk?.bytes.isEmpty == true || pskID?.isEmpty == true { throw Errors.inconsistentPSKInputs }
      self.suite = suite
      let kdf = suite.kdf
      id = Array("HPKE".utf8) + _i2osp(suite.kem.id, 2) + _i2osp(kdf.id, 2) + _i2osp(suite.aead.id, 2)
      let schedule = [mode] + kdf.extract(salt: [], suite: id, label: "psk_id_hash", _bytes(of: pskID ?? Data()))
        + kdf.extract(salt: [], suite: id, label: "info_hash", _bytes(of: info))
      let prk = kdf.extract(salt: secret, suite: id, label: "secret", psk?.bytes ?? [])
      exporterSecret = kdf.expand(prk, suite: id, label: "exp", schedule, kdf.size)
      if suite.aead != .exportOnly {
        key = kdf.expand(prk, suite: id, label: "key", schedule, suite.aead.keySize)
        baseNonce = kdf.expand(prk, suite: id, label: "base_nonce", schedule, 12)
      }
    }

    mutating func run(_ op: Int32, _ input: [UInt8], aad: [UInt8]) throws -> [UInt8] {
      if suite.aead == .exportOnly { throw Errors.exportOnlyMode }
      if sequence == UInt64.max { throw Errors.outOfRangeSequenceNumber }
      var nonce = baseNonce
      for i in 0..<8 { nonce[11 - i] ^= UInt8(truncatingIfNeeded: sequence >> UInt64(8 * i)) }
      if op == 1 && input.count < 16 { throw Errors.ciphertextTooShort }
      var tag = op == 0 ? [UInt8](repeating: 0, count: 16) : Array(input.suffix(16))
      let body = op == 0 ? input : Array(input.dropLast(16))
      let k = SymmetricKey(data: key)
      let out = suite.aead == .chaChaPoly ? try ChaChaPoly._run(op, key: k, nonce: nonce, aad: aad, input: body, tag: &tag)
        : try AES.GCM._run(op, key: k, nonce: nonce, aad: aad, input: body, tag: &tag)
      sequence += 1
      return op == 0 ? out + tag : out
    }

    func export(_ context: [UInt8], _ count: Int) -> SymmetricKey {
      return SymmetricKey(data: suite.kdf.expand(exporterSecret, suite: id, label: "sec", context, count))
    }
  }

  static func _shared(_ kem: KEM, _ secrets: [SharedSecret], _ context: [UInt8]) -> [UInt8] {
    let id = Array("KEM".utf8) + _i2osp(kem.id, 2)
    let prk = kem.kdf.extract(salt: [], suite: id, label: "eae_prk", secrets.flatMap { $0.bytes })
    return kem.kdf.expand(prk, suite: id, label: "shared_secret", context, kem.kdf.size)
  }
  static func _encapsulate<PK: HPKEDiffieHellmanPublicKey, SK: HPKEDiffieHellmanPrivateKey>(
    to pk: PK, _ kem: KEM, ephemeral: PK.EphemeralPrivateKey, sender: SK?
  ) throws -> (secret: [UInt8], key: Data) where SK.PublicKey == PK {
    let enc = try ephemeral.publicKey.hpkeRepresentation(kem: kem)
    var secrets = [try ephemeral.sharedSecretFromKeyAgreement(with: pk)]
    var context = _bytes(of: enc) + _bytes(of: try pk.hpkeRepresentation(kem: kem))
    if let sender = sender {
      secrets.append(try sender.sharedSecretFromKeyAgreement(with: pk))
      context += _bytes(of: try sender.publicKey.hpkeRepresentation(kem: kem))
    }
    return (_shared(kem, secrets, context), enc)
  }
  static func _decapsulate<SK: HPKEDiffieHellmanPrivateKey>(_ enc: Data, with sk: SK, _ kem: KEM, sender: SK.PublicKey?) throws -> [UInt8] {
    let ephemeral = try SK.PublicKey(enc, kem: kem)
    var secrets = [try sk.sharedSecretFromKeyAgreement(with: ephemeral)]
    var context = _bytes(of: enc) + _bytes(of: try sk.publicKey.hpkeRepresentation(kem: kem))
    if let sender = sender {
      secrets.append(try sk.sharedSecretFromKeyAgreement(with: sender))
      context += _bytes(of: try sender.hpkeRepresentation(kem: kem))
    }
    return _shared(kem, secrets, context)
  }

  public struct Sender: Sendable {
    var context: Context
    public let encapsulatedKey: Data
    public var exporterSecret: SymmetricKey { return SymmetricKey(data: context.exporterSecret) }

    init<PK: HPKEDiffieHellmanPublicKey, SK: HPKEDiffieHellmanPrivateKey>(
      _ pk: PK, _ suite: Ciphersuite, info: Data, sender: SK?, psk: SymmetricKey?, pskID: Data?
    ) throws where SK.PublicKey == PK {
      let made = try HPKE._encapsulate(to: pk, suite.kem, ephemeral: PK.EphemeralPrivateKey(), sender: sender)
      encapsulatedKey = made.key
      let mode: UInt8 = (psk == nil ? 0 : 1) + (sender == nil ? 0 : 2)
      context = try Context(suite, mode: mode, secret: made.secret, info: info, psk: psk, pskID: pskID)
    }
    public init<PK: HPKEDiffieHellmanPublicKey>(recipientKey: PK, ciphersuite: HPKE.Ciphersuite, info: Data) throws {
      try self.init(recipientKey, ciphersuite, info: info, sender: PK.EphemeralPrivateKey?.none, psk: nil, pskID: nil)
    }
    public init<PK: HPKEDiffieHellmanPublicKey>(recipientKey: PK, ciphersuite: HPKE.Ciphersuite, info: Data,
                                                presharedKey psk: SymmetricKey, presharedKeyIdentifier pskID: Data) throws {
      try self.init(recipientKey, ciphersuite, info: info, sender: PK.EphemeralPrivateKey?.none, psk: psk, pskID: pskID)
    }
    public init<SK: HPKEDiffieHellmanPrivateKey>(recipientKey: SK.PublicKey, ciphersuite: HPKE.Ciphersuite, info: Data,
                                                 authenticatedBy authenticationKey: SK) throws {
      try self.init(recipientKey, ciphersuite, info: info, sender: authenticationKey, psk: nil, pskID: nil)
    }
    public init<SK: HPKEDiffieHellmanPrivateKey>(recipientKey: SK.PublicKey, ciphersuite: HPKE.Ciphersuite, info: Data,
                                                 authenticatedBy authenticationKey: SK, presharedKey psk: SymmetricKey,
                                                 presharedKeyIdentifier pskID: Data) throws {
      try self.init(recipientKey, ciphersuite, info: info, sender: authenticationKey, psk: psk, pskID: pskID)
    }

    public mutating func seal<M: DataProtocol, AD: DataProtocol>(_ msg: M, authenticating aad: AD) throws -> Data {
      return Data(try context.run(0, _bytes(of: msg), aad: _bytes(of: aad)))
    }
    public mutating func seal<M: DataProtocol>(_ msg: M) throws -> Data { return try seal(msg, authenticating: Data()) }
    public func exportSecret<C: DataProtocol>(context: C, outputByteCount: Int) throws -> SymmetricKey {
      if outputByteCount <= 0 || outputByteCount > 255 * self.context.suite.kdf.size { throw Errors.invalidParameters }
      return self.context.export(_bytes(of: context), outputByteCount)
    }
  }

  public struct Recipient: Sendable {
    var context: Context
    public var exporterSecret: SymmetricKey { return SymmetricKey(data: context.exporterSecret) }

    init<SK: HPKEDiffieHellmanPrivateKey>(_ sk: SK, _ suite: Ciphersuite, info: Data, _ enc: Data, sender: SK.PublicKey?,
                                          psk: SymmetricKey?, pskID: Data?) throws {
      let secret = try HPKE._decapsulate(enc, with: sk, suite.kem, sender: sender)
      let mode: UInt8 = (psk == nil ? 0 : 1) + (sender == nil ? 0 : 2)
      context = try Context(suite, mode: mode, secret: secret, info: info, psk: psk, pskID: pskID)
    }
    public init<SK: HPKEDiffieHellmanPrivateKey>(privateKey: SK, ciphersuite: HPKE.Ciphersuite, info: Data,
                                                 encapsulatedKey: Data) throws {
      try self.init(privateKey, ciphersuite, info: info, encapsulatedKey, sender: nil, psk: nil, pskID: nil)
    }
    public init<SK: HPKEDiffieHellmanPrivateKey>(privateKey: SK, ciphersuite: HPKE.Ciphersuite, info: Data, encapsulatedKey: Data,
                                                 presharedKey psk: SymmetricKey, presharedKeyIdentifier pskID: Data) throws {
      try self.init(privateKey, ciphersuite, info: info, encapsulatedKey, sender: nil, psk: psk, pskID: pskID)
    }
    public init<SK: HPKEDiffieHellmanPrivateKey>(privateKey: SK, ciphersuite: HPKE.Ciphersuite, info: Data, encapsulatedKey: Data,
                                                 authenticatedBy authenticationKey: SK.PublicKey) throws {
      try self.init(privateKey, ciphersuite, info: info, encapsulatedKey, sender: authenticationKey, psk: nil, pskID: nil)
    }
    public init<SK: HPKEDiffieHellmanPrivateKey>(privateKey: SK, ciphersuite: HPKE.Ciphersuite, info: Data, encapsulatedKey: Data,
                                                 authenticatedBy authenticationKey: SK.PublicKey, presharedKey psk: SymmetricKey,
                                                 presharedKeyIdentifier pskID: Data) throws {
      try self.init(privateKey, ciphersuite, info: info, encapsulatedKey, sender: authenticationKey, psk: psk, pskID: pskID)
    }

    public mutating func open<C: DataProtocol, AD: DataProtocol>(_ ciphertext: C, authenticating aad: AD) throws -> Data {
      return Data(try context.run(1, _bytes(of: ciphertext), aad: _bytes(of: aad)))
    }
    public mutating func open<C: DataProtocol>(_ ciphertext: C) throws -> Data { return try open(ciphertext, authenticating: Data()) }
    public func exportSecret<C: DataProtocol>(context: C, outputByteCount: Int) throws -> SymmetricKey {
      if outputByteCount <= 0 || outputByteCount > 255 * self.context.suite.kdf.size { throw Errors.invalidParameters }
      return self.context.export(_bytes(of: context), outputByteCount)
    }
  }
}

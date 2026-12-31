// CryptoKit's codes, derived keys, ciphers, key formats and hybrid
// encryption. The expected values were made with OpenSSL (through Python's
// cryptography) from the inputs given here; those of the hybrid encryption are
// RFC 9180's published vectors, each key agreement in each mode.
import Foundation
import CryptoKit

func hex(_ s: String) -> [UInt8] {
  let d = Array(s.utf8).map { $0 >= 97 ? $0 - 87 : $0 - 48 }
  return stride(from: 0, to: d.count, by: 2).map { d[$0] << 4 | d[$0 + 1] }
}
func text<B: ContiguousBytes>(_ b: B) -> String {
  return b.withUnsafeBytes { $0.map { ($0 < 16 ? "0" : "") + String($0, radix: 16) }.joined() }
}
func upTo(_ n: Int, from: UInt8 = 0) -> [UInt8] { return (0..<n).map { from &+ UInt8(truncatingIfNeeded: $0) } }
var wrong = 0
func expect(_ what: String, _ got: String, _ want: String) {
  if got != want { print("cryptovectors: \(what): \(got), want \(want)"); wrong += 1 }
}
func expect(_ what: String, _ ok: Bool) { if !ok { print("cryptovectors: \(what)"); wrong += 1 } }
/// The error `body` ends with.
func failure<T>(_ body: () throws -> T) -> String { do { _ = try body(); return "none" } catch { return "\(error)" } }

func codes() throws {
  let message = Array("what do ya want for nothing?".utf8)
  expect("SHA256", text(HMAC<SHA256>.authenticationCode(for: message, using: SymmetricKey(data: upTo(20)))), "7beeb1e927027eb8d96e8f2c880461650cb768b277071e64bf01dd365cdf4a1a")
  expect("SHA384", text(HMAC<SHA384>.authenticationCode(for: message, using: SymmetricKey(data: upTo(200)))), "46804650ed802b963703b909887d57afcb0d97f6e56f1c108c55b6cc6e9f107c92f872d89b2cce41d391a7bbe01437d3")
  expect("SHA512", text(HMAC<SHA512>.authenticationCode(for: message, using: SymmetricKey(data: upTo(64)))), "a4e4293ad3d01934e3485a2e4b5d4d4b21eee4105f5774e35dafb3d53c6d885e47134b39a81705c0af381c23be19b9c7d63cd25fca21dcbddeb242210629f646")
  expect("Insecure.MD5", text(HMAC<Insecure.MD5>.authenticationCode(for: message, using: SymmetricKey(data: upTo(16)))), "23fa50bae947d41b3d81a814d68f9c9e")
  expect("Insecure.SHA1", text(HMAC<Insecure.SHA1>.authenticationCode(for: message, using: SymmetricKey(data: upTo(65)))), "e2c46fe6034444ba84368b8e6953f3c2d731d082")
  let key = SymmetricKey(data: upTo(20))
  var parts = HMAC<SHA256>(key: key)
  parts.update(data: message[..<9])
  let half = parts
  parts.update(data: message[9...])
  let code = parts.finalize()
  expect("in parts", code == HMAC<SHA256>.authenticationCode(for: message, using: key) && half.finalize() != code)
  expect("described", code.description, "HMAC with SHA256: 7beeb1e927027eb8d96e8f2c880461650cb768b277071e64bf01dd365cdf4a1a")
  expect("valid", HMAC<SHA256>.isValidAuthenticationCode(code, authenticating: message, using: key))
  expect("valid bytes", HMAC<SHA256>.isValidAuthenticationCode(Data(code), authenticating: message, using: key))
  expect("not valid", !HMAC<SHA256>.isValidAuthenticationCode(Data(code), authenticating: message.dropLast(), using: key))
  expect("too short", !HMAC<SHA256>.isValidAuthenticationCode(Data(code).dropLast(), authenticating: message, using: key))
  expect("sequence", Array(code).count == code.byteCount && Set([code, code]).count == 1 && code == Data(code))
  expect("digest and data", SHA256.hash(data: message) == Data(SHA256.hash(data: message)))

  let secret = SymmetricKey(data: [UInt8](repeating: 11, count: 22)), salt = Array("salt".utf8), info = Array("info".utf8)
  expect("HKDF SHA256/42", text(HKDF<SHA256>.deriveKey(inputKeyMaterial: secret, salt: salt, info: info, outputByteCount: 42)), "de7387f74207b9e97806df0a7b39f85da38fda14496545f9d0578f345b3ec9042016c93d09c35b255ea7")
  expect("HKDF SHA384/16", text(HKDF<SHA384>.deriveKey(inputKeyMaterial: secret, salt: salt, info: info, outputByteCount: 16)), "664ee88f1a7f64a837c7727c031f18ba")
  expect("HKDF SHA512/130", text(HKDF<SHA512>.deriveKey(inputKeyMaterial: secret, salt: salt, info: info, outputByteCount: 130)), "f68aca3a3afd2c6f291f1e9c481054553ce84a2353df2b62c2b90eafbe9ba2737b1745149c8cd4a1deee3afdbf30e8009c27eac5a56c1e63eb5c5336d4f739a019d5fc3e5810a1d664e035f6fb7317cb2c21b319b7df1f62dd6926d2e1a01475dc9e6c6d574191131c4c51b8a156f7ec31f83dc6b226f4562155e6e3927aa8c5d4d5")
  let prk = HKDF<SHA256>.extract(inputKeyMaterial: secret, salt: salt)
  expect("in two steps", HKDF<SHA256>.expand(pseudoRandomKey: prk, info: info, outputByteCount: 42)
    == HKDF<SHA256>.deriveKey(inputKeyMaterial: secret, salt: salt, info: info, outputByteCount: 42))
  // a shared secret is what two keys agree on
  let a = Curve25519.KeyAgreement.PrivateKey(), b = P256.KeyAgreement.PrivateKey(), c = P256.KeyAgreement.PrivateKey()
  let one = try b.sharedSecretFromKeyAgreement(with: c.publicKey), other = try c.sharedSecretFromKeyAgreement(with: b.publicKey)
  expect("agreed", one == other && one == Data(other.withUnsafeBytes { Array($0) }) && one.hashValue == other.hashValue)
  expect("different", try a.sharedSecretFromKeyAgreement(with: Curve25519.KeyAgreement.PrivateKey().publicKey) != one)
  expect("derived", one.hkdfDerivedSymmetricKey(using: SHA384.self, salt: salt, sharedInfo: info, outputByteCount: 40)
    == HKDF<SHA384>.deriveKey(inputKeyMaterial: SymmetricKey(data: other), salt: salt, info: info, outputByteCount: 40))
  let x = one.x963DerivedSymmetricKey(using: SHA256.self, sharedInfo: info, outputByteCount: 33)
  let z = other.withUnsafeBytes { Array($0) }
  expect("X9.63", text(x), text(Array(Data(SHA256.hash(data: z + [0, 0, 0, 1] + info)) + Data(SHA256.hash(data: z + [0, 0, 0, 2] + info)).prefix(1))))
}

func ciphers() throws {
  let key = SymmetricKey(data: upTo(32, from: 0x80)), nonce = try ChaChaPoly.Nonce(data: upTo(12, from: 7)), aad = Array("header".utf8)
  let sealed: [(Int, String)] = [
    (0, "fa51a0d53bbf24e02d74c99a17ff4a20"),
    (1, "ebf0e426d04637eaed5b934cec620cb14a"),
    (15, "ebc25452be7f9b7d711b339586c09e949d01101970524caf487739b52328e4"),
    (16, "ebc25452be7f9b7d711b339586c09ef408a9947843fe71a327cdbc983fa2355f"),
    (17, "ebc25452be7f9b7d711b339586c09ef47e6e7baf4171defb41809bd1cf69dfe0e8"),
    (63, "ebc25452be7f9b7d711b339586c09ef47ebbe9a8d1e8469794b7ad469be7e7d4ca14bec56d918fc8475ce9baa6f37eee9e5fb10baf67dac8232b04e6271293764001217beeb4e697490f7e690eb210"),
    (64, "ebc25452be7f9b7d711b339586c09ef47ebbe9a8d1e8469794b7ad469be7e7d4ca14bec56d918fc8475ce9baa6f37eee9e5fb10baf67dac8232b04e62712937a179ad02d757adb4dcdb959c78e449bcf"),
    (65, "ebc25452be7f9b7d711b339586c09ef47ebbe9a8d1e8469794b7ad469be7e7d4ca14bec56d918fc8475ce9baa6f37eee9e5fb10baf67dac8232b04e62712937abb2ae9345075f6b6c3f3f462e772a56ba9"),
    (300, "ebc25452be7f9b7d711b339586c09ef47ebbe9a8d1e8469794b7ad469be7e7d4ca14bec56d918fc8475ce9baa6f37eee9e5fb10baf67dac8232b04e62712937abb8e760edd78fdcd65712ec5a858e99d0828ce4aae2c6f25eb04f2489613da088df894d7080cf927b16a6451c2c2085fada19b14d10c4cd6fedec6a7ae4ac4631a442e8f9783e416c362373627fc7a437b8cc7f7a68d75b3ec853637c2adf57a67d1e3292a24e82061205a40212c1a3cad628e58d836e22f8e77c60268e0533ca6fcf3ce205615ce3737a9d36f03b0e0eb62782d754bd253f03a12a227c80f44dfefa0377bc802f208809ef17997f1e27bd854fd902677bc64753ffc1630d1e95088a9ed3bc224df256ec917a76149ddb5f83192a369df4557d7608fcfc634ce99b7694ad790e7c24506dd21a78e7dbef477ea4b5d1f32e3c1c89a17"),
  ]
  for (n, want) in sealed {
    let input = upTo(n)
    let box = try n % 2 == 1 ? ChaChaPoly.seal(input, using: key, nonce: nonce, authenticating: aad) : ChaChaPoly.seal(input, using: key, nonce: nonce)
    expect("ChaChaPoly \(n)", text(Array(box.ciphertext + box.tag)), want)
    let again = try ChaChaPoly.SealedBox(combined: box.combined)
    let opened = try n % 2 == 1 ? ChaChaPoly.open(again, using: key, authenticating: aad) : ChaChaPoly.open(again, using: key)
    expect("opened \(n)", Array(opened) == input && Array(again.nonce) == Array(nonce))
    var bytes = Array(box.combined)
    bytes[bytes.count - 1] ^= 1
    let bad = try ChaChaPoly.SealedBox(combined: bytes)
    expect("changed \(n)", failure { try ChaChaPoly.open(bad, using: key, authenticating: aad) }, "authenticationFailure")
  }
  expect("short box", failure { try ChaChaPoly.SealedBox(combined: upTo(27)) }, "incorrectParameterSize")
  expect("short key", failure { try ChaChaPoly.seal(upTo(3), using: SymmetricKey(size: .bits128)) }, "incorrectKeySize")
  expect("long nonce", failure { try ChaChaPoly.Nonce(data: upTo(13)) }, "incorrectParameterSize")
  expect("short AES box", failure { try AES.GCM.SealedBox(combined: upTo(27)) }, "incorrectParameterSize")
  let kept = SymmetricKey(data: upTo(32, from: 0x40))
  expect("wrapped 16", text(try AES.KeyWrap.wrap(kept, using: SymmetricKey(data: upTo(16)))), "7acfffb4dfb5fed3e305ee399b776500f766ebc400fcd2bbd4b83b4d279260d1c08304f8252efbd3")
  expect("wrapped 24", text(try AES.KeyWrap.wrap(kept, using: SymmetricKey(data: upTo(24)))), "5e50098d50eb2ef46f1ec95d3987b56a73e6a55e3ea4aface1078c4729f726b4dc40e2e0fc1f3eed")
  expect("wrapped 32", text(try AES.KeyWrap.wrap(kept, using: SymmetricKey(data: upTo(32)))), "bd2a276ae8c7464c7e8b396674ac6e0e9558c84c6009b3fa413cf06a67a200823e4d720df2419fa9")
  let kek = SymmetricKey(data: upTo(32)), wrapped = try AES.KeyWrap.wrap(kept, using: kek)
  expect("unwrapped", try AES.KeyWrap.unwrap(wrapped, using: kek) == kept)
  expect("wrong key", failure { try AES.KeyWrap.unwrap(wrapped, using: kept) }, "unwrapFailure")
}

struct Written { var raw, pkcs8, sec1, spki, compressed, signature, sec1PEM, pkcs8PEM, spkiPEM: String }
let written: [Written] = [
  Written(raw: "0000000000000000001234567890abcdef00000000000000000000000000004d",
          pkcs8: "308187020100301306072a8648ce3d020106082a8648ce3d030107046d306b02010104200000000000000000001234567890abcdef00000000000000000000000000004da144034200047fb3ba67348bb1af812b7b5de306274c5c9578ce1302c21038abf9672f8d2417f91d5eae8f02a4392050008aa9d0502c9ad9decd97f8abd04b8ae984fcb8ab50",
          sec1: "307702010104200000000000000000001234567890abcdef00000000000000000000000000004da00a06082a8648ce3d030107a144034200047fb3ba67348bb1af812b7b5de306274c5c9578ce1302c21038abf9672f8d2417f91d5eae8f02a4392050008aa9d0502c9ad9decd97f8abd04b8ae984fcb8ab50",
          spki: "3059301306072a8648ce3d020106082a8648ce3d030107034200047fb3ba67348bb1af812b7b5de306274c5c9578ce1302c21038abf9672f8d2417f91d5eae8f02a4392050008aa9d0502c9ad9decd97f8abd04b8ae984fcb8ab50",
          compressed: "027fb3ba67348bb1af812b7b5de306274c5c9578ce1302c21038abf9672f8d2417",
          signature: "304502210091c29b177009df314b9e202bd407d094f8b63d1d5ac88fa391e6baf392858e04022015433d8714c94f632e16d587c98f2585c1df036ba129873f1603436a461b98b6",
          sec1PEM: "-----BEGIN EC PRIVATE KEY-----\nMHcCAQEEIAAAAAAAAAAAABI0VniQq83vAAAAAAAAAAAAAAAAAABNoAoGCCqGSM49\nAwEHoUQDQgAEf7O6ZzSLsa+BK3td4wYnTFyVeM4TAsIQOKv5Zy+NJBf5HV6ujwKk\nOSBQAIqp0FAsmtnezZf4q9BLiumE/LirUA==\n-----END EC PRIVATE KEY-----\n",
          pkcs8PEM: "-----BEGIN PRIVATE KEY-----\nMIGHAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBG0wawIBAQQgAAAAAAAAAAAAEjRW\neJCrze8AAAAAAAAAAAAAAAAAAE2hRANCAAR/s7pnNIuxr4Ere13jBidMXJV4zhMC\nwhA4q/lnL40kF/kdXq6PAqQ5IFAAiqnQUCya2d7Nl/ir0EuK6YT8uKtQ\n-----END PRIVATE KEY-----",
          spkiPEM: "-----BEGIN PUBLIC KEY-----\nMFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEf7O6ZzSLsa+BK3td4wYnTFyVeM4T\nAsIQOKv5Zy+NJBf5HV6ujwKkOSBQAIqp0FAsmtnezZf4q9BLiumE/LirUA==\n-----END PUBLIC KEY-----"),
  Written(raw: "000000000000000000001000000000000000000000000000000000000000000000000000000000000000000000003039",
          pkcs8: "3081b6020100301006072a8648ce3d020106052b8104002204819e30819b0201010430000000000000000000001000000000000000000000000000000000000000000000000000000000000000000000003039a1640362000429a08abe3a83dc053219025270dd020d9c28877dcf254ef106398c7f0d01cdf0bb83c7fb7a54fa4e826d47e076f6ec76f6c20d82010a122389d31c949676f8b123c9d7a210e84852730a33e919c7065be2f8f9a5863ae69e63927cbcefc013a3",
          sec1: "3081a40201010430000000000000000000001000000000000000000000000000000000000000000000000000000000000000000000003039a00706052b81040022a1640362000429a08abe3a83dc053219025270dd020d9c28877dcf254ef106398c7f0d01cdf0bb83c7fb7a54fa4e826d47e076f6ec76f6c20d82010a122389d31c949676f8b123c9d7a210e84852730a33e919c7065be2f8f9a5863ae69e63927cbcefc013a3",
          spki: "3076301006072a8648ce3d020106052b810400220362000429a08abe3a83dc053219025270dd020d9c28877dcf254ef106398c7f0d01cdf0bb83c7fb7a54fa4e826d47e076f6ec76f6c20d82010a122389d31c949676f8b123c9d7a210e84852730a33e919c7065be2f8f9a5863ae69e63927cbcefc013a3",
          compressed: "0329a08abe3a83dc053219025270dd020d9c28877dcf254ef106398c7f0d01cdf0bb83c7fb7a54fa4e826d47e076f6ec76",
          signature: "3066023100b45f579ff271524c2892e290c9c9aa72a77ca792d98cea60a8a3ec7a20feeac2aad3d0544fd9cb0d14db4a12d1a9a370023100a0250d8d18326aeb2c79fc47b1d6347e80d46e0c09c21ace856173c0d5e5b98182c44e24c180f3a4d6fff8c3bd57a8e7",
          sec1PEM: "-----BEGIN EC PRIVATE KEY-----\nMIGkAgEBBDAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA\nAAAAAAAAMDmgBwYFK4EEACKhZANiAAQpoIq+OoPcBTIZAlJw3QINnCiHfc8lTvEG\nOYx/DQHN8LuDx/t6VPpOgm1H4Hb27Hb2wg2CAQoSI4nTHJSWdvixI8nXohDoSFJz\nCjPpGccGW+L4+aWGOuaeY5J8vO/AE6M=\n-----END EC PRIVATE KEY-----\n",
          pkcs8PEM: "-----BEGIN PRIVATE KEY-----\nMIG2AgEAMBAGByqGSM49AgEGBSuBBAAiBIGeMIGbAgEBBDAAAAAAAAAAAAAAEAAA\nAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAMDmhZANiAAQpoIq+OoPc\nBTIZAlJw3QINnCiHfc8lTvEGOYx/DQHN8LuDx/t6VPpOgm1H4Hb27Hb2wg2CAQoS\nI4nTHJSWdvixI8nXohDoSFJzCjPpGccGW+L4+aWGOuaeY5J8vO/AE6M=\n-----END PRIVATE KEY-----",
          spkiPEM: "-----BEGIN PUBLIC KEY-----\nMHYwEAYHKoZIzj0CAQYFK4EEACIDYgAEKaCKvjqD3AUyGQJScN0CDZwoh33PJU7x\nBjmMfw0BzfC7g8f7elT6ToJtR+B29ux29sINggEKEiOJ0xyUlnb4sSPJ16IQ6EhS\ncwoz6RnHBlvi+PmlhjrmnmOSfLzvwBOj\n-----END PUBLIC KEY-----"),
  Written(raw: "00000010000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000003ade68b1",
          pkcs8: "3081ee020100301006072a8648ce3d020106052b810400230481d63081d3020101044200000010000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000003ade68b1a1818903818600040151aa3eeb6cbca392c25bba06ea1aef78e70de7b9629e3212a1b2ed694e4bc2dd606c6c0f0c45bb636bbe916d68e9f8a709ab293f01daa7d148b5e3dd0dcbd2e2d5008a409789172cff64b3eee26054f03334360a0d0cce9bced98f74838d879faae786db8b3d467b92db02d24165e4742d71fbb6b521a599491a825bcc1f5494bc7153",
          sec1: "3081dc020101044200000010000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000003ade68b1a00706052b81040023a1818903818600040151aa3eeb6cbca392c25bba06ea1aef78e70de7b9629e3212a1b2ed694e4bc2dd606c6c0f0c45bb636bbe916d68e9f8a709ab293f01daa7d148b5e3dd0dcbd2e2d5008a409789172cff64b3eee26054f03334360a0d0cce9bced98f74838d879faae786db8b3d467b92db02d24165e4742d71fbb6b521a599491a825bcc1f5494bc7153",
          spki: "30819b301006072a8648ce3d020106052b8104002303818600040151aa3eeb6cbca392c25bba06ea1aef78e70de7b9629e3212a1b2ed694e4bc2dd606c6c0f0c45bb636bbe916d68e9f8a709ab293f01daa7d148b5e3dd0dcbd2e2d5008a409789172cff64b3eee26054f03334360a0d0cce9bced98f74838d879faae786db8b3d467b92db02d24165e4742d71fbb6b521a599491a825bcc1f5494bc7153",
          compressed: "030151aa3eeb6cbca392c25bba06ea1aef78e70de7b9629e3212a1b2ed694e4bc2dd606c6c0f0c45bb636bbe916d68e9f8a709ab293f01daa7d148b5e3dd0dcbd2e2d5",
          signature: "3081880242008b45097f95c94eb22a4e8e1999b821053cd8480c847cc63fe10e2d4bade82f7cc3e828cceb22b4dd3fcd65a7d6ce72470c1cd04901c5139da3ddb3bce5334b623e024201475bd5a2421934de32ee8a2ac9ee2df6fe29128f6ae4bd0cae107dd0b69a3bddb3746b4aa65b6aeb892f044c89bc3efb84da2493918637ada0c1069c87fc5a987e",
          sec1PEM: "-----BEGIN EC PRIVATE KEY-----\nMIHcAgEBBEIAAAAQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA\nAAAAAAAAAAAAAAAAAAAAAAAAAAAAADreaLGgBwYFK4EEACOhgYkDgYYABAFRqj7r\nbLyjksJbugbqGu945w3nuWKeMhKhsu1pTkvC3WBsbA8MRbtja76RbWjp+KcJqyk/\nAdqn0Ui1490Ny9Li1QCKQJeJFyz/ZLPu4mBU8DM0NgoNDM6bztmPdIONh5+q54bb\niz1Ge5LbAtJBZeR0LXH7trUhpZlJGoJbzB9UlLxxUw==\n-----END EC PRIVATE KEY-----\n",
          pkcs8PEM: "-----BEGIN PRIVATE KEY-----\nMIHuAgEAMBAGByqGSM49AgEGBSuBBAAjBIHWMIHTAgEBBEIAAAAQAAAAAAAAAAAA\nAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA\nADreaLGhgYkDgYYABAFRqj7rbLyjksJbugbqGu945w3nuWKeMhKhsu1pTkvC3WBs\nbA8MRbtja76RbWjp+KcJqyk/Adqn0Ui1490Ny9Li1QCKQJeJFyz/ZLPu4mBU8DM0\nNgoNDM6bztmPdIONh5+q54bbiz1Ge5LbAtJBZeR0LXH7trUhpZlJGoJbzB9UlLxx\nUw==\n-----END PRIVATE KEY-----",
          spkiPEM: "-----BEGIN PUBLIC KEY-----\nMIGbMBAGByqGSM49AgEGBSuBBAAjA4GGAAQBUao+62y8o5LCW7oG6hrveOcN57li\nnjISobLtaU5Lwt1gbGwPDEW7Y2u+kW1o6finCaspPwHap9FItePdDcvS4tUAikCX\niRcs/2Sz7uJgVPAzNDYKDQzOm87Zj3SDjYefqueG24s9RnuS2wLSQWXkdC1x+7a1\nIaWZSRqCW8wfVJS8cVM=\n-----END PUBLIC KEY-----"),
]

func formatsP256(_ w: Written) throws {
  let key = try P256.Signing.PrivateKey(rawRepresentation: hex(w.raw)), pub = key.publicKey
  expect("P256 private", text(key.derRepresentation), w.pkcs8)
  expect("P256 private text", key.pemRepresentation, w.pkcs8PEM)
  expect("P256 public", text(pub.derRepresentation), w.spki)
  expect("P256 public text", pub.pemRepresentation, w.spkiPEM)
  expect("P256 compressed", text(pub.compressedRepresentation), w.compressed)
  for der in [w.pkcs8, w.sec1] { expect("P256 read", text(try P256.Signing.PrivateKey(derRepresentation: hex(der)).rawRepresentation), w.raw) }
  for pem in [w.pkcs8PEM, w.sec1PEM] { expect("P256 read text", text(try P256.KeyAgreement.PrivateKey(pemRepresentation: pem).rawRepresentation), w.raw) }
  let same = [try P256.Signing.PublicKey(derRepresentation: hex(w.spki)), try P256.Signing.PublicKey(pemRepresentation: w.spkiPEM),
              try P256.Signing.PublicKey(compressedRepresentation: hex(w.compressed))]
  expect("P256 same point", same.allSatisfy { $0.rawRepresentation == pub.rawRepresentation })
  expect("P256 x9.63", text(try P256.Signing.PrivateKey(x963Representation: key.x963Representation).rawRepresentation), w.raw)
  expect("P256 x9.63 length", key.x963Representation.count == 3 * 32 + 1)
  let signature = try P256.Signing.ECDSASignature(derRepresentation: hex(w.signature))
  expect("P256 signed elsewhere", pub.isValidSignature(signature, for: Array("signed by OpenSSL".utf8)))
  expect("P256 signature", text(signature.derRepresentation), w.signature)
  for _ in 0..<6 {
    let fresh = P256.KeyAgreement.PrivateKey(compactRepresentable: true).publicKey
    let x = fresh.compactRepresentation
    expect("P256 compact", try x != nil && P256.KeyAgreement.PublicKey(compactRepresentation: x!).rawRepresentation == fresh.rawRepresentation)
    let any = P256.KeyAgreement.PrivateKey(compactRepresentable: false).publicKey
    expect("P256 any", try P256.KeyAgreement.PublicKey(compressedRepresentation: any.compressedRepresentation).rawRepresentation == any.rawRepresentation)
  }
  for i in [0, 1, 4, 12, hex(w.pkcs8).count - 1] {
    expect("P256 cut at \(i)", failure { try P256.Signing.PrivateKey(derRepresentation: hex(w.pkcs8)[..<i]) } != "none")
  }
}

func formatsP384(_ w: Written) throws {
  let key = try P384.Signing.PrivateKey(rawRepresentation: hex(w.raw)), pub = key.publicKey
  expect("P384 private", text(key.derRepresentation), w.pkcs8)
  expect("P384 private text", key.pemRepresentation, w.pkcs8PEM)
  expect("P384 public", text(pub.derRepresentation), w.spki)
  expect("P384 public text", pub.pemRepresentation, w.spkiPEM)
  expect("P384 compressed", text(pub.compressedRepresentation), w.compressed)
  for der in [w.pkcs8, w.sec1] { expect("P384 read", text(try P384.Signing.PrivateKey(derRepresentation: hex(der)).rawRepresentation), w.raw) }
  for pem in [w.pkcs8PEM, w.sec1PEM] { expect("P384 read text", text(try P384.KeyAgreement.PrivateKey(pemRepresentation: pem).rawRepresentation), w.raw) }
  let same = [try P384.Signing.PublicKey(derRepresentation: hex(w.spki)), try P384.Signing.PublicKey(pemRepresentation: w.spkiPEM),
              try P384.Signing.PublicKey(compressedRepresentation: hex(w.compressed))]
  expect("P384 same point", same.allSatisfy { $0.rawRepresentation == pub.rawRepresentation })
  expect("P384 x9.63", text(try P384.Signing.PrivateKey(x963Representation: key.x963Representation).rawRepresentation), w.raw)
  expect("P384 x9.63 length", key.x963Representation.count == 3 * 48 + 1)
  let signature = try P384.Signing.ECDSASignature(derRepresentation: hex(w.signature))
  expect("P384 signed elsewhere", pub.isValidSignature(signature, for: Array("signed by OpenSSL".utf8)))
  expect("P384 signature", text(signature.derRepresentation), w.signature)
  for _ in 0..<6 {
    let fresh = P384.KeyAgreement.PrivateKey(compactRepresentable: true).publicKey
    let x = fresh.compactRepresentation
    expect("P384 compact", try x != nil && P384.KeyAgreement.PublicKey(compactRepresentation: x!).rawRepresentation == fresh.rawRepresentation)
    let any = P384.KeyAgreement.PrivateKey(compactRepresentable: false).publicKey
    expect("P384 any", try P384.KeyAgreement.PublicKey(compressedRepresentation: any.compressedRepresentation).rawRepresentation == any.rawRepresentation)
  }
  for i in [0, 1, 4, 12, hex(w.pkcs8).count - 1] {
    expect("P384 cut at \(i)", failure { try P384.Signing.PrivateKey(derRepresentation: hex(w.pkcs8)[..<i]) } != "none")
  }
}

func formatsP521(_ w: Written) throws {
  let key = try P521.Signing.PrivateKey(rawRepresentation: hex(w.raw)), pub = key.publicKey
  expect("P521 private", text(key.derRepresentation), w.pkcs8)
  expect("P521 private text", key.pemRepresentation, w.pkcs8PEM)
  expect("P521 public", text(pub.derRepresentation), w.spki)
  expect("P521 public text", pub.pemRepresentation, w.spkiPEM)
  expect("P521 compressed", text(pub.compressedRepresentation), w.compressed)
  for der in [w.pkcs8, w.sec1] { expect("P521 read", text(try P521.Signing.PrivateKey(derRepresentation: hex(der)).rawRepresentation), w.raw) }
  for pem in [w.pkcs8PEM, w.sec1PEM] { expect("P521 read text", text(try P521.KeyAgreement.PrivateKey(pemRepresentation: pem).rawRepresentation), w.raw) }
  let same = [try P521.Signing.PublicKey(derRepresentation: hex(w.spki)), try P521.Signing.PublicKey(pemRepresentation: w.spkiPEM),
              try P521.Signing.PublicKey(compressedRepresentation: hex(w.compressed))]
  expect("P521 same point", same.allSatisfy { $0.rawRepresentation == pub.rawRepresentation })
  expect("P521 x9.63", text(try P521.Signing.PrivateKey(x963Representation: key.x963Representation).rawRepresentation), w.raw)
  expect("P521 x9.63 length", key.x963Representation.count == 3 * 66 + 1)
  let signature = try P521.Signing.ECDSASignature(derRepresentation: hex(w.signature))
  expect("P521 signed elsewhere", pub.isValidSignature(signature, for: Array("signed by OpenSSL".utf8)))
  expect("P521 signature", text(signature.derRepresentation), w.signature)
  for _ in 0..<6 {
    let fresh = P521.KeyAgreement.PrivateKey(compactRepresentable: true).publicKey
    let x = fresh.compactRepresentation
    expect("P521 compact", try x != nil && P521.KeyAgreement.PublicKey(compactRepresentation: x!).rawRepresentation == fresh.rawRepresentation)
    let any = P521.KeyAgreement.PrivateKey(compactRepresentable: false).publicKey
    expect("P521 any", try P521.KeyAgreement.PublicKey(compressedRepresentation: any.compressedRepresentation).rawRepresentation == any.rawRepresentation)
  }
  for i in [0, 1, 4, 12, hex(w.pkcs8).count - 1] {
    expect("P521 cut at \(i)", failure { try P521.Signing.PrivateKey(derRepresentation: hex(w.pkcs8)[..<i]) } != "none")
  }
}

/// RFC 9180's values: the suite and mode, then the inputs, two messages and an exported secret.
let vectors: [[String]] = [
  ["Curve25519_HKDF_SHA256", "HKDF_SHA256", "AES_GCM_128", "0", "4f6465206f6e2061204772656369616e2055726e", "4612c550263fc8ad58375df3f557aac531d26850903e55a9f23f21d8534e8ac8", "37fda3567bdbd628e88668c3c8d7e97d1d1253b6d4ea6d44c150f741f1bf4431", "", "", "", "436f756e742d30", "f938558b5d72f1a23810b4be2ab4f84331acc02fc97babc53a52ae8218a355a96d8770ac83d07bea87e13c512a", "436f756e742d31", "af2d7e9ac9ae7e270f46ba1f975be53c09f8d875bdc8535458c2494e8a6eab251c03d0c22a56b8ca42c2063b84", "4265617574792069732074727574682c20747275746820626561757479", "00", "32", "2e8f0b54673c7029649d4eb9d5e33bf1872cf76d623ff164ac185da9e88c21a5"],
  ["Curve25519_HKDF_SHA256", "HKDF_SHA512", "chaChaPoly", "1", "4f6465206f6e2061204772656369616e2055726e", "408882e1f5e554b270a1174ec38e6c647ad1394a408ebafc228c0410dbf98a24", "bc441a64a700843a8efd5cd574c20e9909c3a2ff7d35e260f9328cbb8e555d56", "", "0247fd33b913760fa1fa51e1892d9f307fbe65eb171e8132c2af18555a738b82", "456e6e796e20447572696e206172616e204d6f726961", "436f756e742d30", "65a46e483d921343f20cba85da69976b2e0e52f450db7919f7796604977d6708d884a40d5e4fd5b820211264aa", "436f756e742d31", "02019423af9256981bc0a8a7675494efee2244faa2be5b572d9470e451ea3f831e2c08cd47bfc78d6d1f11cfb1", "4265617574792069732074727574682c20747275746820626561757479", "00", "32", "ea0c03bea28f6a22f5c93c52a999fdbd386572920a2838304e987d6f930d5fa4"],
  ["Curve25519_HKDF_SHA256", "HKDF_SHA256", "AES_GCM_256", "2", "4f6465206f6e2061204772656369616e2055726e", "47f1eee3670dfaaf27c30a83d06ee9f257af174727c17b35328ef730dfc1cd81", "9e59f4b1fa5c876f684765290c34e51145894cc4f244342b9fb1a4bdfd8bb426", "4a91c3d0893433f5e31a79fc520f885527a1bc60bf2b0c72693dd7f0b2e41a5a", "", "", "436f756e742d30", "10b964283ac2cc0bdc4c85ab617291b446bf3832e9359b2c3a0facc50ea75a3c1afd08aeaacd6041d02eb560ec", "436f756e742d31", "83b24287a5ac672289ccebf5ec303d3c0a85bc60bb7a748014d85179b51c7552ca93a70817ee3140442f92e23b", "4265617574792069732074727574682c20747275746820626561757479", "00", "32", "51f60f1d4505688a1aca99c9b789e44f38a5bfa177a6b4660ff57114bf50c6be"],
  ["Curve25519_HKDF_SHA256", "HKDF_SHA512", "exportOnly", "3", "4f6465206f6e2061204772656369616e2055726e", "e37c2a39eef41660b611bd807510452fe2f6e44e56260419be372a09f356818e", "6a36791cf5ff1dda9df3fb6515b41febd56fa722a839b9b9343a8e38698a1740", "8b379ee6d1a8388c78ad9dae16deed3268ceb6377dfc18048ccbe70517e2ca28", "0247fd33b913760fa1fa51e1892d9f307fbe65eb171e8132c2af18555a738b82", "456e6e796e20447572696e206172616e204d6f726961", "", "", "", "", "", "00", "32", "cb1668b42bf15013968642317bd5f7e624ac5ba3e53e390e79841b26b7cb3a7e"],
  ["P256_HKDF_SHA256", "HKDF_SHA256", "AES_GCM_128", "1", "4f6465206f6e2061204772656369616e2055726e", "438d8bcef33b89e0e9ae5eb0957c353c25a94584b0dd59c991372a75b43cb661", "04305d35563527bce037773d79a13deabed0e8e7cde61eecee403496959e89e4d0ca701726696d1485137ccb5341b3c1c7aaee90a4a02449725e744b1193b53b5f", "", "0247fd33b913760fa1fa51e1892d9f307fbe65eb171e8132c2af18555a738b82", "456e6e796e20447572696e206172616e204d6f726961", "436f756e742d30", "90c4deb5b75318530194e4bb62f890b019b1397bbf9d0d6eb918890e1fb2be1ac2603193b60a49c2126b75d0eb", "436f756e742d31", "9e223384a3620f4a75b5a52f546b7262d8826dea18db5a365feb8b997180b22d72dc1287f7089a1073a7102c27", "4265617574792069732074727574682c20747275746820626561757479", "00", "32", "4517eaede0669b16aac7c92d5762dd459c301fa10e02237cd5aeb9be969430c4"],
  ["P256_HKDF_SHA256", "HKDF_SHA512", "chaChaPoly", "2", "4f6465206f6e2061204772656369616e2055726e", "fa7e84221081c521fcae967681ec5e3f657306e846c926379024f34b07d41ae1", "049fafd3c13356c526754bf9ac57d2875fb04814ff0feb446b1fd6dcf0bbd99c99bd2a362ac625e10659e199336f906acd7e42955f907f8ec80941d9cd76e009f7", "041863c08ca8b01735bb2514f4f38ab8e505873b2f2a706a1b8b76cba95c1589f67618688bea6b5f2cb001f0d4cee7deb72f4102b8bb0095a3a466a65817c5d4f1", "", "", "436f756e742d30", "b5ff8ee759239c6fa1810740c971bc35c708bc02901a0629e7bcbc4d69754629229cfb9fe95e70b8a82430ba6d", "436f756e742d31", "9d773536b918214682b85828ac1feafa941e944668021f95f5ae20e19cf4949b86d94292def9004f513ea300eb", "4265617574792069732074727574682c20747275746820626561757479", "00", "32", "5ba3aea5722326c8248c05daa29e8d8256d664df57f864e7611e4484ede51dde"],
  ["P256_HKDF_SHA256", "HKDF_SHA256", "AES_GCM_256", "3", "4f6465206f6e2061204772656369616e2055726e", "711abbbfd2c99aca70eb0f4f057c8bc1d32dfe09409a2d28a8d74da3b85e604d", "04060c9ead3a3787e8e84cfe055a5211c11fc228e661aee80dbe9b0daa76f3915e2a8084284618ff1c18b0cd4af90a6a2f901a09df7b1ba88957b4101c9391607c", "048387ea40e9944a81e20ae3b8efe7abb3f5b89b1560179f55a8ea40b56a0341c9ef414590f4f9bf1f33a21d6f860c4d428ec2e6309f8bf1ee1816bb5746391491", "0247fd33b913760fa1fa51e1892d9f307fbe65eb171e8132c2af18555a738b82", "456e6e796e20447572696e206172616e204d6f726961", "436f756e742d30", "9b575da82843bf4561f9ba910e533d6991705e4abda231f62b6a3659ce2cdce44fc1240271727a58edc27f4c8d", "436f756e742d31", "7c71aebef72cbd8023d9eab822893772bf5926d5ef0d27c58a30441e676b941bc465a6c3b63a1964abe3c95bc9", "4265617574792069732074727574682c20747275746820626561757479", "00", "32", "8a005f4b798cee5bfa96f290fb4ab96175a8b1fb73ef464a584c14ae21bc0b3c"],
  ["P256_HKDF_SHA256", "HKDF_SHA512", "exportOnly", "0", "4f6465206f6e2061204772656369616e2055726e", "9d34abe85f6da91b286fbbcfbd12c64402de3d7f63819e6c613037746b4eae6b", "04f910248e120076be2a4c93428ac0c8a6b89621cfef19f0f9e113d835cf39d5feabbf6d26444ebbb49c991ec22338ade3a5edff35a929be67c4e5f33dcff96706", "", "", "", "", "", "", "", "", "00", "32", "ac33b65026173b1de18709f63f910a143288cdaed665545b2d605201da78035e"],
  ["P521_HKDF_SHA512", "HKDF_SHA256", "AES_GCM_128", "0", "4f6465206f6e2061204772656369616e2055726e", "009227b4b91cf1eb6eecb6c0c0bae93a272d24e11c63bd4c34a581c49f9c3ca01c16bbd32a0a1fac22784f2ae985c85f183baad103b2d02aee787179dfc1a94fea11", "0400bec215e31718cd2eff5ba61d55d062d723527ec2029d7679a9c867d5c68219c9b217a9d7f78562dc0af3242fef35d1d6f4a28ee75f0d4b31bc918937b559b70762004c4fd6ad7373db7e31da8735fbd6171bbdcfa770211420682c760a40a482cc24f4125edbea9cb31fe71d5d796cfe788dc408857697a52fef711fb921fa7c385218", "", "", "", "436f756e742d30", "025404c525808e9087ae0f62204c31076cf5d6473f5d9b4e437e03c84158497341d2c941e8b94c8050190c8947", "436f756e742d31", "baa7be6815ec13a92839df33b80ad932862be27675f9da3b6c303a4459c6b9aa472c5bdbbf7f4caece10a0c664", "4265617574792069732074727574682c20747275746820626561757479", "00", "32", "befb79721b20a53fdccd9af50e8f7e823dd3516a68c4357145b94412e96a2326"],
  ["P521_HKDF_SHA512", "HKDF_SHA512", "chaChaPoly", "1", "4f6465206f6e2061204772656369616e2055726e", "00fd82ee56c24eb02563aa1a5a4e082687f4dd2b6e5696255025cb688fccc81a673035060982e0269b68d80ff1dc7cdc2f5b15e2db20dc59bc0d4810efd35e963acb", "040073046b12656d7bdbf4ddf4f38f6f657861793f26f61fb5ce68798b8dab3ca239e4717ad4e76b807970f0bd353224ff48075415f41af17bb2a6845f47cb239d1dee001e311f82795bc49f5df716d2a38251cd2b9e9eb5e310f9078ff75a7f0615332571ec2a6d26e92a75988bf28b60f1a197dbfe06f26250666f04ed163207934142ab", "", "0247fd33b913760fa1fa51e1892d9f307fbe65eb171e8132c2af18555a738b82", "456e6e796e20447572696e206172616e204d6f726961", "436f756e742d30", "268e957e2b55b77a1737826c1164f1bf157c237a12f6a08354b8860529aff59be21b1940f729a38dcaa6a2083c", "436f756e742d31", "11c8e6dc7981913ddbd8e773b5acd0f9dee51f66845aea38ab8d890f5ec139719cbfa154b7b02d10b895fefdf5", "4265617574792069732074727574682c20747275746820626561757479", "00", "32", "740772bfa151260eb96de2cdf303231bbbf98a4c8676eb42a6619eb929ac1f61"],
  ["P521_HKDF_SHA512", "HKDF_SHA256", "AES_GCM_256", "2", "4f6465206f6e2061204772656369616e2055726e", "01af4ca8764d37e42d76ef87d8565669fe2e7a133b8e443d122153ecf9f2bc98a4c0a93d6c0e6c267d9e1f9702bfc4ae5cd07b8357709c0af85f6276284324552aa0", "0401c0407cd50c52d85dfc2da79838d2f6cc0edbe573db15bc3d459e16a7255feee1091be59d07bd41a1c1f2114ffc53767dc32c83d51dc00d7dafef0e93f0e96eba2100bc0ad8614d5cd5021e0fad6dbeb713e65045bca5cbc2332751580a25ee906da9c5ab9b83fee5c07121cd57b8f5a9b667911ef8c5c68f4b6f5f8c463a3fbd754ebc", "0401a6880df48ddfcef6dbc01073efdb0d4951983f8adbf949f9271a3b09a5fa417fb226b3f4dde9f22745f918c815d36bb88e8dd2eef35535cecad8769fc77f1dbca501bac4e3c599518cfafa9310c4ffc2b518d2ba2a0c72554ab7ca2929fa58b2eae7c83fd67f36149d78442c8c060433ab71320ff326f3edb8a07eb8599063fa45c605", "", "", "436f756e742d30", "70f68b3482bc302bce585df7d3d7373dff6566242e943e9c56349f7f8197d7823fbbfb77db69007dfb09024ddb", "436f756e742d31", "bec3bbc930b16bdc26dddb69a6d9c4b0416c7d8aebfeef3ec502f465ea1ba29c3791aecae4f7e492b29f93f6ed", "4265617574792069732074727574682c20747275746820626561757479", "00", "32", "5e03be4f78e88b99aacfd04856a960412365712052f248b51bca733ab51a01d9"],
  ["P521_HKDF_SHA512", "HKDF_SHA512", "exportOnly", "3", "4f6465206f6e2061204772656369616e2055726e", "01d1d2915dc251253282c2565d8c3d74422f7027efdbfbfb07fd613b6ae435e30fe2b0822148ad01c69389299a93744e6401e01f4037f24d6a4d9eaf63215c51bd2e", "0400560f8301fae25fe7bdb385e37783f3454b9d19fc9dd974724c04a7d563f7149dc84c8f671a6b36bcce244b7937004c07bb0db28c4054c0be0e53553a2deefed3f001d69428f495ee8f1da8052a8d6984a33c0c9cb03e59118c86080e8e50a5ca384ca7f7ea63e75067a90977711649b031b10e2df034a042327586db6bf2d5b9cabcb4", "04011f21e2b7d52ab73dba6c1f77700ffe018476bec4c9970a20680eb7ab807e95ac9bbd3d4ef04b83cba6cdda780d0f9e4d9e9028ae1463c186ac0bc05d7064ace8090110e0f03a363b03ae50a4888de6050beb40b5a08ca6a57afb0214806c7f5ebd8758ebdbab8d8265b126b161bea50726d7e123526d93fbb41ac9d1c3755763f4fff0", "0247fd33b913760fa1fa51e1892d9f307fbe65eb171e8132c2af18555a738b82", "456e6e796e20447572696e206172616e204d6f726961", "", "", "", "", "", "00", "32", "99a2620009035671574c269caa9d509494e90fbff45469a2dad264f2a285fd40"],
]
func hybrid<SK: HPKEDiffieHellmanPrivateKey>(_ v: [String], _ suite: HPKE.Ciphersuite, _ sk: SK, _ own: SK) throws {
  let info = Data(hex(v[4])), enc = Data(hex(v[6])), psk = SymmetricKey(data: hex(v[8])), id = Data(hex(v[9]))
  let sender = v[7].isEmpty ? nil : try SK.PublicKey(Data(hex(v[7])), kem: suite.kem)
  func recipient(_ enc: Data, _ sender: SK.PublicKey?) throws -> HPKE.Recipient {
    switch v[3] {
    case "0": return try HPKE.Recipient(privateKey: sk, ciphersuite: suite, info: info, encapsulatedKey: enc)
    case "1": return try HPKE.Recipient(privateKey: sk, ciphersuite: suite, info: info, encapsulatedKey: enc, presharedKey: psk, presharedKeyIdentifier: id)
    case "2": return try HPKE.Recipient(privateKey: sk, ciphersuite: suite, info: info, encapsulatedKey: enc, authenticatedBy: sender!)
    default: return try HPKE.Recipient(privateKey: sk, ciphersuite: suite, info: info, encapsulatedKey: enc, authenticatedBy: sender!, presharedKey: psk, presharedKeyIdentifier: id)
    }
  }
  let name = v[..<4].joined(separator: " ")
  var r = try recipient(enc, sender)
  expect(name + " exported", text(try r.exportSecret(context: hex(v[15]), outputByteCount: Int(v[16])!)), v[17])
  // a sender of ours, to the same key
  var s: HPKE.Sender
  switch v[3] {
  case "0": s = try HPKE.Sender(recipientKey: sk.publicKey, ciphersuite: suite, info: info)
  case "1": s = try HPKE.Sender(recipientKey: sk.publicKey, ciphersuite: suite, info: info, presharedKey: psk, presharedKeyIdentifier: id)
  case "2": s = try HPKE.Sender(recipientKey: sk.publicKey, ciphersuite: suite, info: info, authenticatedBy: own)
  default: s = try HPKE.Sender(recipientKey: sk.publicKey, ciphersuite: suite, info: info, authenticatedBy: own, presharedKey: psk, presharedKeyIdentifier: id)
  }
  var mine = try recipient(s.encapsulatedKey, own.publicKey)
  expect(name + " both export", try s.exportSecret(context: info, outputByteCount: 70) == mine.exportSecret(context: info, outputByteCount: 70))
  if v[2] == "exportOnly" {
    expect(name, failure { try s.seal(info) }, "exportOnlyMode")
    return
  }
  expect(name + " first", text(try r.open(hex(v[11]), authenticating: hex(v[10]))), v[14])
  expect(name + " tampered", failure { try r.open(hex(v[13]), authenticating: hex(v[10])) }, "authenticationFailure")
  expect(name + " second", text(try r.open(hex(v[13]), authenticating: hex(v[12]))), v[14])
  for i in 0..<3 {
    let message = upTo(i * 40)
    expect(name + " ours \(i)", try Array(mine.open(s.seal(message, authenticating: info), authenticating: info)) == message)
  }
}

@_silgen_name("swl_cryptovectors_all") public func cryptoVectors() -> Int {
  do {
    try codes()
    try ciphers()
    try formatsP256(written[0])
    try formatsP384(written[1])
    try formatsP521(written[2])
    for v in vectors {
      let kdf: HPKE.KDF = v[1] == "HKDF_SHA256" ? .HKDF_SHA256 : v[1] == "HKDF_SHA384" ? .HKDF_SHA384 : .HKDF_SHA512
      let aead: HPKE.AEAD = v[2] == "AES_GCM_128" ? .AES_GCM_128 : v[2] == "AES_GCM_256" ? .AES_GCM_256 : v[2] == "chaChaPoly" ? .chaChaPoly : .exportOnly
      switch v[0] {
      case "Curve25519_HKDF_SHA256":
        try hybrid(v, HPKE.Ciphersuite(kem: .Curve25519_HKDF_SHA256, kdf: kdf, aead: aead),
                   Curve25519.KeyAgreement.PrivateKey(rawRepresentation: hex(v[5])), Curve25519.KeyAgreement.PrivateKey())
      case "P256_HKDF_SHA256":
        try hybrid(v, HPKE.Ciphersuite(kem: .P256_HKDF_SHA256, kdf: kdf, aead: aead),
                   P256.KeyAgreement.PrivateKey(rawRepresentation: hex(v[5])), P256.KeyAgreement.PrivateKey())
      default:
        try hybrid(v, HPKE.Ciphersuite(kem: .P521_HKDF_SHA512, kdf: kdf, aead: aead),
                   P521.KeyAgreement.PrivateKey(rawRepresentation: hex(v[5])), P521.KeyAgreement.PrivateKey())
      }
    }
    let k = P384.KeyAgreement.PrivateKey()
    var s = try HPKE.Sender(recipientKey: k.publicKey, ciphersuite: .P384_SHA384_AES_GCM_256, info: Data([1]))
    var r = try HPKE.Recipient(privateKey: k, ciphersuite: .P384_SHA384_AES_GCM_256, info: Data([1]), encapsulatedKey: s.encapsulatedKey)
    expect("P384 hybrid", try Array(r.open(s.seal([1, 2, 3] as [UInt8]))) == [1, 2, 3])
    expect("wrong suite", failure { try HPKE.Sender(recipientKey: k.publicKey, ciphersuite: .Curve25519_SHA256_ChachaPoly, info: Data()) }, "inconsistentCiphersuiteAndKey")
  } catch {
    print("cryptovectors: threw \(error)")
    wrong += 1
  }
  return wrong
}

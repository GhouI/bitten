// Error.localizedDescription as macOS writes it: a LocalizedError's
// errorDescription, an NSError's NSLocalizedDescriptionKey, the system's
// messages for Cocoa and URL errors, and "The operation couldn’t be
// completed. (Domain error N.)" otherwise (curly apostrophe; Linux's
// swift-foundation writes "could not", so these are hand-written).
import Foundation

enum ErrDescError: Error { case first, second(Int) }
struct ErrDescLocalized: LocalizedError { var errorDescription: String? { return "Something failed" } }
struct ErrDescPlain: Error {}

@_silgen_name("swl_errdesc_all") public func errDescAll() -> Int {
  var bad = 0
  func check(_ e: Error, _ want: String, _ bit: Int) {
    let got = e.localizedDescription
    if got != want { print("errdesc \(bit): \(got.debugDescription), want \(want.debugDescription)"); bad |= bit }
  }
  check(ErrDescError.first, "The operation couldn’t be completed. (errdesc.ErrDescError error 1.)", 1)
  check(ErrDescError.second(4), "The operation couldn’t be completed. (errdesc.ErrDescError error 0.)", 2)
  check(ErrDescLocalized(), "Something failed", 4)
  check(ErrDescPlain(), "The operation couldn’t be completed. (errdesc.ErrDescPlain error 1.)", 8)
  check(NSError(domain: "MyDomain", code: 42, userInfo: nil), "The operation couldn’t be completed. (MyDomain error 42.)", 16)
  check(NSError(domain: "MyDomain", code: 42, userInfo: [NSLocalizedDescriptionKey: "Custom message"]), "Custom message", 32)
  check(CocoaError(.fileNoSuchFile), "The file doesn’t exist.", 64)
  check(URLError(.notConnectedToInternet), "The Internet connection appears to be offline.", 128)
  check(URLError(.timedOut), "The request timed out.", 256)
  return bad
}

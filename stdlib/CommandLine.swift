// Process command-line arguments (CommandLine.argc, unsafeArgv, arguments).
// Backed by Darwin's _NSGetArgc() and _NSGetArgv() from libSystem.

@_silgen_name("_NSGetArgc")
private func _bitten_NSGetArgc() -> UnsafeMutablePointer<Int32>

@_silgen_name("_NSGetArgv")
private func _bitten_NSGetArgv() -> UnsafeMutablePointer<UnsafeMutablePointer<UnsafeMutablePointer<Int8>?>?>

public enum CommandLine {
  public static var argc: Int32 {
    return _bitten_NSGetArgc().pointee
  }

  public static var unsafeArgv: UnsafeMutablePointer<UnsafeMutablePointer<Int8>?> {
    if let p = _bitten_NSGetArgv().pointee {
      return p
    }
    return UnsafeMutablePointer<UnsafeMutablePointer<Int8>?>.allocate(capacity: 1)
  }

  public static var arguments: [String] {
    let n = Int(argc)
    guard n > 0, let argv = _bitten_NSGetArgv().pointee else { return [] }
    var out: [String] = []
    out.reserveCapacity(n)
    for i in 0..<n {
      if let p = argv[i] {
        out.append(String(cString: p))
      } else {
        out.append("")
      }
    }
    return out
  }
}

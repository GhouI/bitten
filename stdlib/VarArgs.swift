// C variadic arguments: values encoded as words, the way the x86-64 Darwin
// va_list passes them (integers and pointers in one word each, floating
// point as Double).

public protocol CVarArg {
  var _cVarArgEncoding: [Int] { get }
}
public protocol _CVarArgPassedAsDouble: CVarArg {}
public protocol _CVarArgAligned: CVarArg {
  var _cVarArgAlignment: Int { get }
}

extension Int: CVarArg { public var _cVarArgEncoding: [Int] { return [self] } }
extension Int8: CVarArg { public var _cVarArgEncoding: [Int] { return [Int(self)] } }
extension Int16: CVarArg { public var _cVarArgEncoding: [Int] { return [Int(self)] } }
extension Int32: CVarArg { public var _cVarArgEncoding: [Int] { return [Int(self)] } }
extension Int64: CVarArg { public var _cVarArgEncoding: [Int] { return [Int(self)] } }
extension UInt: CVarArg { public var _cVarArgEncoding: [Int] { return [Int(bitPattern: self)] } }
extension UInt8: CVarArg { public var _cVarArgEncoding: [Int] { return [Int(self)] } }
extension UInt16: CVarArg { public var _cVarArgEncoding: [Int] { return [Int(self)] } }
extension UInt32: CVarArg { public var _cVarArgEncoding: [Int] { return [Int(self)] } }
extension UInt64: CVarArg { public var _cVarArgEncoding: [Int] { return [Int(bitPattern: UInt(self))] } }
extension Double: _CVarArgPassedAsDouble {
  public var _cVarArgEncoding: [Int] { return [Int(bitPattern: UInt(bitPattern.self))] }
}
extension Float: _CVarArgPassedAsDouble {
  public var _cVarArgEncoding: [Int] { return Double(self)._cVarArgEncoding }
}
extension OpaquePointer: CVarArg { public var _cVarArgEncoding: [Int] { return [Int(Builtin.ptrtoint_Word(_rawValue))] } }
extension UnsafePointer: CVarArg { public var _cVarArgEncoding: [Int] { return [Int(bitPattern: self)] } }
extension UnsafeMutablePointer: CVarArg { public var _cVarArgEncoding: [Int] { return [Int(bitPattern: self)] } }
extension UnsafeRawPointer: CVarArg { public var _cVarArgEncoding: [Int] { return [Int(bitPattern: self)] } }
extension UnsafeMutableRawPointer: CVarArg { public var _cVarArgEncoding: [Int] { return [Int(bitPattern: self)] } }

/// A `va_list`, as C functions taking one receive it.
@frozen public struct CVaListPointer {
  @usableFromInline internal var _value: UnsafeMutableRawPointer
  @inlinable public init(_fromUnsafeMutablePointer from: UnsafeMutableRawPointer) { _value = from }
}

@usableFromInline internal let _countGPRegisters = 6
@usableFromInline internal let _countFPRegisters = 8
/// A vector register is two words of the save area.
@usableFromInline internal let _fpRegisterWords = 2
@usableFromInline internal let _registerSaveWords = _countGPRegisters + _countFPRegisters * _fpRegisterWords

/// Builds an x86-64 System V va_list: a header pointing at a register save
/// area (6 integer registers, then 8 vector registers of 16 bytes) and an
/// overflow area for the arguments that did not fit, which follows it in
/// `storage`. Programs inline the making of one, so its fields are Apple's.
@_fixed_layout @usableFromInline
final internal class __VaListBuilder {
  @frozen @usableFromInline
  internal struct Header {
    @usableFromInline internal var gp_offset = UInt32(0)
    @usableFromInline internal var fp_offset = UInt32(_countGPRegisters * 8)
    @usableFromInline internal var overflow_arg_area: UnsafeMutablePointer<Int>?
    @usableFromInline internal var reg_save_area: UnsafeMutablePointer<Int>?
    @inlinable internal init() {}
  }
  @usableFromInline internal var gpRegistersUsed = 0
  @usableFromInline internal var fpRegistersUsed = 0
  @usableFromInline final internal var header = Header()
  @usableFromInline internal var storage: ContiguousArray<Int>

  @inlinable internal init() { storage = ContiguousArray(repeating: 0, count: _registerSaveWords) }
  @inlinable deinit {}

  @inlinable
  internal func append(_ arg: CVarArg) {
    let words = arg._cVarArgEncoding
    if arg is _CVarArgPassedAsDouble, words.count == 1, fpRegistersUsed < _countFPRegisters {
      storage[_countGPRegisters + fpRegistersUsed * _fpRegisterWords] = words[0]
      fpRegistersUsed += 1
    } else if words.count == 1, !(arg is _CVarArgPassedAsDouble), gpRegistersUsed < _countGPRegisters {
      storage[gpRegistersUsed] = words[0]
      gpRegistersUsed += 1
    } else {
      if arg is _CVarArgAligned, words.count > 1, (storage.count - _registerSaveWords) % 2 == 1 { storage.append(0) }
      storage.append(contentsOf: words)
    }
  }

  @inlinable
  internal func va_list() -> CVaListPointer {
    let save = storage._baseAddressIfContiguous
    header.reg_save_area = save
    header.overflow_arg_area = save.map { $0 + _registerSaveWords }
    return CVaListPointer(_fromUnsafeMutablePointer: UnsafeMutableRawPointer(Builtin.addressof(&header)))
  }
}

/// Calls `body` with a va_list holding `args`, valid only during the call.
public func withVaList<R>(_ args: [CVarArg], _ body: (CVaListPointer) -> R) -> R {
  let builder = __VaListBuilder()
  for a in args { builder.append(a) }
  let result = body(builder.va_list())
  _fixLifetime(builder)
  return result
}

/// A va_list holding `args` that is never freed (prefer withVaList).
public func getVaList(_ args: [CVarArg]) -> CVaListPointer {
  let builder = __VaListBuilder()
  for a in args { builder.append(a) }
  _ = Unmanaged.passRetained(builder)
  return builder.va_list()
}

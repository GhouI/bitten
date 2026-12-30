// Dispatch: I/O channels, and reading or writing a file descriptor once.

typealias _IOHandler = @convention(block) (Bool, _Object?, Int32) -> Void

@_silgen_name("dispatch_io_read") func _dispatch_io_read(_ io: _Object, _ offset: Int64, _ length: Int, _ queue: _Object, _ handler: @escaping _IOHandler)
@_silgen_name("dispatch_io_write") func _dispatch_io_write(_ io: _Object, _ offset: Int64, _ data: _Object, _ queue: _Object, _ handler: @escaping _IOHandler)
@_silgen_name("dispatch_io_close") func _dispatch_io_close(_ io: _Object, _ flags: UInt)
@_silgen_name("dispatch_io_barrier") func _dispatch_io_barrier(_ io: _Object, _ block: @escaping _DispatchBlock)
@_silgen_name("dispatch_io_get_descriptor") func _dispatch_io_get_descriptor(_ io: _Object) -> Int32
@_silgen_name("dispatch_io_set_high_water") func _dispatch_io_set_high_water(_ io: _Object, _ size: Int)
@_silgen_name("dispatch_io_set_low_water") func _dispatch_io_set_low_water(_ io: _Object, _ size: Int)
@_silgen_name("dispatch_io_set_interval") func _dispatch_io_set_interval(_ io: _Object, _ interval: UInt64, _ flags: UInt)
@_silgen_name("dispatch_read") func _dispatch_read(_ fd: Int32, _ length: Int, _ queue: _Object, _ handler: @escaping @convention(block) (_Object?, Int32) -> Void)
@_silgen_name("dispatch_write") func _dispatch_write(_ fd: Int32, _ data: _Object, _ queue: _Object, _ handler: @escaping @convention(block) (_Object?, Int32) -> Void)
@_silgen_name("dispatch_data_create") func _dispatch_data_create(_ bytes: UnsafeRawPointer?, _ size: Int, _ queue: _Object?, _ destructor: _Object?) -> _Object
@_silgen_name("dispatch_data_create_map") func _dispatch_data_create_map(_ data: _Object, _ bytes: UnsafeMutablePointer<UnsafeRawPointer?>, _ size: UnsafeMutablePointer<Int>) -> _Object
@_silgen_name("dispatch_release") func _dispatch_release(_ object: _Object)

extension DispatchData {
  init(_object data: _Object) {
    var bytes: UnsafeRawPointer? = nil
    var size = 0
    let map = _dispatch_data_create_map(data, &bytes, &size)
    self.init(bytes: UnsafeRawBufferPointer(start: bytes, count: bytes == nil ? 0 : size))
    _dispatch_release(map)
  }
  func _withObject(_ body: (_Object) -> Void) {
    let data = _bytes.withUnsafeBytes { _dispatch_data_create($0.baseAddress, $0.count, nil, nil) }
    body(data)
    _dispatch_release(data)
  }
}

extension DispatchIO {
  public enum StreamType: UInt {
    case stream = 0
    case random = 1
  }

  public struct CloseFlags: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let unspecified = CloseFlags(rawValue: 0)
    public static let stop = CloseFlags(rawValue: 1)
  }

  public struct IntervalFlags: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public init(nilLiteral: ()) { self.rawValue = 0 }
    public static let unspecified = IntervalFlags(rawValue: 0)
    public static let strictInterval = IntervalFlags(rawValue: 1)
  }

  public class func read(fromFileDescriptor: Int32, maxLength: Int, runningHandlerOn queue: DispatchQueue,
                         handler: @escaping (_ data: DispatchData, _ error: Int32) -> Void) {
    _dispatch_read(fromFileDescriptor, maxLength, _object(queue)) { data, error in
      handler(data.map { DispatchData(_object: $0) } ?? .empty, error)
    }
  }

  public class func write(toFileDescriptor: Int32, data: DispatchData, runningHandlerOn queue: DispatchQueue,
                          handler: @escaping (_ data: DispatchData?, _ error: Int32) -> Void) {
    data._withObject {
      _dispatch_write(toFileDescriptor, $0, _object(queue)) { data, error in
        handler(data.map { DispatchData(_object: $0) }, error)
      }
    }
  }

  public convenience init(type: StreamType, fileDescriptor: Int32, queue: DispatchQueue,
                          cleanupHandler: @escaping (_ error: Int32) -> Void) {
    self.init(__type: type.rawValue, fd: fileDescriptor, queue: queue, handler: cleanupHandler)
  }

  public convenience init?(type: StreamType, path: UnsafePointer<Int8>, oflag: Int32, mode: mode_t, queue: DispatchQueue,
                           cleanupHandler: @escaping (_ error: Int32) -> Void) {
    self.init(__type: type.rawValue, path: path, oflag: oflag, mode: mode, queue: queue, handler: cleanupHandler)
  }

  public convenience init?(type: StreamType, io: DispatchIO, queue: DispatchQueue,
                           cleanupHandler: @escaping (_ error: Int32) -> Void) {
    self.init(__type: type.rawValue, io: io, queue: queue, handler: cleanupHandler)
  }

  public func read(offset: Int64, length: Int, queue: DispatchQueue,
                   ioHandler: @escaping (_ done: Bool, _ data: DispatchData?, _ error: Int32) -> Void) {
    _dispatch_io_read(_object(self), offset, length, _object(queue)) { done, data, error in
      ioHandler(done, data.map { DispatchData(_object: $0) }, error)
    }
  }

  public func write(offset: Int64, data: DispatchData, queue: DispatchQueue,
                    ioHandler: @escaping (_ done: Bool, _ data: DispatchData?, _ error: Int32) -> Void) {
    data._withObject {
      _dispatch_io_write(_object(self), offset, $0, _object(queue)) { done, data, error in
        ioHandler(done, data.map { DispatchData(_object: $0) }, error)
      }
    }
  }

  public func setInterval(interval: DispatchTimeInterval, flags: IntervalFlags = []) {
    _dispatch_io_set_interval(_object(self), interval == .never ? _DISPATCH_TIME_FOREVER : UInt64(max(interval._nanoseconds, 0)), flags.rawValue)
  }
  public func setLimit(highWater: Int) { _dispatch_io_set_high_water(_object(self), highWater) }
  public func setLimit(lowWater: Int) { _dispatch_io_set_low_water(_object(self), lowWater) }
  public func close(flags: CloseFlags = []) { _dispatch_io_close(_object(self), flags.rawValue) }
  public func barrier(execute: @escaping @convention(block) () -> Void) { _dispatch_io_barrier(_object(self), execute) }
  public var fileDescriptor: Int32 { return _dispatch_io_get_descriptor(_object(self)) }
}

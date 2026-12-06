// Bytes as async sequences, and what they read as: Unicode scalars,
// characters and lines (split at "\n", "\r", "\r\n", U+0085, U+2028 and
// U+2029, with no empty line after a final line break). URL.resourceBytes
// and URL.lines, FileHandle.bytes and URLSession.bytes(from:) give such
// sequences. URLSession consumes bytes during the original transfer.

import _Concurrency

public struct AsyncUnicodeScalarSequence<Base: AsyncSequence>: AsyncSequence where Base.Element == UInt8 {
  public typealias Element = Unicode.Scalar
  let base: Base
  public init(_ base: Base) { self.base = base }
  public struct AsyncIterator: AsyncIteratorProtocol {
    var bytes: Base.AsyncIterator
    var buffer: [UInt8] = []
    var ended = false
    /// Decodes as String(decoding:as: UTF8.self) does.
    public mutating func next() async throws -> Unicode.Scalar? {
      while true {
        if !buffer.isEmpty, let (scalar, used) = _decodeUTF8(buffer, ended: ended) {
          buffer.removeFirst(used)
          return scalar
        }
        if ended { return nil }
        if let b = try await bytes.next() { buffer.append(b) } else { ended = true }
      }
    }
  }
  public func makeAsyncIterator() -> AsyncIterator { return AsyncIterator(bytes: base.makeAsyncIterator()) }
}

/// The scalar at the start of up to four bytes, and how many it took. An
/// ill-formed start becomes one U+FFFD covering its longest prefix that
/// could begin a well-formed sequence (at least one byte), the Unicode
/// Standard's practice for replacement (Table 3-7's byte ranges).
func _decodeUTF8(_ b: [UInt8], ended: Bool) -> (Unicode.Scalar, Int)? {
  let lead = b[0]
  if lead < 0x80 { return (Unicode.Scalar(lead), 1) }
  let count: Int
  var low: UInt8 = 0x80, high: UInt8 = 0xBF   // the second byte's range
  switch lead {
  case 0xC2...0xDF: count = 2
  case 0xE0: count = 3; low = 0xA0
  case 0xED: count = 3; high = 0x9F
  case 0xE1...0xEF: count = 3
  case 0xF0: count = 4; low = 0x90
  case 0xF1...0xF3: count = 4
  case 0xF4: count = 4; high = 0x8F
  default: return ("\u{FFFD}", 1)
  }
  var value = UInt32(lead) & (count == 2 ? 0x1F : count == 3 ? 0x0F : 0x07)
  for i in 1..<count {
    guard i < b.count else { return ended ? ("\u{FFFD}", i) : nil }
    let c = b[i]
    if i == 1 ? !(low...high).contains(c) : c & 0xC0 != 0x80 { return ("\u{FFFD}", i) }
    value = value << 6 | UInt32(c & 0x3F)
  }
  return (Unicode.Scalar(value) ?? "\u{FFFD}", count)
}

public struct AsyncCharacterSequence<Base: AsyncSequence>: AsyncSequence where Base.Element == UInt8 {
  public typealias Element = Character
  let base: Base
  public init(_ base: Base) { self.base = base }
  public struct AsyncIterator: AsyncIteratorProtocol {
    var scalars: AsyncUnicodeScalarSequence<Base>.AsyncIterator
    var buffer = ""
    var done = false
    /// A character goes out once another has begun after it (so combining
    /// marks join it), or at the end.
    public mutating func next() async throws -> Character? {
      while !done && buffer.count < 2 {
        if let s = try await scalars.next() { buffer.unicodeScalars.append(s) } else { done = true }
      }
      guard let c = buffer.first else { return nil }
      buffer.removeFirst()
      return c
    }
  }
  public func makeAsyncIterator() -> AsyncIterator {
    return AsyncIterator(scalars: AsyncUnicodeScalarSequence(base).makeAsyncIterator())
  }
}

public struct AsyncLineSequence<Base: AsyncSequence>: AsyncSequence where Base.Element == UInt8 {
  public typealias Element = String
  let base: Base
  public init(_ base: Base) { self.base = base }
  public struct AsyncIterator: AsyncIteratorProtocol {
    var scalars: AsyncUnicodeScalarSequence<Base>.AsyncIterator
    var afterCR = false
    public mutating func next() async throws -> String? {
      var line = String.UnicodeScalarView()
      var any = false
      while true {
        guard let s = try await scalars.next() else { return any ? String(line) : nil }
        // "\r\n" is one break: the "\n" after a "\r" is dropped
        if afterCR {
          afterCR = false
          if s == "\n" { continue }
        }
        switch s {
        case "\n", "\u{85}", "\u{2028}", "\u{2029}": return String(line)
        case "\r":
          afterCR = true
          return String(line)
        default:
          line.append(s)
          any = true
        }
      }
    }
  }
  public func makeAsyncIterator() -> AsyncIterator {
    return AsyncIterator(scalars: AsyncUnicodeScalarSequence(base).makeAsyncIterator())
  }
}

extension AsyncSequence where Element == UInt8 {
  public var unicodeScalars: AsyncUnicodeScalarSequence<Self> { return AsyncUnicodeScalarSequence(self) }
  public var characters: AsyncCharacterSequence<Self> { return AsyncCharacterSequence(self) }
  public var lines: AsyncLineSequence<Self> { return AsyncLineSequence(self) }
}

/// Bytes loaded by a function on first use, then handed out one at a time.
public struct _LoadedBytes: AsyncSequence {
  public typealias Element = UInt8
  let load: @Sendable () async throws -> Data
  public struct AsyncIterator: AsyncIteratorProtocol {
    let load: @Sendable () async throws -> Data
    var data: Data? = nil
    var at = 0
    var finished = false
    public mutating func next() async throws -> UInt8? {
      if finished { return nil }
      if Task.isCancelled { finished = true; throw CancellationError() }
      if data == nil {
        do {
          data = try await load()
        } catch {
          finished = true
          throw error
        }
      }
      guard let d = data, at < d.count else { finished = true; return nil }
      defer { at += 1 }
      return d[d.startIndex + at]
    }
  }
  public func makeAsyncIterator() -> AsyncIterator { return AsyncIterator(load: load) }
}

extension URL {
  public typealias AsyncBytes = _LoadedBytes
  /// The resource's bytes: a file read, or a URL loaded.
  public var resourceBytes: URL.AsyncBytes {
    let url = self
    return _LoadedBytes {
      if url.isFileURL { return try Data(contentsOf: url) }
      return try await URLSession.shared.data(from: url).0
    }
  }
  public var lines: AsyncLineSequence<URL.AsyncBytes> { return resourceBytes.lines }
}

extension FileHandle {
  public typealias AsyncBytes = _LoadedBytes
  /// The rest of the file's bytes.
  public var bytes: FileHandle.AsyncBytes {
    let handle = self
    return _LoadedBytes { handle.readDataToEndOfFile() }
  }
}

// Single-consumer bridge. The transport worker may wait for the previous
// chunk to drain, but a delegate queue or Swift executor never does.
fileprivate final class _URLByteState: @unchecked Sendable {
  private let condition = NSCondition()
  private var response: Result<URLResponse, Error>?
  private var responseWaiter: CheckedContinuation<URLResponse, Error>?
  private var terminal: Result<Void, Error>?
  private var chunk: Data?
  private var reader: CheckedContinuation<Data?, Error>?

  func receive(_ response: URLResponse) {
    condition.lock()
    guard self.response == nil else { condition.unlock(); return }
    self.response = .success(response)
    let waiter = responseWaiter
    responseWaiter = nil
    condition.unlock()
    waiter?.resume(returning: response)
  }

  func awaitResponse() async throws -> URLResponse {
    try await withCheckedThrowingContinuation { c in
      condition.lock()
      if let response {
        condition.unlock()
        c.resume(with: response)
      } else {
        responseWaiter = c
        condition.unlock()
      }
    }
  }

  func push(_ data: Data) {
    condition.lock()
    while chunk != nil && terminal == nil { condition.wait() }
    guard terminal == nil else { condition.unlock(); return }
    let waiter = reader
    reader = nil
    if waiter == nil { chunk = data }
    condition.unlock()
    waiter?.resume(returning: data)
  }

  func take() async throws -> Data? {
    try await withCheckedThrowingContinuation { c in
      condition.lock()
      if let chunk {
        self.chunk = nil
        condition.signal()
        condition.unlock()
        c.resume(returning: chunk)
      } else if let terminal {
        condition.unlock()
        c.resume(with: terminal.map { _ in nil })
      } else if reader != nil {
        condition.unlock()
        c.resume(throwing: URLError(.cannotDecodeContentData))
      } else {
        reader = c
        condition.unlock()
      }
    }
  }

  func finish(_ result: Result<Void, Error>, fallbackResponse: URLResponse? = nil, discard: Bool = false) {
    condition.lock()
    guard terminal == nil else { condition.unlock(); return }
    terminal = result
    if discard { chunk = nil }
    let header: Result<URLResponse, Error>
    switch result {
    case .success:
      if let fallbackResponse { header = .success(fallbackResponse) }
      else { header = .failure(URLError(.badServerResponse)) }
    case .failure(let error): header = .failure(error)
    }
    if response == nil { response = header }
    let waitingHeader = responseWaiter
    let waitingReader = reader
    responseWaiter = nil
    reader = nil
    condition.broadcast()
    condition.unlock()
    waitingHeader?.resume(with: header)
    waitingReader?.resume(with: result.map { _ in nil })
  }
}

// Keeps the real task alive while any sequence or iterator still needs it.
fileprivate final class _URLByteTransfer: @unchecked Sendable {
  let task: URLSessionDataTask
  let state = _URLByteState()
  init(_ task: URLSessionDataTask) { self.task = task }
  deinit { task.cancel() }
}

extension URLSession {
  /// A response's body as bytes; the task is the one that loads it.
  public struct AsyncBytes: AsyncSequence {
    public typealias Element = UInt8
    public var task: URLSessionDataTask { transfer.task }
    fileprivate let transfer: _URLByteTransfer

    public struct AsyncIterator: AsyncIteratorProtocol {
      fileprivate let transfer: _URLByteTransfer
      fileprivate var chunk: Data?
      fileprivate var at = 0

      public mutating func next() async throws -> UInt8? {
        if Task.isCancelled {
          transfer.task.cancel()
          throw URLError(.cancelled)
        }
        if chunk == nil || at == chunk!.count {
          let transfer = self.transfer
          chunk = try await withTaskCancellationHandler {
            try await transfer.state.take()
          } onCancel: {
            transfer.task.cancel()
          }
          at = 0
        }
        guard let chunk else { return nil }
        defer { at += 1 }
        return chunk[chunk.startIndex + at]
      }
    }
    public func makeAsyncIterator() -> AsyncIterator { return AsyncIterator(transfer: transfer) }
  }

  public func bytes(for request: URLRequest, delegate: (any URLSessionTaskDelegate)? = nil) async throws
    -> (URLSession.AsyncBytes, URLResponse) {
    let task = dataTask(with: request)
    let transfer = _URLByteTransfer(task)
    let state = transfer.state
    task.delegate = delegate
    task._bn_streamResponse({ state.receive($0) }, data: { state.push($0) },
                            finish: { response, error in
                              if let error { state.finish(.failure(error)) }
                              else { state.finish(.success(()), fallbackResponse: response) }
                            }, cancel: { state.finish(.failure(URLError(.cancelled)), discard: true) })
    let response = try await withTaskCancellationHandler {
      task.resume()
      return try await state.awaitResponse()
    } onCancel: {
      transfer.task.cancel()
    }
    return (AsyncBytes(transfer: transfer), response)
  }
  public func bytes(from url: URL, delegate: (any URLSessionTaskDelegate)? = nil) async throws -> (URLSession.AsyncBytes, URLResponse) {
    return try await bytes(for: URLRequest(url: url), delegate: delegate)
  }
}

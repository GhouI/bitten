// The WebSocket protocol (RFC 6455) as the top of a connection's stack:
// what a program sets and reads about it, the opening handshake of either
// side, and turning messages into frames and back.
import Foundation
import Dispatch
import Darwin

public class NWProtocolWebSocket: NWProtocol {
  public static let definition = NWProtocolDefinition(name: "websocket")

  public enum Version {
    case version13
  }

  public enum Opcode: Equatable {
    case cont
    case text
    case binary
    case close
    case ping
    case pong

    var _bits: UInt8 {
      switch self {
      case .cont: return 0
      case .text: return 1
      case .binary: return 2
      case .close: return 8
      case .ping: return 9
      case .pong: return 10
      }
    }
  }

  public enum CloseCode: Equatable {
    public enum Defined: UInt16 {
      case normalClosure = 1000
      case goingAway = 1001
      case protocolError = 1002
      case unsupportedData = 1003
      case noStatusReceived = 1005
      case abnormalClosure = 1006
      case invalidFramePayloadData = 1007
      case policyViolation = 1008
      case messageTooBig = 1009
      case mandatoryExtension = 1010
      case internalServerError = 1011
      case tlsHandshake = 1015
    }
    case protocolCode(Defined)
    case applicationCode(UInt16)
    case privateCode(UInt16)

    var _value: UInt16 {
      switch self {
      case .protocolCode(let c): return c.rawValue
      case .applicationCode(let c), .privateCode(let c): return c
      }
    }
    init(_value v: UInt16) {
      if let d = Defined(rawValue: v) { self = .protocolCode(d) }
      else if v >= 4000 { self = .privateCode(v) }
      else { self = .applicationCode(v) }
    }
  }

  /// A server's answer to a client's opening handshake.
  public struct Response {
    public enum Status {
      case accept
      case reject
    }
    public let status: Status
    public let subprotocol: String?
    public let additionalHeaders: [(name: String, value: String)]?
    public init(status: Status, subprotocol: String?, additionalHeaders: [(name: String, value: String)]? = nil) {
      self.status = status
      self.subprotocol = subprotocol
      self.additionalHeaders = additionalHeaders
    }
  }

  public class Options: NWProtocolOptions {
    public var autoReplyPing: Bool = false
    /// 0 for no limit.
    public var maximumMessageSize: Int = 0
    public var skipHandshake: Bool = false
    let version: Version
    var subprotocols: [String] = []
    var headers: [(name: String, value: String)] = []
    var requestQueue: DispatchQueue?
    var requestHandler: (([String], [(name: String, value: String)]) -> Response)?

    public init(_ version: Version = .version13) {
      self.version = version
      super.init()
    }
    public override var definition: NWProtocolDefinition { return NWProtocolWebSocket.definition }

    public func setAdditionalHeaders(_ headers: [(name: String, value: String)]) { self.headers = headers }
    public func setSubprotocols(_ subprotocols: [String]) { self.subprotocols = subprotocols }
    public func setClientRequestHandler(_ queue: DispatchQueue,
                                        handler: @escaping (_ subprotocols: [String],
                                                            _ additionalHeaders: [(name: String, value: String)]) -> Response) {
      requestQueue = queue
      requestHandler = handler
    }
  }

  public class Metadata: NWProtocolMetadata {
    public final let opcode: Opcode
    public final var closeCode: CloseCode = .protocolCode(.normalClosure)
    var pong: (DispatchQueue, (NWError?) -> Void)?

    public init(opcode: Opcode) {
      self.opcode = opcode
      super.init()
    }
    public override var definition: NWProtocolDefinition { return NWProtocolWebSocket.definition }

    /// Called when the answer to this ping comes.
    public func setPongHandler(_ queue: DispatchQueue, handler: @escaping (NWError?) -> Void) { pong = (queue, handler) }
  }
}

func _sha1(_ message: [UInt8]) -> [UInt8] {
  var h: [UInt32] = [0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476, 0xC3D2E1F0]
  var m = message + [0x80]
  while m.count % 64 != 56 { m.append(0) }
  let bits = UInt64(message.count) * 8
  for i in 0..<8 { m.append(UInt8(truncatingIfNeeded: bits >> UInt64(56 - 8 * i))) }
  func rotate(_ x: UInt32, _ n: UInt32) -> UInt32 { return x << n | x >> (32 - n) }
  for block in stride(from: 0, to: m.count, by: 64) {
    var w = [UInt32](repeating: 0, count: 80)
    for i in 0..<16 { for j in 0..<4 { w[i] = w[i] << 8 | UInt32(m[block + 4 * i + j]) } }
    for i in 16..<80 { w[i] = rotate(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1) }
    var a = h[0], b = h[1], c = h[2], d = h[3], e = h[4]
    for i in 0..<80 {
      let f: UInt32, k: UInt32
      if i < 20 { f = (b & c) | (~b & d); k = 0x5A827999 }
      else if i < 40 { f = b ^ c ^ d; k = 0x6ED9EBA1 }
      else if i < 60 { f = (b & c) | (b & d) | (c & d); k = 0x8F1BBCDC }
      else { f = b ^ c ^ d; k = 0xCA62C1D6 }
      let t = rotate(a, 5) &+ f &+ e &+ k &+ w[i]
      e = d; d = c; c = rotate(b, 30); b = a; a = t
    }
    h[0] = h[0] &+ a; h[1] = h[1] &+ b; h[2] = h[2] &+ c; h[3] = h[3] &+ d; h[4] = h[4] &+ e
  }
  return h.flatMap { x in (0..<4).map { UInt8(truncatingIfNeeded: x >> UInt32(24 - 8 * $0)) } }
}

/// One side of a WebSocket over a connected socket. Reading belongs to the
/// connection's reads queue; writing takes a lock, as a read answers pings.
final class _WebSocket {
  enum Input {
    case message(NWProtocolWebSocket.Metadata, [UInt8])
    case ended
    case failed(NWError)
  }

  let options: NWProtocolWebSocket.Options
  let socket: _Socket
  let client: Bool
  private var input: [UInt8] = []
  private var at = 0
  private let writing = DispatchSemaphore(value: 1)
  private var fragmenting = false, sentClose = false
  private var pongs: [([UInt8], DispatchQueue, (NWError?) -> Void)] = []

  init(_ options: NWProtocolWebSocket.Options, socket: _Socket, client: Bool) {
    self.options = options
    self.socket = socket
    self.client = client
  }

  // ---- bytes ----

  private func fill() -> NWError? {
    if at > 0 { input.removeFirst(at); at = 0 }
    var buffer = [UInt8](repeating: 0, count: 65536)
    while true {
      let fd = socket.fd
      if fd < 0 { return .posix(.ENOTCONN) }
      let n = buffer.withUnsafeMutableBytes { Darwin.recv(fd, $0.baseAddress!, $0.count, 0) }
      if n < 0 && errno == EINTR { continue }
      if n < 0 { return NWError._errno(errno) }
      if n == 0 { return .posix(.ECONNRESET) }
      input.append(contentsOf: buffer[0..<n])
      return nil
    }
  }
  private func take(_ n: Int) -> Result<[UInt8], NWError> {
    while input.count - at < n { if let e = fill() { return .failure(e) } }
    let out = Array(input[at..<at + n])
    at += n
    return .success(out)
  }
  private func put(_ bytes: [UInt8]) -> NWError? {
    var off = 0
    while off < bytes.count {
      let fd = socket.fd
      if fd < 0 { return .posix(.ENOTCONN) }
      let n = bytes.withUnsafeBytes { Darwin.send(fd, $0.baseAddress! + off, bytes.count - off, _MSG_NOSIGNAL) }
      if n < 0 {
        if errno == EINTR { continue }
        return NWError._errno(errno)
      }
      off += n
    }
    return nil
  }

  // ---- the opening handshake ----

  private func head() -> Result<[String], NWError> {
    var from = 0
    while true {
      while from + 3 < input.count {
        if input[from] == 13 && input[from + 1] == 10 && input[from + 2] == 13 && input[from + 3] == 10 {
          let text = String(decoding: input[0..<from], as: UTF8.self)
          at = from + 4
          return .success(text.components(separatedBy: "\r\n"))
        }
        from += 1
      }
      if input.count > 65536 { return .failure(.posix(.EMSGSIZE)) }
      if let e = fill() { return .failure(e) }
    }
  }
  private static func headers(_ lines: [String]) -> [(name: String, value: String)] {
    return lines.dropFirst().compactMap { line in
      guard let colon = line.firstIndex(of: ":") else { return nil }
      return (String(line[..<colon]), line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces))
    }
  }
  private static func value(_ headers: [(name: String, value: String)], _ name: String) -> String? {
    let all = headers.filter { $0.name.lowercased() == name }
    return all.isEmpty ? nil : all.map { $0.value }.joined(separator: ", ")
  }
  private static func list(_ s: String?) -> [String] {
    return (s ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
  }
  private static func answer(to key: String) -> String {
    return Data(_sha1(Array((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").utf8))).base64EncodedString()
  }

  /// nil once both sides have agreed.
  func open(_ endpoint: NWEndpoint) -> NWError? {
    if options.skipHandshake { return nil }
    return client ? ask(endpoint) : answerClient()
  }
  private func ask(_ endpoint: NWEndpoint) -> NWError? {
    var host = endpoint.debugDescription, path = "/"
    if case .url(let url) = endpoint, let c = URLComponents(url: url, resolvingAgainstBaseURL: true) {
      host = (c.percentEncodedHost ?? "") + (c.port.map { ":\($0)" } ?? "")
      path = (c.percentEncodedPath.isEmpty ? "/" : c.percentEncodedPath) + (c.percentEncodedQuery.map { "?" + $0 } ?? "")
    }
    let key = Data((0..<16).map { _ in UInt8.random(in: 0...255) }).base64EncodedString()
    var request = "GET \(path) HTTP/1.1\r\nHost: \(host)\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n" +
      "Sec-WebSocket-Key: \(key)\r\nSec-WebSocket-Version: 13\r\n"
    if !options.subprotocols.isEmpty { request += "Sec-WebSocket-Protocol: \(options.subprotocols.joined(separator: ", "))\r\n" }
    for h in options.headers { request += "\(h.name): \(h.value)\r\n" }
    if let e = put(Array((request + "\r\n").utf8)) { return e }
    switch head() {
    case .failure(let e): return e
    case .success(let lines):
      let headers = _WebSocket.headers(lines)
      let status = lines[0].split(separator: " ")
      guard status.count > 1, status[1] == "101",
            _WebSocket.value(headers, "upgrade")?.lowercased() == "websocket",
            _WebSocket.value(headers, "sec-websocket-accept") == _WebSocket.answer(to: key) else { return .posix(.ECONNABORTED) }
      if let chosen = _WebSocket.value(headers, "sec-websocket-protocol"), !options.subprotocols.contains(chosen) {
        return .posix(.ECONNABORTED)
      }
      return nil
    }
  }
  private func answerClient() -> NWError? {
    switch head() {
    case .failure(let e): return e
    case .success(let lines):
      let headers = _WebSocket.headers(lines)
      guard lines[0].hasPrefix("GET "), let key = _WebSocket.value(headers, "sec-websocket-key"),
            _WebSocket.value(headers, "upgrade")?.lowercased() == "websocket",
            _WebSocket.value(headers, "sec-websocket-version") == "13" else {
        _ = put(Array("HTTP/1.1 400 Bad Request\r\nSec-WebSocket-Version: 13\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8))
        return .posix(.ECONNABORTED)
      }
      let offered = _WebSocket.list(_WebSocket.value(headers, "sec-websocket-protocol"))
      var response = NWProtocolWebSocket.Response(status: .accept, subprotocol: offered.first { options.subprotocols.contains($0) })
      if let handler = options.requestHandler, let queue = options.requestQueue {
        let done = DispatchSemaphore(value: 0)
        queue.async { response = handler(offered, headers); done.signal() }
        done.wait()
      }
      let extra = (response.additionalHeaders ?? options.headers).map { "\($0.name): \($0.value)\r\n" }.joined()
      if case .reject = response.status {
        _ = put(Array("HTTP/1.1 403 Forbidden\r\n\(extra)Content-Length: 0\r\nConnection: close\r\n\r\n".utf8))
        return .posix(.ECONNABORTED)
      }
      let chosen = response.subprotocol.map { "Sec-WebSocket-Protocol: \($0)\r\n" } ?? ""
      return put(Array(("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n" +
        "Sec-WebSocket-Accept: \(_WebSocket.answer(to: key))\r\n\(chosen)\(extra)\r\n").utf8))
    }
  }

  // ---- frames ----

  private func frame(_ opcode: UInt8, _ payload: [UInt8], final: Bool) -> NWError? {
    var out: [UInt8] = [opcode | (final ? 0x80 : 0)]
    let mask: UInt8 = client ? 0x80 : 0, n = payload.count
    if n < 126 { out.append(mask | UInt8(n)) }
    else if n < 65536 { out += [mask | 126, UInt8(n >> 8), UInt8(n & 255)] }
    else {
      out.append(mask | 127)
      for i in 0..<8 { out.append(UInt8(truncatingIfNeeded: n >> (56 - 8 * i))) }
    }
    if client {
      let key = (0..<4).map { _ in UInt8.random(in: 0...255) }
      out += key
      out.reserveCapacity(out.count + n)
      for i in 0..<n { out.append(payload[i] ^ key[i & 3]) }
    } else { out += payload }
    return put(out)
  }

  func send(_ content: [UInt8], _ metadata: NWProtocolWebSocket.Metadata?, complete: Bool) -> NWError? {
    writing.wait()
    defer { writing.signal() }
    if sentClose { return .posix(.ENOTCONN) }
    let opcode = metadata?.opcode ?? .binary
    switch opcode {
    case .ping, .pong:
      if content.count > 125 { return .posix(.EMSGSIZE) }
      if opcode == .ping, let (queue, handler) = metadata?.pong { pongs.append((content, queue, handler)) }
      return frame(opcode._bits, content, final: true)
    case .close:
      let code = metadata!.closeCode._value
      if content.count > 123 { return .posix(.EMSGSIZE) }
      sentClose = true
      // "no status" is said by a frame that holds none
      return frame(8, code == 1005 ? [] : [UInt8(code >> 8), UInt8(code & 255)] + content, final: true)
    case .cont, .text, .binary:
      let error = frame(fragmenting ? 0 : opcode._bits, content, final: complete)
      fragmenting = !complete
      return error
    }
  }

  /// Ends the connection for a peer that breaks the protocol.
  private func refuse(_ code: NWProtocolWebSocket.CloseCode.Defined, _ error: POSIXErrorCode) -> Input {
    let m = NWProtocolWebSocket.Metadata(opcode: .close)
    m.closeCode = .protocolCode(code)
    _ = send([], m, complete: true)
    socket.shutdownBoth()
    return .failed(.posix(error))
  }
  private func hearPong(_ payload: [UInt8]) -> Bool {
    writing.wait()
    defer { writing.signal() }
    // A pong answers the ping it repeats and the ones before it.
    guard let i = pongs.firstIndex(where: { $0.0 == payload }) else { return false }
    for (_, queue, handler) in pongs[...i] { queue.async { handler(nil) } }
    pongs.removeSubrange(...i)
    return true
  }
  func failPongs(_ error: NWError) {
    writing.wait()
    for (_, queue, handler) in pongs { queue.async { handler(error) } }
    pongs = []
    writing.signal()
  }

  /// The next message, whole, or control frame that is the program's to see.
  func receive() -> Input {
    var message: [UInt8] = [], kind: NWProtocolWebSocket.Opcode? = nil
    while true {
      guard case .success(let start) = take(2) else { return lost() }
      let final = start[0] & 0x80 != 0, bits = start[0] & 15
      var length = Int(start[1] & 0x7f)
      if start[0] & 0x70 != 0 || (start[1] & 0x80 != 0) == client { return refuse(.protocolError, .EPROTO) }
      if length >= 126 {
        guard case .success(let more) = take(length == 126 ? 2 : 8) else { return lost() }
        if more[0] & 0x80 != 0 && length == 127 { return refuse(.protocolError, .EPROTO) }
        length = more.reduce(0) { $0 << 8 | Int($1) }
      }
      if options.maximumMessageSize > 0 && length > options.maximumMessageSize - message.count { return refuse(.messageTooBig, .EMSGSIZE) }
      var key: [UInt8] = []
      if !client {
        guard case .success(let k) = take(4) else { return lost() }
        key = k
      }
      guard case .success(var payload) = take(length) else { return lost() }
      if !client { for i in 0..<payload.count { payload[i] ^= key[i & 3] } }

      if bits >= 8 {
        if !final || length > 125 { return refuse(.protocolError, .EPROTO) }
        switch bits {
        case 8:
          let m = NWProtocolWebSocket.Metadata(opcode: .close)
          if payload.count == 1 { return refuse(.protocolError, .EPROTO) }
          m.closeCode = payload.isEmpty ? .protocolCode(.noStatusReceived)
                                        : .init(_value: UInt16(payload[0]) << 8 | UInt16(payload[1]))
          return .message(m, Array(payload.dropFirst(2)))
        case 9:
          if options.autoReplyPing {
            _ = send(payload, NWProtocolWebSocket.Metadata(opcode: .pong), complete: true)
            continue
          }
          return .message(NWProtocolWebSocket.Metadata(opcode: .ping), payload)
        case 10:
          if hearPong(payload) { continue }
          return .message(NWProtocolWebSocket.Metadata(opcode: .pong), payload)
        default: return refuse(.protocolError, .EPROTO)
        }
      }
      if bits > 2 || (bits == 0) != (kind != nil) { return refuse(.protocolError, .EPROTO) }
      if bits != 0 { kind = bits == 1 ? .text : .binary }
      message += payload
      if !final { continue }
      if kind == .text && String(validatingUTF8: message.map { CChar(bitPattern: $0) }.filter { $0 != 0 } + [0]) == nil {
        return refuse(.invalidFramePayloadData, .EPROTO)
      }
      return .message(NWProtocolWebSocket.Metadata(opcode: kind!), message)
    }
  }
  /// After a close frame the end of the stream is expected.
  private func lost() -> Input {
    writing.wait()
    let closed = sentClose
    writing.signal()
    failPongs(.posix(.ECONNABORTED))
    return closed ? .ended : .failed(.posix(.ECONNRESET))
  }
}

extension NWConnection {
  /// Agrees on WebSocket with the other side, if the stack has it. On the
  /// reads queue, once the socket is connected.
  func openWebSocket(client: Bool) {
    guard let options = parameters.webSocketOptions, let s = socket else { setState(.ready); return }
    let ws = _WebSocket(options, socket: s, client: client)
    if let e = ws.open(endpoint) {
      s.close()
      setState(.failed(e))
      return
    }
    webSocket = ws
    setState(.ready)
  }

  /// One message, or as much of one as is asked for.
  func receiveWebSocket(_ ws: _WebSocket, maximum: Int, completion: @escaping (Data?, ContentContext?, Bool, NWError?) -> Void) {
    let q = queue ?? DispatchQueue.global()
    if pending == nil {
      switch ws.receive() {
      case .message(let m, let bytes):
        pending = (ContentContext(identifier: "websocket", metadata: [m]), bytes)
      case .ended:
        q.async { completion(nil, .finalMessage, true, nil) }
        return
      case .failed(let e):
        if case .cancelled = state { q.async { completion(nil, nil, false, .posix(.ECANCELED)) } }
        else { q.async { completion(nil, nil, false, e) } }
        return
      }
    }
    let (context, bytes) = pending!
    let part = bytes.prefix(maximum), rest = bytes.dropFirst(maximum)
    pending = rest.isEmpty ? nil : (context, Array(rest))
    let complete = rest.isEmpty
    q.async { completion(part.isEmpty ? nil : Data(part), context, complete, nil) }
  }
}

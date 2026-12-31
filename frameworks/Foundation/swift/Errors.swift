// Foundation's error protocols and types: LocalizedError, CustomNSError,
// the stored-NSError structs (CocoaError, POSIXError, URLError) with their
// Code types, and `Error.localizedDescription`. Declarations are Apple's
// (programs conform to these protocols and match on these codes).

// MARK: - protocols

public protocol LocalizedError: Error {
  var errorDescription: String? { get }
  var failureReason: String? { get }
  var recoverySuggestion: String? { get }
  var helpAnchor: String? { get }
}

extension LocalizedError {
  public var errorDescription: String? { return nil }
  public var failureReason: String? { return nil }
  public var recoverySuggestion: String? { return nil }
  public var helpAnchor: String? { return nil }
}

public protocol CustomNSError: Error {
  static var errorDomain: String { get }
  var errorCode: Int { get }
  var errorUserInfo: [String: Any] { get }
}

extension CustomNSError {
  public static var errorDomain: String { return String(reflecting: self) }
  public var errorCode: Int { return _getDefaultErrorCode(self) }
  public var errorUserInfo: [String: Any] { return [:] }
}

extension CustomNSError where Self: RawRepresentable, Self.RawValue: FixedWidthInteger {
  public var errorCode: Int { return numericCast(rawValue) }
}

/// What an error says of itself is its domain and code everywhere.
extension Error where Self: CustomNSError {
  public var _domain: String { return Self.errorDomain }
  public var _code: Int { return errorCode }
}
extension Error where Self: CustomNSError, Self: RawRepresentable, Self.RawValue: FixedWidthInteger {
  public var _code: Int { return errorCode }
}

public protocol RecoverableError: Error {
  var recoveryOptions: [String] { get }
  func attemptRecovery(optionIndex recoveryOptionIndex: Int, resultHandler handler: @escaping (_ recovered: Bool) -> Void)
  func attemptRecovery(optionIndex recoveryOptionIndex: Int) -> Bool
}

extension RecoverableError {
  public func attemptRecovery(optionIndex recoveryOptionIndex: Int, resultHandler handler: @escaping (_ recovered: Bool) -> Void) {
    handler(attemptRecovery(optionIndex: recoveryOptionIndex))
  }
}

public protocol _ObjectiveCBridgeableError: Error {
  init?(_bridgedNSError: __shared NSError)
}

/// An imported enum of error codes that is an error itself.
public protocol _BridgedNSError: _ObjectiveCBridgeableError, RawRepresentable, Hashable where RawValue: FixedWidthInteger {
  static var _nsErrorDomain: String { get }
}
extension _BridgedNSError {
  public var _domain: String { return Self._nsErrorDomain }
  public var _code: Int { return Int(rawValue) }
  public init?(_bridgedNSError: __shared NSError) {
    guard _bridgedNSError.domain == Self._nsErrorDomain else { return nil }
    self.init(rawValue: RawValue(_bridgedNSError.code))
  }
  public func hash(into hasher: inout Hasher) { hasher.combine(_code) }
}

public protocol _ErrorCodeProtocol: Equatable {
  associatedtype _ErrorType: _BridgedStoredNSError where _ErrorType.Code == Self
}

extension _ErrorCodeProtocol {
  /// Lets `catch CocoaError.fileNoSuchFile` match a thrown error.
  public static func ~= (match: Self, error: Error) -> Bool {
    guard let specific = error as? Self._ErrorType else { return false }
    return match == specific.code
  }
}

public protocol _BridgedStoredNSError: CustomNSError, _ObjectiveCBridgeableError, Hashable {
  associatedtype Code: _ErrorCodeProtocol, RawRepresentable where Code.RawValue: FixedWidthInteger
  var _nsError: NSError { get }
  init(_nsError error: NSError)
}

extension _BridgedStoredNSError {
  public init?(_bridgedNSError error: __shared NSError) {
    guard error.domain == Self.errorDomain else { return nil }
    self.init(_nsError: error)
  }
  public init(_ code: Code, userInfo: [String: Any] = [:]) {
    self.init(_nsError: NSError(domain: Self.errorDomain, code: numericCast(code.rawValue), userInfo: userInfo))
  }
  public var code: Code { return Code(rawValue: numericCast(_nsError.code))! }
  public var errorCode: Int { return _nsError.code }
  public var errorUserInfo: [String: Any] { return _nsError.userInfo }
  public var userInfo: [String: Any] { return errorUserInfo }
  public var localizedDescription: String { return _nsError.localizedDescription }
  public var _domain: String { return Self.errorDomain }
  public var _code: Int { return _nsError.code }
  public func _getEmbeddedNSError() -> AnyObject? { return _nsError }
  public static func == (a: Self, b: Self) -> Bool { return a._nsError.isEqual(b._nsError) }
  public func hash(into hasher: inout Hasher) { hasher.combine(_nsError.code) }
}

extension Error {
  public var localizedDescription: String {
    if let e = self as? LocalizedError, let d = e.errorDescription { return d }
    return _convertErrorToNSError(self).localizedDescription
  }
}

// MARK: - CocoaError

public struct CocoaError: _BridgedStoredNSError {
  public let _nsError: NSError
  public init(_nsError error: NSError) { _nsError = error }
  public static var errorDomain: String { return NSCocoaErrorDomain }

  public struct Code: RawRepresentable, Hashable, _ErrorCodeProtocol, Sendable {
    public typealias _ErrorType = CocoaError
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static var fileNoSuchFile: Code { return Code(rawValue: 4) }
    public static var fileLocking: Code { return Code(rawValue: 255) }
    public static var fileReadUnknown: Code { return Code(rawValue: 256) }
    public static var fileReadNoPermission: Code { return Code(rawValue: 257) }
    public static var fileReadInvalidFileName: Code { return Code(rawValue: 258) }
    public static var fileReadCorruptFile: Code { return Code(rawValue: 259) }
    public static var fileReadNoSuchFile: Code { return Code(rawValue: 260) }
    public static var fileReadInapplicableStringEncoding: Code { return Code(rawValue: 261) }
    public static var fileReadUnsupportedScheme: Code { return Code(rawValue: 262) }
    public static var fileReadTooLarge: Code { return Code(rawValue: 263) }
    public static var fileReadUnknownStringEncoding: Code { return Code(rawValue: 264) }
    public static var fileWriteUnknown: Code { return Code(rawValue: 512) }
    public static var fileWriteNoPermission: Code { return Code(rawValue: 513) }
    public static var fileWriteInvalidFileName: Code { return Code(rawValue: 514) }
    public static var fileWriteFileExists: Code { return Code(rawValue: 516) }
    public static var fileWriteInapplicableStringEncoding: Code { return Code(rawValue: 517) }
    public static var fileWriteUnsupportedScheme: Code { return Code(rawValue: 518) }
    public static var fileWriteOutOfSpace: Code { return Code(rawValue: 640) }
    public static var fileWriteVolumeReadOnly: Code { return Code(rawValue: 642) }
    public static var keyValueValidation: Code { return Code(rawValue: 1024) }
    public static var formatting: Code { return Code(rawValue: 2048) }
    public static var userCancelled: Code { return Code(rawValue: 3072) }
    public static var featureUnsupported: Code { return Code(rawValue: 3328) }
    public static var propertyListReadCorrupt: Code { return Code(rawValue: 3840) }
    public static var propertyListReadUnknownVersion: Code { return Code(rawValue: 3841) }
    public static var propertyListReadStream: Code { return Code(rawValue: 3842) }
    public static var propertyListWriteStream: Code { return Code(rawValue: 3851) }
    public static var propertyListWriteInvalid: Code { return Code(rawValue: 3852) }
    public static var executableNotLoadable: Code { return Code(rawValue: 3584) }
    public static var coderReadCorrupt: Code { return Code(rawValue: 4864) }
    public static var coderValueNotFound: Code { return Code(rawValue: 4865) }
    public static var coderInvalidValue: Code { return Code(rawValue: 4866) }
    public static var fileManagerUnmountUnknown: Code { return Code(rawValue: 768) }
    public static var fileManagerUnmountBusy: Code { return Code(rawValue: 769) }
    public static var executableArchitectureMismatch: Code { return Code(rawValue: 3585) }
    public static var executableRuntimeMismatch: Code { return Code(rawValue: 3586) }
    public static var executableLoad: Code { return Code(rawValue: 3587) }
    public static var executableLink: Code { return Code(rawValue: 3588) }
    public static var xpcConnectionInterrupted: Code { return Code(rawValue: 4097) }
    public static var xpcConnectionInvalid: Code { return Code(rawValue: 4099) }
    public static var xpcConnectionReplyInvalid: Code { return Code(rawValue: 4101) }
    public static var ubiquitousFileUnavailable: Code { return Code(rawValue: 4353) }
    public static var ubiquitousFileNotUploadedDueToQuota: Code { return Code(rawValue: 4354) }
    public static var ubiquitousFileUbiquityServerNotAvailable: Code { return Code(rawValue: 4355) }
    public static var userActivityHandoffFailed: Code { return Code(rawValue: 4608) }
    public static var userActivityConnectionUnavailable: Code { return Code(rawValue: 4609) }
    public static var userActivityRemoteApplicationTimedOut: Code { return Code(rawValue: 4610) }
    public static var userActivityHandoffUserInfoTooLarge: Code { return Code(rawValue: 4611) }
    public static var bundleOnDemandResourceOutOfSpace: Code { return Code(rawValue: 4992) }
    public static var bundleOnDemandResourceExceededMaximumSize: Code { return Code(rawValue: 4993) }
    public static var bundleOnDemandResourceInvalidTag: Code { return Code(rawValue: 4994) }
  }

  public static var fileNoSuchFile: Code { return .fileNoSuchFile }
  public static var fileReadNoSuchFile: Code { return .fileReadNoSuchFile }
  public static var fileReadNoPermission: Code { return .fileReadNoPermission }
  public static var fileReadUnknown: Code { return .fileReadUnknown }
  public static var fileReadCorruptFile: Code { return .fileReadCorruptFile }
  public static var fileWriteFileExists: Code { return .fileWriteFileExists }
  public static var fileWriteUnknown: Code { return .fileWriteUnknown }
  public static var fileWriteNoPermission: Code { return .fileWriteNoPermission }
  public static var userCancelled: Code { return .userCancelled }
  public static var featureUnsupported: Code { return .featureUnsupported }
  public static var coderInvalidValue: Code { return .coderInvalidValue }
  public static var coderReadCorrupt: Code { return .coderReadCorrupt }
  public static var coderValueNotFound: Code { return .coderValueNotFound }

  public static var fileLocking: Code { return .fileLocking }
  public static var fileReadInvalidFileName: Code { return .fileReadInvalidFileName }
  public static var fileReadInapplicableStringEncoding: Code { return .fileReadInapplicableStringEncoding }
  public static var fileReadUnsupportedScheme: Code { return .fileReadUnsupportedScheme }
  public static var fileReadTooLarge: Code { return .fileReadTooLarge }
  public static var fileReadUnknownStringEncoding: Code { return .fileReadUnknownStringEncoding }
  public static var fileWriteInvalidFileName: Code { return .fileWriteInvalidFileName }
  public static var fileWriteInapplicableStringEncoding: Code { return .fileWriteInapplicableStringEncoding }
  public static var fileWriteUnsupportedScheme: Code { return .fileWriteUnsupportedScheme }
  public static var fileWriteOutOfSpace: Code { return .fileWriteOutOfSpace }
  public static var fileWriteVolumeReadOnly: Code { return .fileWriteVolumeReadOnly }
  public static var keyValueValidation: Code { return .keyValueValidation }
  public static var formatting: Code { return .formatting }
  public static var propertyListReadCorrupt: Code { return .propertyListReadCorrupt }
  public static var propertyListReadUnknownVersion: Code { return .propertyListReadUnknownVersion }
  public static var propertyListReadStream: Code { return .propertyListReadStream }
  public static var propertyListWriteStream: Code { return .propertyListWriteStream }
  public static var propertyListWriteInvalid: Code { return .propertyListWriteInvalid }
  public static var executableNotLoadable: Code { return .executableNotLoadable }
  public static var fileManagerUnmountUnknown: Code { return .fileManagerUnmountUnknown }
  public static var fileManagerUnmountBusy: Code { return .fileManagerUnmountBusy }
  public static var executableArchitectureMismatch: Code { return .executableArchitectureMismatch }
  public static var executableRuntimeMismatch: Code { return .executableRuntimeMismatch }
  public static var executableLoad: Code { return .executableLoad }
  public static var executableLink: Code { return .executableLink }
  public static var xpcConnectionInterrupted: Code { return .xpcConnectionInterrupted }
  public static var xpcConnectionInvalid: Code { return .xpcConnectionInvalid }
  public static var xpcConnectionReplyInvalid: Code { return .xpcConnectionReplyInvalid }
  public static var ubiquitousFileUnavailable: Code { return .ubiquitousFileUnavailable }
  public static var ubiquitousFileNotUploadedDueToQuota: Code { return .ubiquitousFileNotUploadedDueToQuota }
  public static var ubiquitousFileUbiquityServerNotAvailable: Code { return .ubiquitousFileUbiquityServerNotAvailable }
  public static var userActivityHandoffFailed: Code { return .userActivityHandoffFailed }
  public static var userActivityConnectionUnavailable: Code { return .userActivityConnectionUnavailable }
  public static var userActivityRemoteApplicationTimedOut: Code { return .userActivityRemoteApplicationTimedOut }
  public static var userActivityHandoffUserInfoTooLarge: Code { return .userActivityHandoffUserInfoTooLarge }
  public static var bundleOnDemandResourceOutOfSpace: Code { return .bundleOnDemandResourceOutOfSpace }
  public static var bundleOnDemandResourceExceededMaximumSize: Code { return .bundleOnDemandResourceExceededMaximumSize }
  public static var bundleOnDemandResourceInvalidTag: Code { return .bundleOnDemandResourceInvalidTag }

  /// Whether the code is in the range each kind of error has.
  private func _in(_ range: ClosedRange<Int>) -> Bool { return range.contains(_nsError.code) }
  public var isFileError: Bool { return _in(0...1023) }
  public var isValidationError: Bool { return _in(1024...2047) }
  public var isFormattingError: Bool { return _in(2048...2559) }
  public var isExecutableError: Bool { return _in(3584...3839) }
  public var isPropertyListError: Bool { return _in(3840...4095) }
  public var isXPCConnectionError: Bool { return _in(4096...4224) }
  public var isUbiquitousFileError: Bool { return _in(4352...4607) }
  public var isUserActivityError: Bool { return _in(4608...4863) }
  public var isCoderError: Bool { return _in(4864...4991) }

  public static func error(_ code: CocoaError.Code, userInfo: [AnyHashable: Any]? = nil, url: URL? = nil) -> Error {
    var info = userInfo as? [String: Any] ?? [:]
    if let url { info[NSURLErrorKey] = url }
    return NSError(domain: NSCocoaErrorDomain, code: code.rawValue, userInfo: info.isEmpty ? nil : info)
  }
  public var url: URL? { return _nsError.userInfo[NSURLErrorKey] as? URL }
  public var stringEncoding: String.Encoding? {
    return (_nsError.userInfo[NSStringEncodingErrorKey] as? NSNumber).map { String.Encoding(rawValue: $0.uintValue) }
  }
  public var filePath: String? { return _nsError.userInfo[NSFilePathErrorKey] as? String }
  public var underlying: Error? { return _nsError.userInfo[NSUnderlyingErrorKey] as? NSError }
}

// MARK: - POSIXError

public struct POSIXError: _BridgedStoredNSError {
  public let _nsError: NSError
  public init(_nsError error: NSError) { _nsError = error }
  public static var errorDomain: String { return NSPOSIXErrorDomain }
  public typealias Code = POSIXErrorCode

  public static var EPERM: POSIXErrorCode { return .EPERM }
  public static var ENOENT: POSIXErrorCode { return .ENOENT }
  public static var ESRCH: POSIXErrorCode { return .ESRCH }
  public static var EINTR: POSIXErrorCode { return .EINTR }
  public static var EIO: POSIXErrorCode { return .EIO }
  public static var ENXIO: POSIXErrorCode { return .ENXIO }
  public static var E2BIG: POSIXErrorCode { return .E2BIG }
  public static var ENOEXEC: POSIXErrorCode { return .ENOEXEC }
  public static var EBADF: POSIXErrorCode { return .EBADF }
  public static var ECHILD: POSIXErrorCode { return .ECHILD }
  public static var EDEADLK: POSIXErrorCode { return .EDEADLK }
  public static var ENOMEM: POSIXErrorCode { return .ENOMEM }
  public static var EACCES: POSIXErrorCode { return .EACCES }
  public static var EFAULT: POSIXErrorCode { return .EFAULT }
  public static var ENOTBLK: POSIXErrorCode { return .ENOTBLK }
  public static var EBUSY: POSIXErrorCode { return .EBUSY }
  public static var EEXIST: POSIXErrorCode { return .EEXIST }
  public static var EXDEV: POSIXErrorCode { return .EXDEV }
  public static var ENODEV: POSIXErrorCode { return .ENODEV }
  public static var ENOTDIR: POSIXErrorCode { return .ENOTDIR }
  public static var EISDIR: POSIXErrorCode { return .EISDIR }
  public static var EINVAL: POSIXErrorCode { return .EINVAL }
  public static var ENFILE: POSIXErrorCode { return .ENFILE }
  public static var EMFILE: POSIXErrorCode { return .EMFILE }
  public static var ENOTTY: POSIXErrorCode { return .ENOTTY }
  public static var ETXTBSY: POSIXErrorCode { return .ETXTBSY }
  public static var EFBIG: POSIXErrorCode { return .EFBIG }
  public static var ENOSPC: POSIXErrorCode { return .ENOSPC }
  public static var ESPIPE: POSIXErrorCode { return .ESPIPE }
  public static var EROFS: POSIXErrorCode { return .EROFS }
  public static var EMLINK: POSIXErrorCode { return .EMLINK }
  public static var EPIPE: POSIXErrorCode { return .EPIPE }
  public static var EDOM: POSIXErrorCode { return .EDOM }
  public static var ERANGE: POSIXErrorCode { return .ERANGE }
  public static var EAGAIN: POSIXErrorCode { return .EAGAIN }
  public static var EINPROGRESS: POSIXErrorCode { return .EINPROGRESS }
  public static var EALREADY: POSIXErrorCode { return .EALREADY }
  public static var ENOTSOCK: POSIXErrorCode { return .ENOTSOCK }
  public static var EDESTADDRREQ: POSIXErrorCode { return .EDESTADDRREQ }
  public static var EMSGSIZE: POSIXErrorCode { return .EMSGSIZE }
  public static var EPROTOTYPE: POSIXErrorCode { return .EPROTOTYPE }
  public static var ENOPROTOOPT: POSIXErrorCode { return .ENOPROTOOPT }
  public static var EPROTONOSUPPORT: POSIXErrorCode { return .EPROTONOSUPPORT }
  public static var ESOCKTNOSUPPORT: POSIXErrorCode { return .ESOCKTNOSUPPORT }
  public static var ENOTSUP: POSIXErrorCode { return .ENOTSUP }
  public static var EPFNOSUPPORT: POSIXErrorCode { return .EPFNOSUPPORT }
  public static var EAFNOSUPPORT: POSIXErrorCode { return .EAFNOSUPPORT }
  public static var EADDRINUSE: POSIXErrorCode { return .EADDRINUSE }
  public static var EADDRNOTAVAIL: POSIXErrorCode { return .EADDRNOTAVAIL }
  public static var ENETDOWN: POSIXErrorCode { return .ENETDOWN }
  public static var ENETUNREACH: POSIXErrorCode { return .ENETUNREACH }
  public static var ENETRESET: POSIXErrorCode { return .ENETRESET }
  public static var ECONNABORTED: POSIXErrorCode { return .ECONNABORTED }
  public static var ECONNRESET: POSIXErrorCode { return .ECONNRESET }
  public static var ENOBUFS: POSIXErrorCode { return .ENOBUFS }
  public static var EISCONN: POSIXErrorCode { return .EISCONN }
  public static var ENOTCONN: POSIXErrorCode { return .ENOTCONN }
  public static var ESHUTDOWN: POSIXErrorCode { return .ESHUTDOWN }
  public static var ETOOMANYREFS: POSIXErrorCode { return .ETOOMANYREFS }
  public static var ETIMEDOUT: POSIXErrorCode { return .ETIMEDOUT }
  public static var ECONNREFUSED: POSIXErrorCode { return .ECONNREFUSED }
  public static var ELOOP: POSIXErrorCode { return .ELOOP }
  public static var ENAMETOOLONG: POSIXErrorCode { return .ENAMETOOLONG }
  public static var EHOSTDOWN: POSIXErrorCode { return .EHOSTDOWN }
  public static var EHOSTUNREACH: POSIXErrorCode { return .EHOSTUNREACH }
  public static var ENOTEMPTY: POSIXErrorCode { return .ENOTEMPTY }
  public static var EPROCLIM: POSIXErrorCode { return .EPROCLIM }
  public static var EUSERS: POSIXErrorCode { return .EUSERS }
  public static var EDQUOT: POSIXErrorCode { return .EDQUOT }
  public static var ESTALE: POSIXErrorCode { return .ESTALE }
  public static var EREMOTE: POSIXErrorCode { return .EREMOTE }
  public static var EBADRPC: POSIXErrorCode { return .EBADRPC }
  public static var ERPCMISMATCH: POSIXErrorCode { return .ERPCMISMATCH }
  public static var EPROGUNAVAIL: POSIXErrorCode { return .EPROGUNAVAIL }
  public static var EPROGMISMATCH: POSIXErrorCode { return .EPROGMISMATCH }
  public static var EPROCUNAVAIL: POSIXErrorCode { return .EPROCUNAVAIL }
  public static var ENOLCK: POSIXErrorCode { return .ENOLCK }
  public static var ENOSYS: POSIXErrorCode { return .ENOSYS }
  public static var EFTYPE: POSIXErrorCode { return .EFTYPE }
  public static var EAUTH: POSIXErrorCode { return .EAUTH }
  public static var ENEEDAUTH: POSIXErrorCode { return .ENEEDAUTH }
  public static var EPWROFF: POSIXErrorCode { return .EPWROFF }
  public static var EDEVERR: POSIXErrorCode { return .EDEVERR }
  public static var EOVERFLOW: POSIXErrorCode { return .EOVERFLOW }
  public static var EBADEXEC: POSIXErrorCode { return .EBADEXEC }
  public static var EBADARCH: POSIXErrorCode { return .EBADARCH }
  public static var ESHLIBVERS: POSIXErrorCode { return .ESHLIBVERS }
  public static var EBADMACHO: POSIXErrorCode { return .EBADMACHO }
  public static var ECANCELED: POSIXErrorCode { return .ECANCELED }
  public static var EIDRM: POSIXErrorCode { return .EIDRM }
  public static var ENOMSG: POSIXErrorCode { return .ENOMSG }
  public static var EILSEQ: POSIXErrorCode { return .EILSEQ }
  public static var ENOATTR: POSIXErrorCode { return .ENOATTR }
  public static var EBADMSG: POSIXErrorCode { return .EBADMSG }
  public static var EMULTIHOP: POSIXErrorCode { return .EMULTIHOP }
  public static var ENODATA: POSIXErrorCode { return .ENODATA }
  public static var ENOLINK: POSIXErrorCode { return .ENOLINK }
  public static var ENOSR: POSIXErrorCode { return .ENOSR }
  public static var ENOSTR: POSIXErrorCode { return .ENOSTR }
  public static var EPROTO: POSIXErrorCode { return .EPROTO }
  public static var ETIME: POSIXErrorCode { return .ETIME }
  public static var EOPNOTSUPP: POSIXErrorCode { return .EOPNOTSUPP }
  public static var ENOPOLICY: POSIXErrorCode { return .ENOPOLICY }
  public static var ENOTRECOVERABLE: POSIXErrorCode { return .ENOTRECOVERABLE }
  public static var EOWNERDEAD: POSIXErrorCode { return .EOWNERDEAD }
  public static var EQFULL: POSIXErrorCode { return .EQFULL }
}

extension POSIXErrorCode: _ErrorCodeProtocol {
  public typealias _ErrorType = POSIXError
}

// MARK: - URLError

public struct URLError: _BridgedStoredNSError {
  public let _nsError: NSError
  public init(_nsError error: NSError) { _nsError = error }
  public static var errorDomain: String { return NSURLErrorDomain }

  public struct Code: RawRepresentable, Hashable, _ErrorCodeProtocol, Sendable {
    public typealias _ErrorType = URLError
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static var unknown: Code { return Code(rawValue: -1) }
    public static var cancelled: Code { return Code(rawValue: -999) }
    public static var badURL: Code { return Code(rawValue: -1000) }
    public static var timedOut: Code { return Code(rawValue: -1001) }
    public static var unsupportedURL: Code { return Code(rawValue: -1002) }
    public static var cannotFindHost: Code { return Code(rawValue: -1003) }
    public static var cannotConnectToHost: Code { return Code(rawValue: -1004) }
    public static var networkConnectionLost: Code { return Code(rawValue: -1005) }
    public static var dnsLookupFailed: Code { return Code(rawValue: -1006) }
    public static var httpTooManyRedirects: Code { return Code(rawValue: -1007) }
    public static var resourceUnavailable: Code { return Code(rawValue: -1008) }
    public static var notConnectedToInternet: Code { return Code(rawValue: -1009) }
    public static var redirectToNonExistentLocation: Code { return Code(rawValue: -1010) }
    public static var badServerResponse: Code { return Code(rawValue: -1011) }
    public static var userCancelledAuthentication: Code { return Code(rawValue: -1012) }
    public static var userAuthenticationRequired: Code { return Code(rawValue: -1013) }
    public static var zeroByteResource: Code { return Code(rawValue: -1014) }
    public static var cannotDecodeRawData: Code { return Code(rawValue: -1015) }
    public static var cannotDecodeContentData: Code { return Code(rawValue: -1016) }
    public static var cannotParseResponse: Code { return Code(rawValue: -1017) }
    public static var fileDoesNotExist: Code { return Code(rawValue: -1100) }
    public static var fileIsDirectory: Code { return Code(rawValue: -1101) }
    public static var noPermissionsToReadFile: Code { return Code(rawValue: -1102) }
    public static var dataLengthExceedsMaximum: Code { return Code(rawValue: -1103) }
    public static var secureConnectionFailed: Code { return Code(rawValue: -1200) }
    public static var serverCertificateHasBadDate: Code { return Code(rawValue: -1201) }
    public static var serverCertificateUntrusted: Code { return Code(rawValue: -1202) }
    public static var serverCertificateHasUnknownRoot: Code { return Code(rawValue: -1203) }
    public static var serverCertificateNotYetValid: Code { return Code(rawValue: -1204) }
    public static var clientCertificateRejected: Code { return Code(rawValue: -1205) }
    public static var clientCertificateRequired: Code { return Code(rawValue: -1206) }
    public static var cannotLoadFromNetwork: Code { return Code(rawValue: -2000) }
    public static var backgroundSessionRequiresSharedContainer: Code { return Code(rawValue: -995) }
    public static var backgroundSessionInUseByAnotherProcess: Code { return Code(rawValue: -996) }
    public static var backgroundSessionWasDisconnected: Code { return Code(rawValue: -997) }
    public static var internationalRoamingOff: Code { return Code(rawValue: -1018) }
    public static var callIsActive: Code { return Code(rawValue: -1019) }
    public static var dataNotAllowed: Code { return Code(rawValue: -1020) }
    public static var requestBodyStreamExhausted: Code { return Code(rawValue: -1021) }
    public static var appTransportSecurityRequiresSecureConnection: Code { return Code(rawValue: -1022) }
    public static var cannotCreateFile: Code { return Code(rawValue: -3000) }
    public static var cannotOpenFile: Code { return Code(rawValue: -3001) }
    public static var cannotCloseFile: Code { return Code(rawValue: -3002) }
    public static var cannotWriteToFile: Code { return Code(rawValue: -3003) }
    public static var cannotRemoveFile: Code { return Code(rawValue: -3004) }
    public static var cannotMoveFile: Code { return Code(rawValue: -3005) }
    public static var downloadDecodingFailedMidStream: Code { return Code(rawValue: -3006) }
    public static var downloadDecodingFailedToComplete: Code { return Code(rawValue: -3007) }
  }

  public static var unknown: Code { return .unknown }
  public static var cancelled: Code { return .cancelled }
  public static var badURL: Code { return .badURL }
  public static var timedOut: Code { return .timedOut }
  public static var unsupportedURL: Code { return .unsupportedURL }
  public static var cannotFindHost: Code { return .cannotFindHost }
  public static var cannotConnectToHost: Code { return .cannotConnectToHost }
  public static var networkConnectionLost: Code { return .networkConnectionLost }
  public static var dnsLookupFailed: Code { return .dnsLookupFailed }
  public static var httpTooManyRedirects: Code { return .httpTooManyRedirects }
  public static var resourceUnavailable: Code { return .resourceUnavailable }
  public static var notConnectedToInternet: Code { return .notConnectedToInternet }
  public static var redirectToNonExistentLocation: Code { return .redirectToNonExistentLocation }
  public static var badServerResponse: Code { return .badServerResponse }
  public static var userCancelledAuthentication: Code { return .userCancelledAuthentication }
  public static var userAuthenticationRequired: Code { return .userAuthenticationRequired }
  public static var zeroByteResource: Code { return .zeroByteResource }
  public static var cannotDecodeRawData: Code { return .cannotDecodeRawData }
  public static var cannotDecodeContentData: Code { return .cannotDecodeContentData }
  public static var cannotParseResponse: Code { return .cannotParseResponse }
  public static var fileDoesNotExist: Code { return .fileDoesNotExist }
  public static var fileIsDirectory: Code { return .fileIsDirectory }
  public static var noPermissionsToReadFile: Code { return .noPermissionsToReadFile }
  public static var dataLengthExceedsMaximum: Code { return .dataLengthExceedsMaximum }
  public static var secureConnectionFailed: Code { return .secureConnectionFailed }
  public static var serverCertificateHasBadDate: Code { return .serverCertificateHasBadDate }
  public static var serverCertificateUntrusted: Code { return .serverCertificateUntrusted }
  public static var serverCertificateHasUnknownRoot: Code { return .serverCertificateHasUnknownRoot }
  public static var serverCertificateNotYetValid: Code { return .serverCertificateNotYetValid }
  public static var clientCertificateRejected: Code { return .clientCertificateRejected }
  public static var clientCertificateRequired: Code { return .clientCertificateRequired }
  public static var cannotLoadFromNetwork: Code { return .cannotLoadFromNetwork }
  public static var backgroundSessionRequiresSharedContainer: Code { return .backgroundSessionRequiresSharedContainer }
  public static var backgroundSessionInUseByAnotherProcess: Code { return .backgroundSessionInUseByAnotherProcess }
  public static var backgroundSessionWasDisconnected: Code { return .backgroundSessionWasDisconnected }
  public static var internationalRoamingOff: Code { return .internationalRoamingOff }
  public static var callIsActive: Code { return .callIsActive }
  public static var dataNotAllowed: Code { return .dataNotAllowed }
  public static var requestBodyStreamExhausted: Code { return .requestBodyStreamExhausted }
  public static var appTransportSecurityRequiresSecureConnection: Code { return .appTransportSecurityRequiresSecureConnection }
  public static var cannotCreateFile: Code { return .cannotCreateFile }
  public static var cannotOpenFile: Code { return .cannotOpenFile }
  public static var cannotCloseFile: Code { return .cannotCloseFile }
  public static var cannotWriteToFile: Code { return .cannotWriteToFile }
  public static var cannotRemoveFile: Code { return .cannotRemoveFile }
  public static var cannotMoveFile: Code { return .cannotMoveFile }
  public static var downloadDecodingFailedMidStream: Code { return .downloadDecodingFailedMidStream }
  public static var downloadDecodingFailedToComplete: Code { return .downloadDecodingFailedToComplete }

  public var failureURLString: String? { return _nsError.userInfo[NSURLErrorFailingURLStringErrorKey] as? String }
  public var failingURL: URL? {
    return (_nsError.userInfo[NSURLErrorFailingURLErrorKey] as? NSURL).map { URL(_nsurl: $0) }
  }
}

/// Called by the runtime's dynamic casts for `nsError as? CocoaError` and
/// the like (a thrown CocoaError travels as its NSError).
@_silgen_name("_bitten_bridgeNSErrorToValue")
public func _bitten_bridgeNSErrorToValue<T>(_ error: NSError, _ target: UnsafeMutablePointer<T>) -> Bool {
  guard let bridgeable = T.self as? _ObjectiveCBridgeableError.Type,
        let value = bridgeable.init(_bridgedNSError: error) else { return false }
  target.initialize(to: value as! T)
  return true
}

extension CFError: Error {
  public var _domain: String { return (self as AnyObject as! NSError).domain }
  public var _code: Int { return (self as AnyObject as! NSError).code }
  public var _userInfo: AnyObject? { return (self as AnyObject as! NSError).userInfo as NSDictionary }
  public func _getEmbeddedNSError() -> AnyObject? { return self }
}

// MARK: - Error <-> NSError (the compiler calls these for `as NSError`)

public func _convertErrorToNSError(_ error: Error) -> NSError {
  if let embedded = error._getEmbeddedNSError() as? NSError { return embedded }
  if type(of: error) is NSError.Type, let ns = error as? NSError { return ns }
  let domain: String
  let code: Int
  var info: [String: Any] = [:]
  if let custom = error as? CustomNSError {
    domain = type(of: custom).errorDomain
    code = custom.errorCode
    info = custom.errorUserInfo
  } else {
    domain = error._domain
    code = error._code
  }
  if let localized = error as? LocalizedError {
    if let d = localized.errorDescription { info[NSLocalizedDescriptionKey] = d }
    if let r = localized.failureReason { info[NSLocalizedFailureReasonErrorKey] = r }
  }
  return NSError(domain: domain, code: code, userInfo: info.isEmpty ? nil : info)
}

public func _convertNSErrorToError(_ error: NSError?) -> Error {
  if let e = error { return e }
  return NSError._bn_error(withDomain: "Foundation._GenericObjCError", code: 0, filePath: nil, underlyingPOSIX: 0)
}

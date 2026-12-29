// WebKit's Swift library: scripts' results as Result.
@_exported import WebKit
import Foundation

extension WKWebView {
  private func _result(_ handler: ((Result<Any, Error>) -> Void)?) -> ((Any?, Error?) -> Void)? {
    guard let handler = handler else { return nil }
    return { value, error in handler(error.map { .failure($0) } ?? .success(value ?? NSNull())) }
  }
  public func callAsyncJavaScript(
    _ functionBody: String, arguments: [String: Any] = [:], in frame: WKFrameInfo? = nil, in contentWorld: WKContentWorld,
    completionHandler: ((Result<Any, Error>) -> Void)? = nil
  ) {
    __callAsyncJavaScript(functionBody, arguments: arguments, inFrame: frame, in: contentWorld, completionHandler: _result(completionHandler))
  }
  public func evaluateJavaScript(
    _ javaScript: String, in frame: WKFrameInfo? = nil, in contentWorld: WKContentWorld,
    completionHandler: ((Result<Any, Error>) -> Void)? = nil
  ) {
    __evaluateJavaScript(javaScript, inFrame: frame, in: contentWorld, completionHandler: _result(completionHandler))
  }
}

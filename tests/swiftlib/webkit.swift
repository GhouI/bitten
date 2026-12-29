// The Swift side of running a script: there is no engine, and the handler
// hears so.
import AppKit
import WebKit

@_silgen_name("swl_webkit") public func webkitScripts() -> Int {
  let view = WKWebView(frame: NSMakeRect(0, 0, 10, 10), configuration: WKWebViewConfiguration())
  var heard = 0
  view.callAsyncJavaScript("return a", arguments: ["a": 1], in: nil, in: WKContentWorld.page) { result in
    if case .failure(let error) = result, (error as NSError).domain == WKErrorDomain { heard += 1 }
  }
  view.evaluateJavaScript("1", in: nil, in: WKContentWorld.defaultClient) { result in
    if case .failure = result { heard += 2 }
  }
  for _ in 0..<200 where heard != 3 { RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.01)) }
  return heard
}

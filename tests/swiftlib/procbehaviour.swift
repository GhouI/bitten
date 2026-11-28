// Process: launching with arguments, environment, working directory, piped
// input and output, exit statuses and signals, launch failures, termination
// handlers and terminate(); Pipe and FileHandle basics, against swift-foundation
// on Linux (expected strings made by running the same cases there).
import Foundation

func run(_ path: String, _ args: [String], env: [String: String]? = nil, cwd: String? = nil, input: String? = nil) -> String {
  let p = Process()
  p.executableURL = URL(fileURLWithPath: path)
  p.arguments = args
  if let env { p.environment = env }
  if let cwd { p.currentDirectoryURL = URL(fileURLWithPath: cwd) }
  let out = Pipe(), err = Pipe()
  p.standardOutput = out
  p.standardError = err
  var inPipe: Pipe? = nil
  if input != nil { inPipe = Pipe(); p.standardInput = inPipe }
  do { try p.run() } catch { return "launch error" }
  if let input, let inPipe {
    inPipe.fileHandleForWriting.write(input.data(using: .utf8)!)
    try? inPipe.fileHandleForWriting.close()
  }
  let o = out.fileHandleForReading.readDataToEndOfFile()
  let e = err.fileHandleForReading.readDataToEndOfFile()
  p.waitUntilExit()
  return "status \(p.terminationStatus) reason \(p.terminationReason == .exit ? "exit" : "signal") out \(String(decoding: o, as: UTF8.self).debugDescription) err \(String(decoding: e, as: UTF8.self).debugDescription) running \(p.isRunning)"
}

func processCases() -> [String] {
  var out: [String] = []
  func add(_ s: String) { out.append(s) }
  add(run("/bin/echo", ["hello", "world"]))
  add(run("/bin/sh", ["-c", "echo out; echo err >&2; exit 3"]))
  add(run("/bin/sh", ["-c", "echo $FOO-$BAR"], env: ["FOO": "f", "BAR": "b"]))
  add(run("/bin/sh", ["-c", "pwd"], cwd: "/tmp"))
  add(run("/bin/cat", [], input: "piped input\nline2"))
  add(run("/bin/sh", ["-c", "kill -TERM $$"]))
  add(run("/nonexistent/tool", []))
  add(run("/bin/sh", ["-c", "printf 'a\\0b'"]))
  // termination handler and interrupt/terminate
  let p = Process()
  p.executableURL = URL(fileURLWithPath: "/bin/sleep")
  p.arguments = ["10"]
  let sem = DispatchSemaphore(value: 0)
  var handlerStatus: Int32 = -1
  p.terminationHandler = { proc in handlerStatus = proc.terminationStatus; sem.signal() }
  try? p.run()
  let pidPositive = p.processIdentifier > 0
  let wasRunning = p.isRunning
  p.terminate()
  _ = sem.wait(timeout: .now() + 5)
  add("terminate \(pidPositive) \(wasRunning) \(handlerStatus) \(p.terminationReason == .uncaughtSignal) \(p.isRunning)")
  // launchedProcess convenience and ProcessInfo
  let q = try? Process.run(URL(fileURLWithPath: "/bin/true"), arguments: [])
  q?.waitUntilExit()
  add("convenience \(q?.terminationStatus ?? -1)")
  // pipes and file handles
  let pipe = Pipe()
  pipe.fileHandleForWriting.write("abc".data(using: .utf8)!)
  try? pipe.fileHandleForWriting.close()
  add("pipe \(String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self))")
  let fh = FileHandle(forReadingAtPath: "/etc/hostname") != nil || FileHandle(forReadingAtPath: "/etc/hosts") != nil
  add("filehandle \(fh) \(FileHandle(forReadingAtPath: "/nonexistent") == nil)")
  return out
}

let expected_procbehaviour: [String] = [
  "status 0 reason exit out \"hello world\\n\" err \"\" running false",
  "status 3 reason exit out \"out\\n\" err \"err\\n\" running false",
  "status 0 reason exit out \"f-b\\n\" err \"\" running false",
  "status 0 reason exit out \"/tmp\\n\" err \"\" running false",
  "status 0 reason exit out \"piped input\\nline2\" err \"\" running false",
  "status 15 reason signal out \"\" err \"\" running false",
  "launch error",
  "status 0 reason exit out \"a\\0b\" err \"\" running false",
  "terminate true true 15 true false",
  "convenience 0",
  "pipe abc",
  "filehandle true true",
]


@_silgen_name("swl_procbehaviour_all") public func procbehaviourAll() -> Int {
  let got = processCases()
  if got.count != expected_procbehaviour.count {
    print("procbehaviour: \(got.count) cases, \(expected_procbehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_procbehaviour).enumerated() where g != e {
    print("procbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}

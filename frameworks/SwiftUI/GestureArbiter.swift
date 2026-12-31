// Decides which of the gestures around a press is the one that counts, and
// carries the press to the control under it.

import AppKit
import CoreGraphics
import Foundation

extension _HostingViewBase {
  /// Follows a press from the button going down until every gesture has
  /// ended or failed, which can be some time after the last click.
  func _press(_ event: NSEvent, at p: CGPoint, control: _ViewNode?) {
    let root = _layout()
    var around: [(_GestureNode, (CGPoint) -> CGPoint)] = []
    root.collectGestures(p, map: { $0 }, into: &around)
    let fresh = around.map { node, map in
      _GestureArbiter.Entry(node.make(_GestureSpace(frame: node.frame, named: node.environment._namedSpaces, host: self, map: map)), node.kind)
    }
    let before = _arbiter
    let next = _GestureArbiter(fresh, control: control.flatMap { $0 is _GestureNode ? nil : _ControlRecognizer($0, self) })
    if let b = before {
      // A second click goes on with what the first one left open.
      if event.clickCount > 1 && b.gestures.count == fresh.count { next.goOn(from: b) } else { b.giveUp() }
    }
    _arbiter = next
    _pressStart = p
    _send(event, .down, p)
  }
  func _send(_ event: NSEvent, _ kind: _GestureEvent.Kind, _ p: CGPoint) {
    _arbiter?.send(_GestureEvent(kind: kind, point: p, start: _pressStart, time: ProcessInfo.processInfo.systemUptime, clicks: event.clickCount,
                                 modifiers: EventModifiers(event.modifierFlags)))
  }
}

/// The control under a press, as one of those that want it.
final class _ControlRecognizer: _AnyRecognizer {
  let control: _ViewNode
  unowned let host: _HostingViewBase
  private var moved = false
  init(_ control: _ViewNode, _ host: _HostingViewBase) {
    self.control = control
    self.host = host
  }
  /// (A drag that the control doesn't follow is free for the gestures around it.)
  override var blocks: Bool { return !moved }
  override var followsDrags: Bool { return false }
  override func handle(_ e: _GestureEvent) {
    switch e.kind {
    case .down: control.press(at: e.point)
    case .moved:
      if phase == .possible && Swift.abs(e.point.x - e.start.x) + Swift.abs(e.point.y - e.start.y) < 3 { return }
      moved = true
      if control.drag(from: e.start, to: e.point, ended: false) { phase = .active }
    case .up:
      if phase == .active {
        actions.append { [control] in _ = control.drag(from: e.start, to: e.point, ended: true) }
      } else {
        actions.append { [host, control] in host._tap(control, at: e.point) }
      }
      actions.append { [control] in control.released() }
      phase = .ended
    case .timer: break
    }
  }
  override func cancel() {
    super.cancel()
    control.released()
  }
}

final class _GestureArbiter {
  final class Entry {
    let recognizer: _AnyRecognizer
    let kind: _GestureNode.Kind
    /// Ended, failed, or given up for another.
    var isDone = false
    init(_ recognizer: _AnyRecognizer, _ kind: _GestureNode.Kind) {
      self.recognizer = recognizer
      self.kind = kind
    }
  }
  /// Outermost first, as they lie around the point.
  private(set) var gestures: [Entry]
  private let control: Entry?
  private var timer = 0
  init(_ gestures: [Entry], control: _ControlRecognizer?) {
    self.gestures = gestures
    self.control = control.map { Entry($0, .normal) }
  }
  /// In the order of their say.
  private var ranked: [Entry] {
    return gestures.filter { $0.kind == .highPriority } + (control.map { [$0] } ?? [])
      + gestures.reversed().filter { $0.kind == .normal } + gestures.filter { $0.kind == .simultaneous }
  }
  func goOn(from other: _GestureArbiter) {
    for i in gestures.indices where !other.gestures[i].isDone && other.gestures[i].kind == gestures[i].kind { gestures[i] = other.gestures[i] }
    other.timer += 1
  }
  /// Nothing more comes: those still waiting for more have failed.
  func giveUp() {
    timer += 1
    for e in ranked where !e.isDone && e.recognizer.phase == .possible {
      e.recognizer.cancel()
      e.isDone = true
    }
    settle()
  }
  var hasActive: Bool { return ranked.contains { !$0.isDone && $0.recognizer.phase == .active } }
  /// Whether something here may yet follow the pointer.
  var followsDrags: Bool { return ranked.contains { !$0.isDone && $0.recognizer.followsDrags } }
  /// Something else took the press.
  func cancel() {
    timer += 1
    for e in ranked where !e.isDone {
      e.recognizer.cancel()
      e.isDone = true
    }
  }
  func send(_ event: _GestureEvent) {
    for e in ranked where !e.isDone && (e.recognizer.phase == .possible || e.recognizer.phase == .active) { e.recognizer.handle(event) }
    settle()
    wait(event)
  }
  private func settle() {
    var blocked = false
    for e in ranked where !e.isDone {
      let r = e.recognizer
      switch r.phase {
      case .failed: e.isDone = true
      case .possible:
        r.takeActions().forEach { $0() }
        if e.kind != .simultaneous && r.blocks { blocked = true }
      case .active, .ended:
        if e.kind != .simultaneous {
          if blocked { continue }
          for other in ranked where other !== e && !other.isDone && other.kind != .simultaneous {
            other.recognizer.cancel()
            other.isDone = true
          }
        }
        if r.phase == .ended { e.isDone = true }
        r.takeActions().forEach { $0() }
      }
    }
  }
  private func wait(_ last: _GestureEvent) {
    timer += 1
    guard let d = ranked.filter({ !$0.isDone }).compactMap({ $0.recognizer.phase == .possible ? $0.recognizer.deadline : nil }).min() else { return }
    let turn = timer
    DispatchQueue.main.asyncAfter(deadline: .now() + Swift.max(0, d - last.time)) { [weak self] in
      guard let self, self.timer == turn else { return }
      self.send(_GestureEvent(kind: .timer, point: last.point, start: last.start, time: Swift.max(d, ProcessInfo.processInfo.systemUptime),
                              clicks: last.clicks, modifiers: last.modifiers))
    }
  }
}

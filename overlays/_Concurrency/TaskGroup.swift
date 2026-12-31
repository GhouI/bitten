// Task groups: TaskGroup, ThrowingTaskGroup, DiscardingTaskGroup and the
// with...TaskGroup functions. Each group is the runtime's group object
// (src/frameworks/concurrency/group.c); children are tasks created into it.
// Frozen like Apple's: one raw pointer.

import Swift

@_silgen_name("swift_taskGroup_wait_next_throwing")
@usableFromInline
func _taskGroupWaitNext<T>(group: Builtin.RawPointer) async throws -> T?

@_silgen_name("swift_taskGroup_cancelAll")
@usableFromInline
func _taskGroupCancelAll(group: Builtin.RawPointer)

@_silgen_name("swift_taskGroup_isCancelled")
@usableFromInline
func _taskGroupIsCancelled(group: Builtin.RawPointer) -> Bool

@_silgen_name("swift_taskGroup_isEmpty")
@usableFromInline
func _taskGroupIsEmpty(_ group: Builtin.RawPointer) -> Bool

/// Waits for every child. Throws the body's error if there is one, else a
/// discarding group's first child error.
@_silgen_name("swift_taskGroup_waitAll")
@usableFromInline
func _taskGroupWaitAll<T>(group: Builtin.RawPointer, bodyError: Error?) async throws -> T?

@_silgen_name("swift_taskGroup_addPending")
@usableFromInline
func _taskGroupAddPendingTask(group: Builtin.RawPointer, unconditionally: Bool) -> Bool

/// TaskGroupFlags: results are discarded as children finish.
@usableFromInline let _taskGroupDiscardResults = 1 << 8

// MARK: - TaskGroup

@frozen
public struct TaskGroup<ChildTaskResult: Sendable> {
  @usableFromInline internal let _group: Builtin.RawPointer

  @inlinable init(group: Builtin.RawPointer) { self._group = group }

  @_alwaysEmitIntoClient
  public mutating func addTask(priority: TaskPriority? = nil,
                               operation: sending @escaping @isolated(any) () async -> ChildTaskResult) {
    let flags = taskCreateFlags(priority: priority, isChildTask: true, copyTaskLocals: false,
                                inheritContext: false, enqueueJob: true,
                                addPendingGroupTaskUnconditionally: true,
                                isDiscardingTask: false, isSynchronousStart: false)
    let executor = Builtin.extractFunctionIsolation(operation)?.unownedExecutor.executor
    _ = Builtin.createTask(flags: flags, initialSerialExecutor: executor, taskGroup: _group, operation: operation)
  }

  @_alwaysEmitIntoClient
  public mutating func addTaskUnlessCancelled(priority: TaskPriority? = nil,
                                              operation: sending @escaping @isolated(any) () async -> ChildTaskResult)
    -> Bool {
    if isCancelled { return false }
    addTask(priority: priority, operation: operation)
    return true
  }

  public mutating func next(isolation: isolated (any Actor)? = #isolation) async -> ChildTaskResult? {
    return try! await _taskGroupWaitNext(group: _group)
  }

  @usableFromInline
  internal mutating func awaitAllRemainingTasks(isolation: isolated (any Actor)? = #isolation) async {
    while let _ = await next(isolation: isolation) {}
  }
  // From before functions took the isolation of their caller.
  @usableFromInline
  internal mutating func awaitAllRemainingTasks() async {
    while let _ = await next(isolation: nil) {}
  }

  public mutating func waitForAll(isolation: isolated (any Actor)? = #isolation) async {
    await awaitAllRemainingTasks(isolation: isolation)
  }

  public var isEmpty: Bool { return _taskGroupIsEmpty(_group) }
  public func cancelAll() { _taskGroupCancelAll(group: _group) }
  public var isCancelled: Bool { return _taskGroupIsCancelled(group: _group) }
}

extension TaskGroup: AsyncSequence {
  public typealias AsyncIterator = Iterator
  public typealias Element = ChildTaskResult
  public typealias Failure = Never

  public func makeAsyncIterator() -> Iterator { return Iterator(group: self) }

  public struct Iterator: AsyncIteratorProtocol {
    public typealias Element = ChildTaskResult
    public typealias Failure = Never
    @usableFromInline var group: TaskGroup<ChildTaskResult>
    @usableFromInline var finished: Bool = false
    init(group: TaskGroup<ChildTaskResult>) { self.group = group }

    public mutating func next() async -> Element? {
      guard !finished else { return nil }
      guard let element = await group.next() else {
        finished = true
        return nil
      }
      return element
    }
    public mutating func next(isolation actor: isolated (any Actor)?) async -> Element? {
      guard !finished else { return nil }
      guard let element = await group.next(isolation: actor) else {
        finished = true
        return nil
      }
      return element
    }
    public mutating func cancel() {
      finished = true
      group.cancelAll()
    }
  }
}

public func withTaskGroup<ChildTaskResult, GroupResult>(
  of childTaskResultType: ChildTaskResult.Type = ChildTaskResult.self,
  returning returnType: GroupResult.Type = GroupResult.self,
  isolation: isolated (any Actor)? = #isolation,
  body: (inout TaskGroup<ChildTaskResult>) async -> GroupResult
) async -> GroupResult where ChildTaskResult: Sendable {
  let raw = Builtin.createTaskGroup(ChildTaskResult.self)
  var group = TaskGroup<ChildTaskResult>(group: raw)
  let result = await body(&group)
  await group.awaitAllRemainingTasks(isolation: isolation)
  Builtin.destroyTaskGroup(raw)
  return result
}

// MARK: - ThrowingTaskGroup

@frozen
public struct ThrowingTaskGroup<ChildTaskResult: Sendable, Failure: Error> {
  @usableFromInline internal let _group: Builtin.RawPointer

  @inlinable init(group: Builtin.RawPointer) { self._group = group }

  @_alwaysEmitIntoClient
  public mutating func addTask(priority: TaskPriority? = nil,
                               operation: sending @escaping @isolated(any) () async throws -> ChildTaskResult) {
    let flags = taskCreateFlags(priority: priority, isChildTask: true, copyTaskLocals: false,
                                inheritContext: false, enqueueJob: true,
                                addPendingGroupTaskUnconditionally: true,
                                isDiscardingTask: false, isSynchronousStart: false)
    let executor = Builtin.extractFunctionIsolation(operation)?.unownedExecutor.executor
    _ = Builtin.createTask(flags: flags, initialSerialExecutor: executor, taskGroup: _group, operation: operation)
  }

  @_alwaysEmitIntoClient
  public mutating func addTaskUnlessCancelled(priority: TaskPriority? = nil,
                                              operation: sending @escaping @isolated(any) () async throws -> ChildTaskResult)
    -> Bool {
    if isCancelled { return false }
    addTask(priority: priority, operation: operation)
    return true
  }

  public mutating func next(isolation: isolated (any Actor)? = #isolation) async throws -> ChildTaskResult? {
    return try await _taskGroupWaitNext(group: _group)
  }

  // Declared throwing once, though it never did.
  @_silgen_name("$sScg10nextResults0B0Oyxq_GSgyYaKF")
  @usableFromInline
  internal mutating func _nextResult() async throws -> Result<ChildTaskResult, Failure>? {
    do {
      guard let v: ChildTaskResult = try await _taskGroupWaitNext(group: _group) else { return nil }
      return .success(v)
    } catch {
      return .failure(error as! Failure)
    }
  }
  public mutating func nextResult(isolation: isolated (any Actor)? = #isolation) async -> Result<ChildTaskResult, Failure>? {
    return try! await _nextResult()
  }

  @usableFromInline
  internal mutating func awaitAllRemainingTasks(isolation: isolated (any Actor)? = #isolation) async {
    while true {
      do {
        guard let _ = try await next(isolation: isolation) else { return }
      } catch {}
    }
  }
  @usableFromInline
  internal mutating func awaitAllRemainingTasks() async {
    await awaitAllRemainingTasks(isolation: nil)
  }
  @usableFromInline
  internal mutating func _waitForAll() async throws {
    await awaitAllRemainingTasks()
  }

  public mutating func waitForAll(isolation: isolated (any Actor)? = #isolation) async throws {
    var firstError: Error? = nil
    while true {
      do {
        guard let _ = try await next(isolation: isolation) else { break }
      } catch {
        if firstError == nil { firstError = error }
      }
    }
    if let e = firstError { throw e }
  }

  public var isEmpty: Bool { return _taskGroupIsEmpty(_group) }
  public func cancelAll() { _taskGroupCancelAll(group: _group) }
  public var isCancelled: Bool { return _taskGroupIsCancelled(group: _group) }
}

extension ThrowingTaskGroup: AsyncSequence {
  public typealias AsyncIterator = Iterator
  public typealias Element = ChildTaskResult

  public func makeAsyncIterator() -> Iterator { return Iterator(group: self) }

  public struct Iterator: AsyncIteratorProtocol {
    public typealias Element = ChildTaskResult
    @usableFromInline var group: ThrowingTaskGroup<ChildTaskResult, Failure>
    @usableFromInline var finished: Bool = false
    init(group: ThrowingTaskGroup<ChildTaskResult, Failure>) { self.group = group }

    public mutating func next() async throws -> Element? {
      guard !finished else { return nil }
      do {
        guard let element = try await group.next() else {
          finished = true
          return nil
        }
        return element
      } catch {
        finished = true
        throw error
      }
    }
    public mutating func next(isolation actor: isolated (any Actor)?) async throws(Failure) -> Element? {
      do {
        return try await next()
      } catch {
        throw error as! Failure
      }
    }
    public mutating func cancel() {
      finished = true
      group.cancelAll()
    }
  }
}

public func withThrowingTaskGroup<ChildTaskResult, GroupResult>(
  of childTaskResultType: ChildTaskResult.Type = ChildTaskResult.self,
  returning returnType: GroupResult.Type = GroupResult.self,
  isolation: isolated (any Actor)? = #isolation,
  body: (inout ThrowingTaskGroup<ChildTaskResult, Error>) async throws -> GroupResult
) async rethrows -> GroupResult where ChildTaskResult: Sendable {
  let raw = Builtin.createTaskGroup(ChildTaskResult.self)
  var group = ThrowingTaskGroup<ChildTaskResult, Error>(group: raw)
  do {
    let result = try await body(&group)
    await group.awaitAllRemainingTasks(isolation: isolation)
    Builtin.destroyTaskGroup(raw)
    return result
  } catch {
    group.cancelAll()
    await group.awaitAllRemainingTasks(isolation: isolation)
    Builtin.destroyTaskGroup(raw)
    throw error
  }
}

// MARK: - DiscardingTaskGroup

@frozen
public struct DiscardingTaskGroup {
  @usableFromInline internal let _group: Builtin.RawPointer

  @inlinable init(group: Builtin.RawPointer) { self._group = group }

  @_alwaysEmitIntoClient
  public mutating func addTask(priority: TaskPriority? = nil,
                               operation: sending @escaping @isolated(any) () async -> Void) {
    let flags = taskCreateFlags(priority: priority, isChildTask: true, copyTaskLocals: false,
                                inheritContext: false, enqueueJob: true,
                                addPendingGroupTaskUnconditionally: true,
                                isDiscardingTask: true, isSynchronousStart: false)
    let executor = Builtin.extractFunctionIsolation(operation)?.unownedExecutor.executor
    _ = Builtin.createTask(flags: flags, initialSerialExecutor: executor, taskGroup: _group, operation: operation)
  }

  @_alwaysEmitIntoClient
  public mutating func addTaskUnlessCancelled(priority: TaskPriority? = nil,
                                              operation: sending @escaping @isolated(any) () async -> Void) -> Bool {
    if isCancelled { return false }
    addTask(priority: priority, operation: operation)
    return true
  }

  public var isEmpty: Bool { return _taskGroupIsEmpty(_group) }
  public func cancelAll() { _taskGroupCancelAll(group: _group) }
  public var isCancelled: Bool { return _taskGroupIsCancelled(group: _group) }

  @usableFromInline
  internal mutating func awaitAllRemainingTasks() async throws {
    let _: Void? = try await _taskGroupWaitAll(group: _group, bodyError: nil)
  }
}

public func withDiscardingTaskGroup<GroupResult>(
  returning returnType: GroupResult.Type = GroupResult.self,
  isolation: isolated (any Actor)? = #isolation,
  body: (inout DiscardingTaskGroup) async -> GroupResult
) async -> GroupResult {
  let raw = Builtin.createTaskGroupWithFlags(_taskGroupDiscardResults, Void.self)
  var group = DiscardingTaskGroup(group: raw)
  let result = await body(&group)
  try! await group.awaitAllRemainingTasks()
  Builtin.destroyTaskGroup(raw)
  return result
}

// MARK: - ThrowingDiscardingTaskGroup

/// A child that throws cancels the group, and its error is thrown to the
/// owner once the others have finished.
@frozen
public struct ThrowingDiscardingTaskGroup<Failure: Error> {
  @usableFromInline internal let _group: Builtin.RawPointer

  @inlinable init(group: Builtin.RawPointer) { self._group = group }

  @_alwaysEmitIntoClient
  public mutating func addTask(priority: TaskPriority? = nil,
                               operation: sending @escaping @isolated(any) () async throws -> Void) {
    let flags = taskCreateFlags(priority: priority, isChildTask: true, copyTaskLocals: false,
                                inheritContext: false, enqueueJob: true,
                                addPendingGroupTaskUnconditionally: true,
                                isDiscardingTask: true, isSynchronousStart: false)
    let executor = Builtin.extractFunctionIsolation(operation)?.unownedExecutor.executor
    _ = Builtin.createTask(flags: flags, initialSerialExecutor: executor, taskGroup: _group, operation: operation)
  }

  @_alwaysEmitIntoClient
  public mutating func addTaskUnlessCancelled(priority: TaskPriority? = nil,
                                              operation: sending @escaping @isolated(any) () async throws -> Void) -> Bool {
    if isCancelled { return false }
    addTask(priority: priority, operation: operation)
    return true
  }

  public var isEmpty: Bool { return _taskGroupIsEmpty(_group) }
  public func cancelAll() { _taskGroupCancelAll(group: _group) }
  public var isCancelled: Bool { return _taskGroupIsCancelled(group: _group) }

  @usableFromInline
  internal mutating func awaitAllRemainingTasks(bodyError: Error?) async throws {
    let _: Void? = try await _taskGroupWaitAll(group: _group, bodyError: bodyError)
  }
}

public func withThrowingDiscardingTaskGroup<GroupResult>(
  returning returnType: GroupResult.Type = GroupResult.self,
  isolation: isolated (any Actor)? = #isolation,
  body: (inout ThrowingDiscardingTaskGroup<Error>) async throws -> GroupResult
) async throws -> GroupResult {
  let raw = Builtin.createTaskGroupWithFlags(_taskGroupDiscardResults, Void.self)
  defer { Builtin.destroyTaskGroup(raw) }
  var group = ThrowingDiscardingTaskGroup<Error>(group: raw)
  let result: GroupResult
  do {
    result = try await body(&group)
  } catch {
    group.cancelAll()
    try await group.awaitAllRemainingTasks(bodyError: error)
    throw error
  }
  try await group.awaitAllRemainingTasks(bodyError: nil)
  return result
}

extension DiscardingTaskGroup {
  @_alwaysEmitIntoClient
  public mutating func addImmediateTask(priority: TaskPriority? = nil,
                                        @_inheritActorContext @_implicitSelfCapture
                                        operation: sending @escaping @isolated(any) () async -> Void) {
    let flags = taskCreateFlags(priority: priority, isChildTask: true, copyTaskLocals: false,
                                inheritContext: false, enqueueJob: false,
                                addPendingGroupTaskUnconditionally: true,
                                isDiscardingTask: true, isSynchronousStart: true)
    let executor = Builtin.extractFunctionIsolation(operation)?.unownedExecutor.executor
    let (task, _) = Builtin.createTask(flags: flags, initialSerialExecutor: executor, taskGroup: _group, operation: operation)
    _startTaskImmediately(task, targetExecutor: executor)
  }
}
extension TaskGroup {
  @_alwaysEmitIntoClient
  public mutating func addImmediateTask(priority: TaskPriority? = nil,
                                        @_inheritActorContext @_implicitSelfCapture
                                        operation: sending @escaping @isolated(any) () async -> ChildTaskResult) {
    let flags = taskCreateFlags(priority: priority, isChildTask: true, copyTaskLocals: false,
                                inheritContext: false, enqueueJob: false,
                                addPendingGroupTaskUnconditionally: true,
                                isDiscardingTask: false, isSynchronousStart: true)
    let executor = Builtin.extractFunctionIsolation(operation)?.unownedExecutor.executor
    let (task, _) = Builtin.createTask(flags: flags, initialSerialExecutor: executor, taskGroup: _group, operation: operation)
    _startTaskImmediately(task, targetExecutor: executor)
  }
}
extension ThrowingTaskGroup {
  @_alwaysEmitIntoClient
  public mutating func addImmediateTask(priority: TaskPriority? = nil,
                                        @_inheritActorContext @_implicitSelfCapture
                                        operation: sending @escaping @isolated(any) () async throws -> ChildTaskResult) {
    let flags = taskCreateFlags(priority: priority, isChildTask: true, copyTaskLocals: false,
                                inheritContext: false, enqueueJob: false,
                                addPendingGroupTaskUnconditionally: true,
                                isDiscardingTask: false, isSynchronousStart: true)
    let executor = Builtin.extractFunctionIsolation(operation)?.unownedExecutor.executor
    let (task, _) = Builtin.createTask(flags: flags, initialSerialExecutor: executor, taskGroup: _group, operation: operation)
    _startTaskImmediately(task, targetExecutor: executor)
  }
}

// MARK: - from before functions took the isolation of their caller

@_unsafeInheritExecutor
@_silgen_name("$ss13withTaskGroup2of9returning4bodyq_xm_q_mq_ScGyxGzYaXEtYar0_lF")
public func _unsafeInheritExecutor_withTaskGroup<ChildTaskResult, GroupResult>(
  of childTaskResultType: ChildTaskResult.Type, returning returnType: GroupResult.Type = GroupResult.self,
  body: (inout TaskGroup<ChildTaskResult>) async -> GroupResult
) async -> GroupResult {
  let raw = Builtin.createTaskGroup(ChildTaskResult.self)
  var group = TaskGroup<ChildTaskResult>(group: raw)
  let result = await body(&group)
  await group.awaitAllRemainingTasks()
  Builtin.destroyTaskGroup(raw)
  return result
}

@_unsafeInheritExecutor
@_silgen_name("$ss21withThrowingTaskGroup2of9returning4bodyq_xm_q_mq_Scgyxs5Error_pGzYaKXEtYaKr0_lF")
public func _unsafeInheritExecutor_withThrowingTaskGroup<ChildTaskResult, GroupResult>(
  of childTaskResultType: ChildTaskResult.Type, returning returnType: GroupResult.Type = GroupResult.self,
  body: (inout ThrowingTaskGroup<ChildTaskResult, Error>) async throws -> GroupResult
) async rethrows -> GroupResult {
  let raw = Builtin.createTaskGroup(ChildTaskResult.self)
  var group = ThrowingTaskGroup<ChildTaskResult, Error>(group: raw)
  do {
    let result = try await body(&group)
    await group.awaitAllRemainingTasks()
    Builtin.destroyTaskGroup(raw)
    return result
  } catch {
    group.cancelAll()
    await group.awaitAllRemainingTasks()
    Builtin.destroyTaskGroup(raw)
    throw error
  }
}

@_unsafeInheritExecutor
@_silgen_name("$ss23withDiscardingTaskGroup9returning4bodyxxm_xs0bcD0VzYaXEtYalF")
public func _unsafeInheritExecutor_withDiscardingTaskGroup<GroupResult>(
  returning returnType: GroupResult.Type = GroupResult.self,
  body: (inout DiscardingTaskGroup) async -> GroupResult
) async -> GroupResult {
  let raw = Builtin.createTaskGroupWithFlags(_taskGroupDiscardResults, Void.self)
  var group = DiscardingTaskGroup(group: raw)
  let result = await body(&group)
  try! await group.awaitAllRemainingTasks()
  Builtin.destroyTaskGroup(raw)
  return result
}

@_unsafeInheritExecutor
@_silgen_name("$ss31withThrowingDiscardingTaskGroup9returning4bodyxxm_xs0bcdE0Vys5Error_pGzYaKXEtYaKlF")
public func _unsafeInheritExecutor_withThrowingDiscardingTaskGroup<GroupResult>(
  returning returnType: GroupResult.Type = GroupResult.self,
  body: (inout ThrowingDiscardingTaskGroup<Error>) async throws -> GroupResult
) async throws -> GroupResult {
  let raw = Builtin.createTaskGroupWithFlags(_taskGroupDiscardResults, Void.self)
  defer { Builtin.destroyTaskGroup(raw) }
  var group = ThrowingDiscardingTaskGroup<Error>(group: raw)
  let result: GroupResult
  do {
    result = try await body(&group)
  } catch {
    group.cancelAll()
    try await group.awaitAllRemainingTasks(bodyError: error)
    throw error
  }
  try await group.awaitAllRemainingTasks(bodyError: nil)
  return result
}

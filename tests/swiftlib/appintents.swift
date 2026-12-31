// AppIntents: an intent with parameters and a summary, an entity with its
// query, results, shortcuts, and the defaults the protocols supply.
import Dispatch
import Foundation
import AppIntents

struct Note: AppEntity {
  static var typeDisplayRepresentation: TypeDisplayRepresentation = "Note"
  static var defaultQuery = NoteQuery()
  var id: String
  @EntityProperty(title: "Title") var title: String
  @EntityProperty(title: "Pinned") var pinned: Bool
  var displayRepresentation: DisplayRepresentation {
    DisplayRepresentation(title: "\(title)", subtitle: pinned ? "pinned" : nil, image: .init(systemName: "note.text"))
  }
  init(id: String, title: String, pinned: Bool) {
    self.id = id
    self.title = title
    self.pinned = pinned
  }
}

struct NoteQuery: EnumerableEntityQuery, EntityStringQuery {
  typealias Result = [Note]
  typealias DefaultValue = Note
  static let all = [Note(id: "a", title: "Groceries", pinned: true), Note(id: "b", title: "Ideas", pinned: false)]
  func entities(for identifiers: [String]) async throws -> [Note] { Self.all.filter { identifiers.contains($0.id) } }
  func suggestedEntities() async throws -> [Note] { Self.all.filter { $0.pinned } }
  func allEntities() async throws -> [Note] { Self.all }
  func entities(matching string: String) async throws -> [Note] { Self.all.filter { $0.title.contains(string) } }
}

struct OpenNote: AppIntent {
  static var title: LocalizedStringResource = "Open Note"
  static var description: IntentDescription? = IntentDescription("Opens a note", categoryName: "Notes")
  @Parameter(title: "Note") var note: Note
  @Parameter(title: "Text", default: "hello") var text: String
  @Parameter(title: "Loud", default: false) var loud: Bool
  @Parameter(title: "Comment") var comment: String?
  static var parameterSummary: some ParameterSummary {
    Summary("Open \(\.$note) with \(\.$text)") {
      \.$loud
    }
  }
  func perform() async throws -> some IntentResult & ReturnsValue<String> {
    return .result(value: loud ? text.uppercased() : text)
  }
}

struct Shortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(intent: OpenNote(), phrases: ["Open a note in \(.applicationName)"], shortTitle: "Open Note",
                systemImageName: "note")
  }
}

final class Box<T>: @unchecked Sendable {
  var value: T?
  init() {}
}

func wait<T>(_ body: @escaping @Sendable () async throws -> T) -> T? {
  let box = Box<T>()
  let done = DispatchSemaphore(value: 0)
  Task {
    box.value = try? await body()
    done.signal()
  }
  done.wait()
  return box.value
}

@_silgen_name("swl_ai_entities") public func entities() -> Int {
  var bad = 0
  let q = NoteQuery()
  if wait({ try await q.entities(for: ["b"]) })?.map(\.title) != ["Ideas"] { bad |= 1 }
  if wait({ try await q.results() })?.map(\.id) != ["a"] { bad |= 2 }   // the default: suggested
  if wait({ try await q.entities(matching: "Gro") })?.count != 1 { bad |= 4 }
  if wait({ try await q.allEntities() })?.count != 2 { bad |= 8 }
  if NoteQuery.findIntentDescription != nil { bad |= 0x10 }
  let n = NoteQuery.all[0]
  if String(localized: n.localizedStringResource) != "Groceries" { bad |= 0x20 }
  if n.displayRepresentation.image?.systemName != "note.text" { bad |= 0x40 }
  if Note.persistentIdentifier != "Note" || String(localized: Note.typeDisplayRepresentation.name) != "Note" { bad |= 0x80 }
  if "a".entityIdentifierString != "a" || String.entityIdentifier(for: "z") != "z" { bad |= 0x100 }
  return bad
}

@_silgen_name("swl_ai_intents") public func intents() -> Int {
  var bad = 0
  var intent = OpenNote()
  if intent.text != "hello" || intent.loud || intent.comment != nil { bad |= 1 }
  intent.note = NoteQuery.all[1]
  intent.loud = true
  if intent.note.id != "b" || String(localized: intent.$text.title) != "Text" { bad |= 2 }
  let run = intent
  let r = wait({ try await run.perform() })
  if (r as? IntentResultContainer<String, Never, Never, Never>)?.value != "HELLO" { bad |= 4 }
  if OpenNote.openAppWhenRun || !OpenNote.isDiscoverable || OpenNote.authenticationPolicy != .alwaysAllowed { bad |= 8 }
  if String(localized: OpenNote.description!.descriptionText) != "Opens a note" { bad |= 0x10 }
  let summary = OpenNote.parameterSummary as? IntentParameterSummary<OpenNote>
  if summary == nil || summary!.parameters.count != 1 || !summary!.summary.text.hasPrefix("Open ") { bad |= 0x20 }
  let s = Shortcuts.appShortcuts
  if s.count != 1 || s[0].phrases != ["Open a note in ${applicationName}"] || Shortcuts.shortcutTileColor != .blue { bad |= 0x40 }
  return bad
}

// ---- queries by property, options, dependencies and modes ----

enum Tone: String, AppEnum {
  case soft, loud
  static var typeDisplayRepresentation: TypeDisplayRepresentation = "Tone"
  static var caseDisplayRepresentations: [Tone: DisplayRepresentation] = [.soft: "Soft", .loud: "Very Loud"]
}

struct Track: AppEntity {
  static var typeDisplayRepresentation: TypeDisplayRepresentation = "Track"
  static var defaultQuery = TrackQuery()
  var id: Int
  @EntityProperty(title: "Name") var name: String
  @EntityProperty(title: "Length") var length: Int
  var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
  init(id: Int, name: String, length: Int) {
    self.id = id
    self.name = name
    self.length = length
  }
}

struct TrackQuery: EntityPropertyQuery {
  typealias Result = [Track]
  typealias DefaultValue = Track
  typealias ComparatorMappingType = @Sendable (Track) -> Bool
  static let all = [Track(id: 1, name: "Rain", length: 90), Track(id: 2, name: "Sun", length: 200), Track(id: 3, name: "Rainbow", length: 150)]
  static var properties = QueryProperties {
    Property(\Track.$name) {
      EqualToComparator { v in { $0.name == v } }
      ContainsComparator { v in { $0.name.contains(v) } }
    }
    Property(\Track.$length) {
      LessThanComparator { v in { $0.length < v } }
      GreaterThanComparator { v in { $0.length > v } }
    }
  }
  static var sortingOptions = SortingOptions {
    SortableBy(\Track.$name)
    SortableBy(\Track.$length)
  }
  func entities(for identifiers: [Int]) async throws -> [Track] { Self.all.filter { identifiers.contains($0.id) } }
  func suggestedEntities() async throws -> [Track] { [] }
  func entities(matching comparators: [ComparatorMappingType], mode: ComparatorMode, sortedBy: [Sort<Track>], limit: Int?) async throws -> [Track] {
    let hits = Self.all.filter { t in mode == .and ? comparators.allSatisfy { $0(t) } : comparators.contains { $0(t) } }
    return Array(hits.prefix(limit ?? hits.count))
  }
}

final class Player: @unchecked Sendable {
  let name: String
  init(_ name: String) { self.name = name }
}

struct PlayTrack: AppIntent {
  static var title: LocalizedStringResource = "Play"
  static var openAppWhenRun = true
  @Parameter(title: "Tone", default: .soft) var tone: Tone
  @Parameter(title: "Times", default: 2, controlStyle: .stepper, inclusiveRange: (1, 9)) var times: Int
  @Parameter(title: "Speed", default: 1.5, controlStyle: .slider, inclusiveRange: (0.5, 3)) var speed: Double
  @Dependency var player: Player
  func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
    return .result(value: "\(player.name) \(times)", dialog: "Playing")
  }
}

struct Failure: Error, CustomAppIntentErrorConvertible {
  var appIntentError: AppIntentError { AppIntentError(description: "It broke") }
}

@_silgen_name("swl_ai_queries") public func queries() -> Int {
  var bad = 0
  let rain: TrackQuery.ComparatorMappingType = { $0.name.contains("Rain") }
  let long: TrackQuery.ComparatorMappingType = { $0.length > 100 }
  let q = TrackQuery()
  if wait({ try await q.entities(matching: [rain, long], mode: .and, sortedBy: [], limit: nil) })?.map(\.id) != [3] { bad |= 1 }
  if wait({ try await q.entities(matching: [rain, long], mode: .or, sortedBy: [], limit: 2) })?.map(\.id) != [1, 2] { bad |= 2 }
  let names = wait({ try await q.displayRepresentations(for: [1, 3]) })
  if names?.count != 2 || names?[3].map({ String(localized: $0.title) }) != "Rainbow" { bad |= 4 }
  _ = TrackQuery.properties[1]
  _ = TrackQuery.sortingOptions[1]
  if String(localized: Tone.loud.localizedStringResource) != "Very Loud" { bad |= 8 }
  let items = IntentItemCollection<String>(promptLabel: "Pick") {
    IntentItemSection("First", items: ["a", "b"])
    IntentItemSection("Second", items: ["c"])
  }
  if items.items != ["a", "b", "c"] || items.sections.count != 2 || items.usesIndexedCollation { bad |= 0x10 }
  if ["x", "y"].items != ["x", "y"] || !IntentItemCollection<String>.empty.items.isEmpty { bad |= 0x20 }
  return bad
}

@_silgen_name("swl_ai_running") public func running() -> Int {
  var bad = 0
  let made = Box<Int>()
  made.value = 0
  let manager = AppDependencyManager()
  let counted: @Sendable () -> Player = { made.value! += 1; return Player("deck") }
  manager.add(key: "p", dependency: counted())
  if made.value != 0 { bad |= 1 }   // made when first asked for, and once
  let a = AppDependency<Player>(key: "p", manager: manager), b = AppDependency<Player>(key: "p", manager: manager)
  if a.wrappedValue !== b.wrappedValue || made.value != 1 { bad |= 2 }
  if AppDependency<Player>(key: "none", manager: manager, default: Player("spare")).wrappedValue.name != "spare" { bad |= 4 }

  AppDependencyManager.shared.add(dependency: Player("shared"))
  let intent = PlayTrack()
  if intent.tone != .soft || intent.times != 2 || intent.speed != 1.5 { bad |= 8 }
  let r = wait({ try await intent.perform() }) as? IntentResultContainer<String, Never, Never, IntentDialog>
  if r?.value != "shared 2" || r?.dialog == nil { bad |= 0x10 }

  if PlayTrack.supportedModes != .foreground || OpenNote.supportedModes != .background { bad |= 0x20 }
  let modes: IntentModes = [.background, .foreground(.dynamic)]
  if !modes.contains(.background) || modes.contains(.foreground) || !modes.contains(.foreground(.dynamic)) { bad |= 0x40 }
  if AppIntentError(wrapping: Failure()).localizedDescription != "It broke" { bad |= 0x80 }
  let phrase: AppShortcutPhrase<PlayTrack> = "Play \(\.$tone) in \(.applicationName)"
  if AppShortcut(intent: intent, phrases: [phrase]).shortTitle != nil { bad |= 0x100 }
  return bad
}

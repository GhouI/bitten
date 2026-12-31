// Finding entities by their properties: the comparators a query offers for
// each property, the orders it sorts by, and the lists of options a provider
// returns. The system builds its "Find" actions from these; here they keep
// what the program declared.
import Foundation

@frozen
public enum EntityQueryComparatorMode: Hashable, Sendable {
  case and
  case or
}

/// The base of the comparators: how a value to compare with becomes what the
/// query is given.
public class EntityQueryComparator<Property: EntityProperty<PropertyType>, PropertyType: _IntentValue & Sendable, InputType: _IntentValue,
                                   ComparatorMappingType>: @unchecked Sendable {
  internal let _map: ([InputType]) -> ComparatorMappingType?
  internal init(_map: @escaping ([InputType]) -> ComparatorMappingType?) { self._map = _map }
}

public final class EqualToComparator<Property: EntityProperty<PropertyType>, PropertyType: _IntentValue & Equatable & Sendable,
                                     ComparatorMappingType>:
  EntityQueryComparator<Property, PropertyType, PropertyType, ComparatorMappingType>, @unchecked Sendable {
  public init(mappingTransform: @escaping (PropertyType) -> ComparatorMappingType) { super.init { $0.first.map(mappingTransform) } }
}
public final class NotEqualToComparator<Property: EntityProperty<PropertyType>, PropertyType: _IntentValue & Equatable & Sendable,
                                        ComparatorMappingType>:
  EntityQueryComparator<Property, PropertyType, PropertyType, ComparatorMappingType>, @unchecked Sendable {
  public init(mappingTransform: @escaping (PropertyType) -> ComparatorMappingType) { super.init { $0.first.map(mappingTransform) } }
}
public final class LessThanComparator<Property: EntityProperty<PropertyType>, PropertyType: _IntentValue & Comparable & Sendable,
                                      ComparatorMappingType>:
  EntityQueryComparator<Property, PropertyType, PropertyType, ComparatorMappingType>, @unchecked Sendable {
  public init(mappingTransform: @escaping (PropertyType) -> ComparatorMappingType) { super.init { $0.first.map(mappingTransform) } }
}
public final class LessThanOrEqualToComparator<Property: EntityProperty<PropertyType>, PropertyType: _IntentValue & Comparable & Sendable,
                                               ComparatorMappingType>:
  EntityQueryComparator<Property, PropertyType, PropertyType, ComparatorMappingType>, @unchecked Sendable {
  public init(mappingTransform: @escaping (PropertyType) -> ComparatorMappingType) { super.init { $0.first.map(mappingTransform) } }
}
public final class GreaterThanComparator<Property: EntityProperty<PropertyType>, PropertyType: _IntentValue & Comparable & Sendable,
                                         ComparatorMappingType>:
  EntityQueryComparator<Property, PropertyType, PropertyType, ComparatorMappingType>, @unchecked Sendable {
  public init(mappingTransform: @escaping (PropertyType) -> ComparatorMappingType) { super.init { $0.first.map(mappingTransform) } }
}
public final class GreaterThanOrEqualToComparator<Property: EntityProperty<PropertyType>, PropertyType: _IntentValue & Comparable & Sendable,
                                                  ComparatorMappingType>:
  EntityQueryComparator<Property, PropertyType, PropertyType, ComparatorMappingType>, @unchecked Sendable {
  public init(mappingTransform: @escaping (PropertyType) -> ComparatorMappingType) { super.init { $0.first.map(mappingTransform) } }
}
public final class HasPrefixComparator<Property: EntityProperty<PropertyType>, PropertyType: _IntentValue & Sendable, ComparatorMappingType>:
  EntityQueryComparator<Property, PropertyType, PropertyType, ComparatorMappingType>, @unchecked Sendable {
  public init(mappingTransform: @escaping (PropertyType) -> ComparatorMappingType) where PropertyType == String {
    super.init { $0.first.map(mappingTransform) }
  }
}
public final class HasSuffixComparator<Property: EntityProperty<PropertyType>, PropertyType: _IntentValue & Sendable, ComparatorMappingType>:
  EntityQueryComparator<Property, PropertyType, PropertyType, ComparatorMappingType>, @unchecked Sendable {
  public init(mappingTransform: @escaping (PropertyType) -> ComparatorMappingType) where PropertyType == String {
    super.init { $0.first.map(mappingTransform) }
  }
}
public final class ContainsComparator<Property: EntityProperty<PropertyType>, PropertyType: _IntentValue & Sendable, InputType: _IntentValue,
                                      ComparatorMappingType>:
  EntityQueryComparator<Property, PropertyType, InputType, ComparatorMappingType>, @unchecked Sendable {
  public init(mappingTransform: @escaping (InputType) -> ComparatorMappingType) where PropertyType == String, InputType == String {
    super.init { $0.first.map(mappingTransform) }
  }
  public init(mappingTransform: @escaping (InputType) -> ComparatorMappingType) where PropertyType == [InputType] {
    super.init { $0.first.map(mappingTransform) }
  }
}
public final class IsBetweenComparator<Property: EntityProperty<PropertyType>, PropertyType: _IntentValue & Comparable & Sendable,
                                       InputType: _IntentValue, ComparatorMappingType>:
  EntityQueryComparator<Property, PropertyType, InputType, ComparatorMappingType>, @unchecked Sendable {
  public init(mappingTransform: @escaping (PropertyType, PropertyType) -> ComparatorMappingType) where InputType == PropertyType {
    super.init { $0.count == 2 ? mappingTransform($0[0], $0[1]) : nil }
  }
}

public struct AnyEntityQueryComparator<Entity, Subject, Property: EntityProperty<PropertyType>, PropertyType: _IntentValue & Sendable,
                                       ComparatorMappingType>: @unchecked Sendable {
  internal let _comparator: AnyObject
}

@resultBuilder
public enum EntityQueryComparatorsBuilder<Entity: AppEntity, Subject: AppEntity, Property: EntityProperty<PropertyType>,
                                          PropertyType: _IntentValue & Sendable, ComparatorMappingType> {
  public typealias Comparator = AnyEntityQueryComparator<Entity, Subject, Property, PropertyType, ComparatorMappingType>
  public static func buildExpression(_ c: EntityQueryComparator<Property, PropertyType, PropertyType, ComparatorMappingType>)
    -> AnyEntityQueryComparator<Entity, Subject, Property, PropertyType, ComparatorMappingType> { return .init(_comparator: c) }
  @_disfavoredOverload
  public static func buildExpression(_ c: EntityQueryComparator<Property, PropertyType, PropertyType.UnwrappedType, ComparatorMappingType>)
    -> AnyEntityQueryComparator<Entity, Subject, Property, PropertyType, ComparatorMappingType> { return .init(_comparator: c) }
  @_disfavoredOverload
  public static func buildExpression<InputType>(_ c: ContainsComparator<Property, PropertyType, InputType, ComparatorMappingType>)
    -> AnyEntityQueryComparator<Entity, Subject, Property, PropertyType, ComparatorMappingType> { return .init(_comparator: c) }
  @_disfavoredOverload
  public static func buildExpression<InputType>(_ c: IsBetweenComparator<Property, PropertyType, InputType, ComparatorMappingType>)
    -> AnyEntityQueryComparator<Entity, Subject, Property, PropertyType, ComparatorMappingType> { return .init(_comparator: c) }
  public static func buildBlock(_ comparators: AnyEntityQueryComparator<Entity, Subject, Property, PropertyType, ComparatorMappingType>...)
    -> [AnyEntityQueryComparator<Entity, Subject, Property, PropertyType, ComparatorMappingType>] { return comparators }
}

public class EntityQueryPropertyDeclaration<Entity, ComparatorMappingType>: @unchecked Sendable {
  internal let _keyPath: AnyKeyPath
  internal let _comparators: [AnyObject]
  internal init(_keyPath: AnyKeyPath, _comparators: [AnyObject]) {
    self._keyPath = _keyPath
    self._comparators = _comparators
  }
}
public final class EntityQueryProperty<Entity: AppEntity, Subject: AppEntity, Property: EntityProperty<PropertyType>,
                                       PropertyType: _IntentValue & Sendable, ComparatorMappingType>:
  EntityQueryPropertyDeclaration<Entity, ComparatorMappingType>, @unchecked Sendable {
  public typealias QueryComparators = [AnyEntityQueryComparator<Entity, Subject, Property, PropertyType, ComparatorMappingType>]
  internal let _subject: (Entity) -> Subject

  public init(_ keyPath: KeyPath<Subject, Property>, entityProvider: @escaping (Entity) -> Subject,
              @EntityQueryComparatorsBuilder<Entity, Subject, Property, PropertyType, ComparatorMappingType> comparators: () -> QueryComparators) {
    _subject = entityProvider
    super.init(_keyPath: keyPath, _comparators: comparators().map { $0._comparator })
  }
  public convenience init(
    _ keyPath: KeyPath<Subject, Property>,
    @EntityQueryComparatorsBuilder<Entity, Subject, Property, PropertyType, ComparatorMappingType> comparators: () -> QueryComparators
  ) where Entity == Subject {
    self.init(keyPath, entityProvider: { $0 }, comparators: comparators)
  }
}

@resultBuilder
public enum EntityQueryPropertiesBuilder<Entity: AppEntity, ComparatorMappingType> {
  public static func buildExpression(_ property: EntityQueryPropertyDeclaration<Entity, ComparatorMappingType>)
    -> EntityQueryPropertyDeclaration<Entity, ComparatorMappingType> { return property }
  public static func buildBlock(_ properties: EntityQueryPropertyDeclaration<Entity, ComparatorMappingType>...)
    -> [EntityQueryPropertyDeclaration<Entity, ComparatorMappingType>] { return properties }
}
public struct EntityQueryProperties<Entity: AppEntity, ComparatorMappingType>: @unchecked Sendable {
  internal let _all: [EntityQueryPropertyDeclaration<Entity, ComparatorMappingType>]
  public init(@EntityQueryPropertiesBuilder<Entity, ComparatorMappingType>
              properties: () -> [EntityQueryPropertyDeclaration<Entity, ComparatorMappingType>]) { _all = properties() }
  public subscript(index: Int) -> EntityQueryPropertyDeclaration<Entity, ComparatorMappingType> { return _all[index] }
}

public struct EntityQuerySort<Entity: AppEntity>: @unchecked Sendable {
  public enum Ordering: Hashable, Sendable {
    case ascending
    case descending
  }
  public let by: PartialKeyPath<Entity>
  public let order: EntityQuerySort<Entity>.Ordering
}
public struct EntityQuerySortableByProperty<Entity: AppEntity>: @unchecked Sendable {
  internal let _keyPath: PartialKeyPath<Entity>
  public init<Property: AnyIntentValue>(_ keyPath: KeyPath<Entity, Property>) { _keyPath = keyPath }
}
@resultBuilder
public enum EntityQuerySortingOptionsBuilder<Entity: AppEntity> {
  public static func buildExpression(_ option: EntityQuerySortableByProperty<Entity>) -> EntityQuerySortableByProperty<Entity> { return option }
  public static func buildBlock(_ options: EntityQuerySortableByProperty<Entity>...) -> [EntityQuerySortableByProperty<Entity>] { return options }
}
public struct EntityQuerySortingOptions<Entity: AppEntity>: @unchecked Sendable {
  internal let _all: [EntityQuerySortableByProperty<Entity>]
  public init() { _all = [] }
  public init(@EntityQuerySortingOptionsBuilder<Entity> content: () -> [EntityQuerySortableByProperty<Entity>]) { _all = content() }
  public subscript(index: Int) -> EntityQuerySortableByProperty<Entity> { return _all[index] }
}

public protocol EntityPropertyQuery: EntityQuery {
  associatedtype ComparatorMappingType
  static var properties: EntityQueryProperties<Entity, ComparatorMappingType> { get }
  static var sortingOptions: EntityQuerySortingOptions<Entity> { get }
  static var findIntentDescription: IntentDescription? { get }
  func entities(matching comparators: [ComparatorMappingType], mode: EntityQueryComparatorMode, sortedBy: [EntityQuerySort<Entity>],
                limit: Int?) async throws -> Result
}
extension EntityPropertyQuery {
  public typealias QueryProperties = EntityQueryProperties<Entity, ComparatorMappingType>
  public typealias SortingOptions = EntityQuerySortingOptions<Entity>
  public typealias SortableBy = EntityQuerySortableByProperty<Entity>
  public typealias Sort = EntityQuerySort
  public typealias ComparatorMode = EntityQueryComparatorMode
  public typealias Property = EntityQueryProperty
  public static var findIntentDescription: IntentDescription? { return nil }
}

// ---- entities nobody asks for by identifier -------------------------------------

public protocol TransientAppEntity: AppEntity {
  init()
}
extension TransientAppEntity {
  public var id: UUID { return UUID() }
  public static var defaultQuery: _TransientAppEntityQuery<Self> { return _TransientAppEntityQuery() }
}
public struct _TransientAppEntityQuery<Entity: TransientAppEntity>: EntityQuery {
  public typealias Result = [Entity]
  public typealias DefaultValue = Entity
  public init() {}
  public func entities(for identifiers: [Entity.ID]) async throws -> [Entity] { return [] }
  public func suggestedEntities() async throws -> [Entity] { return [] }
}

// ---- lists of options ---------------------------------------------------------------

/// The results as the values parameters take.
internal func _optionValues<Value: _IntentValue>(_ values: [Value]) -> [Value.ValueType] { return values.compactMap { $0 as? Value.ValueType } }

public struct IntentItem<Value: _IntentValue>: @unchecked Sendable {
  public let value: Value
  public let description: DisplayRepresentation
  public init(_ value: Value, title: LocalizedStringResource, subtitle: LocalizedStringResource? = nil, image: DisplayRepresentation.Image? = nil) {
    self.value = value
    description = DisplayRepresentation(title: title, subtitle: subtitle, image: image)
  }
  public init(_ value: Value) {
    self.value = value
    description = (value as? any InstanceDisplayRepresentable)?.displayRepresentation
      ?? DisplayRepresentation(stringLiteral: String(describing: value))
  }

  @resultBuilder
  public enum Builder {
    public static func buildExpression(_ item: IntentItem<Value>) -> [IntentItem<Value>] { return [item] }
    public static func buildExpression(_ value: Value) -> [IntentItem<Value>] { return [IntentItem(value)] }
    public static func buildBlock(_ items: [IntentItem<Value>]...) -> [IntentItem<Value>] { return items.flatMap { $0 } }
    public static func buildArray(_ items: [[IntentItem<Value>]]) -> [IntentItem<Value>] { return items.flatMap { $0 } }
    public static func buildOptional(_ items: [IntentItem<Value>]?) -> [IntentItem<Value>] { return items ?? [] }
    public static func buildEither(first: [IntentItem<Value>]) -> [IntentItem<Value>] { return first }
    public static func buildEither(second: [IntentItem<Value>]) -> [IntentItem<Value>] { return second }
  }
}
public struct IntentItemSection<Result: _IntentValue>: @unchecked Sendable {
  public let description: DisplayRepresentation?
  public let items: [IntentItem<Result>]
  public init(items: [IntentItem<Result>]) {
    description = nil
    self.items = items
  }
  public init(title: LocalizedStringResource, items: [IntentItem<Result>]) {
    description = DisplayRepresentation(title: title)
    self.items = items
  }
  public init(_ title: LocalizedStringResource, items: [IntentItem<Result>]) { self.init(title: title, items: items) }
  public init(_ title: LocalizedStringResource, items: [Result]) { self.init(title: title, items: items.map { IntentItem($0) }) }
  public init(_ title: LocalizedStringResource? = nil, @IntentItem<Result>.Builder itemsBuilder: () -> [IntentItem<Result>]) {
    description = title.map { DisplayRepresentation(title: $0) }
    items = itemsBuilder()
  }

  @resultBuilder
  public enum Builder {
    public static func buildBlock(_ sections: IntentItemSection<Result>...) -> [IntentItemSection<Result>] { return sections }
  }
}
public struct IntentItemCollection<Result: _IntentValue>: ResultsCollection, @unchecked Sendable {
  public let promptLabel: LocalizedStringResource?
  public let usesIndexedCollation: Bool
  public let sections: [IntentItemSection<Result>]
  public init(promptLabel: LocalizedStringResource? = nil, usesIndexedCollation: Bool = false, sections: [IntentItemSection<Result>]) {
    self.promptLabel = promptLabel
    self.usesIndexedCollation = usesIndexedCollation
    self.sections = sections
  }
  public init(promptLabel: LocalizedStringResource? = nil, usesIndexedCollation: Bool = false, items: [Result]) {
    self.init(promptLabel: promptLabel, usesIndexedCollation: usesIndexedCollation,
              sections: [IntentItemSection(items: items.map { IntentItem($0) })])
  }
  public init(promptLabel: LocalizedStringResource? = nil, usesIndexedCollation: Bool = false,
              @IntentItemSection<Result>.Builder sectionsBuilder: () -> [IntentItemSection<Result>]) {
    self.init(promptLabel: promptLabel, usesIndexedCollation: usesIndexedCollation, sections: sectionsBuilder())
  }
  public var items: [Result.ValueType] { return _optionValues(sections.flatMap { $0.items.map { $0.value } }) }
  public static var empty: IntentItemCollection<Result> { return IntentItemCollection(sections: []) }
}

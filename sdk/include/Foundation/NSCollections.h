/* What arrays, dictionaries, sets and tables do beyond the everyday, and the
 * differences between two ordered collections. */
#ifndef BITTEN_NSCOLLECTIONS_H
#define BITTEN_NSCOLLECTIONS_H
#import <Foundation/Foundation.h>

#pragma clang assume_nonnull begin

typedef NS_OPTIONS(NSUInteger, NSBinarySearchingOptions) {
    NSBinarySearchingFirstEqual = 1UL << 8, NSBinarySearchingLastEqual = 1UL << 9, NSBinarySearchingInsertionIndex = 1UL << 10
};

typedef NS_ENUM(NSInteger, NSCollectionChangeType) { NSCollectionChangeInsert, NSCollectionChangeRemove };
typedef NS_OPTIONS(NSUInteger, NSOrderedCollectionDifferenceCalculationOptions) {
    NSOrderedCollectionDifferenceCalculationOmitInsertedObjects = 1UL << 0,
    NSOrderedCollectionDifferenceCalculationOmitRemovedObjects = 1UL << 1,
    NSOrderedCollectionDifferenceCalculationInferMoves = 1UL << 2
};
__attribute__((swift_private))
@interface NSOrderedCollectionChange<ObjectType> : NSObject
+ (NSOrderedCollectionChange<ObjectType> *)changeWithObject:(nullable ObjectType)object type:(NSCollectionChangeType)type index:(NSUInteger)index;
+ (NSOrderedCollectionChange<ObjectType> *)changeWithObject:(nullable ObjectType)object type:(NSCollectionChangeType)type
                                                      index:(NSUInteger)index associatedIndex:(NSUInteger)associatedIndex;
- (instancetype)initWithObject:(nullable ObjectType)object type:(NSCollectionChangeType)type index:(NSUInteger)index;
- (instancetype)initWithObject:(nullable ObjectType)object type:(NSCollectionChangeType)type
                         index:(NSUInteger)index associatedIndex:(NSUInteger)associatedIndex;
@property (readonly, strong, nullable) ObjectType object;
@property (readonly) NSCollectionChangeType changeType;
@property (readonly) NSUInteger index, associatedIndex;
@end
__attribute__((swift_private))
@interface NSOrderedCollectionDifference<ObjectType> : NSObject <NSFastEnumeration>
- (instancetype)initWithChanges:(NSArray<NSOrderedCollectionChange<ObjectType> *> *)changes;
- (instancetype)initWithInsertIndexes:(NSIndexSet *)inserts insertedObjects:(nullable NSArray<ObjectType> *)insertedObjects
                        removeIndexes:(NSIndexSet *)removes removedObjects:(nullable NSArray<ObjectType> *)removedObjects
                    additionalChanges:(NSArray<NSOrderedCollectionChange<ObjectType> *> *)changes;
- (instancetype)initWithInsertIndexes:(NSIndexSet *)inserts insertedObjects:(nullable NSArray<ObjectType> *)insertedObjects
                        removeIndexes:(NSIndexSet *)removes removedObjects:(nullable NSArray<ObjectType> *)removedObjects;
@property (readonly, strong) NSArray<NSOrderedCollectionChange<ObjectType> *> *insertions, *removals;
@property (readonly) BOOL hasChanges;
- (NSOrderedCollectionDifference<id> *)differenceByTransformingChangesWithBlock:
    (NSOrderedCollectionChange<id> *(NS_NOESCAPE ^)(NSOrderedCollectionChange<ObjectType> *change))block;
- (instancetype)inverseDifference;
@end

@interface NSArray<ObjectType> (NSExtendedArray)
- (NSString *)descriptionWithLocale:(nullable id)locale;
- (NSString *)descriptionWithLocale:(nullable id)locale indent:(NSUInteger)level;
- (void)getObjects:(ObjectType _Nonnull __unsafe_unretained[_Nonnull])objects range:(NSRange)range __attribute__((availability(swift, unavailable)));
- (void)getObjects:(ObjectType _Nonnull __unsafe_unretained[_Nonnull])objects __attribute__((availability(swift, unavailable)));
- (nullable ObjectType)firstObjectCommonWithArray:(NSArray<ObjectType> *)otherArray;
- (NSUInteger)indexOfObject:(ObjectType)object inRange:(NSRange)range;
- (NSUInteger)indexOfObjectIdenticalTo:(ObjectType)object inRange:(NSRange)range;
- (NSUInteger)indexOfObject:(ObjectType)object inSortedRange:(NSRange)range options:(NSBinarySearchingOptions)options
            usingComparator:(NSComparator NS_NOESCAPE)comparator;
- (NSArray<NSString *> *)pathsMatchingExtensions:(NSArray<NSString *> *)filterTypes;
- (NSArray<ObjectType> *)objectsAtIndexes:(NSIndexSet *)indexes;
- (void)enumerateObjectsWithOptions:(NSEnumerationOptions)options usingBlock:(void (NS_NOESCAPE ^)(ObjectType object, NSUInteger index, BOOL *stop))block;
- (void)enumerateObjectsAtIndexes:(NSIndexSet *)indexes options:(NSEnumerationOptions)options
                       usingBlock:(void (NS_NOESCAPE ^)(ObjectType object, NSUInteger index, BOOL *stop))block;
- (NSUInteger)indexOfObjectWithOptions:(NSEnumerationOptions)options passingTest:(BOOL (NS_NOESCAPE ^)(ObjectType object, NSUInteger index, BOOL *stop))test;
- (NSUInteger)indexOfObjectAtIndexes:(NSIndexSet *)indexes options:(NSEnumerationOptions)options
                         passingTest:(BOOL (NS_NOESCAPE ^)(ObjectType object, NSUInteger index, BOOL *stop))test;
- (NSIndexSet *)indexesOfObjectsPassingTest:(BOOL (NS_NOESCAPE ^)(ObjectType object, NSUInteger index, BOOL *stop))test;
- (NSIndexSet *)indexesOfObjectsWithOptions:(NSEnumerationOptions)options passingTest:(BOOL (NS_NOESCAPE ^)(ObjectType object, NSUInteger index, BOOL *stop))test;
- (NSIndexSet *)indexesOfObjectsAtIndexes:(NSIndexSet *)indexes options:(NSEnumerationOptions)options
                              passingTest:(BOOL (NS_NOESCAPE ^)(ObjectType object, NSUInteger index, BOOL *stop))test;
@property (readonly, copy) NSData *sortedArrayHint;
- (NSArray<ObjectType> *)sortedArrayUsingFunction:(NSInteger (*)(ObjectType, ObjectType, void *_Nullable))compare context:(nullable void *)context;
- (NSArray<ObjectType> *)sortedArrayUsingFunction:(NSInteger (*)(ObjectType, ObjectType, void *_Nullable))compare context:(nullable void *)context
                                             hint:(nullable NSData *)hint;
- (NSOrderedCollectionDifference<ObjectType> *)differenceFromArray:(NSArray<ObjectType> *)other __attribute__((swift_private));
- (NSOrderedCollectionDifference<ObjectType> *)differenceFromArray:(NSArray<ObjectType> *)other
                                                       withOptions:(NSOrderedCollectionDifferenceCalculationOptions)options __attribute__((swift_private));
- (NSOrderedCollectionDifference<ObjectType> *)differenceFromArray:(NSArray<ObjectType> *)other
                                                       withOptions:(NSOrderedCollectionDifferenceCalculationOptions)options
                                              usingEquivalenceTest:(BOOL (NS_NOESCAPE ^)(ObjectType a, ObjectType b))equal __attribute__((swift_private));
- (nullable NSArray<ObjectType> *)arrayByApplyingDifference:(NSOrderedCollectionDifference<ObjectType> *)difference __attribute__((swift_private));
@end
@interface NSMutableArray<ObjectType> (NSExtendedMutableArray)
- (void)replaceObjectsInRange:(NSRange)range withObjectsFromArray:(NSArray<ObjectType> *)otherArray;
- (void)replaceObjectsInRange:(NSRange)range withObjectsFromArray:(NSArray<ObjectType> *)otherArray range:(NSRange)otherRange;
- (void)applyDifference:(NSOrderedCollectionDifference<ObjectType> *)difference __attribute__((swift_private));
@end

@interface NSDictionary<KeyType, ObjectType> (NSExtendedDictionary)
- (instancetype)initWithDictionary:(NSDictionary<KeyType, ObjectType> *)other copyItems:(BOOL)copy;
- (NSString *)descriptionWithLocale:(nullable id)locale;
- (NSString *)descriptionWithLocale:(nullable id)locale indent:(NSUInteger)level;
@property (readonly, copy) NSString *descriptionInStringsFileFormat;
- (void)getObjects:(ObjectType _Nonnull __unsafe_unretained[_Nullable])objects andKeys:(KeyType _Nonnull __unsafe_unretained[_Nullable])keys
             count:(NSUInteger)count __attribute__((availability(swift, unavailable)));
- (NSArray<ObjectType> *)objectsForKeys:(NSArray<KeyType> *)keys notFoundMarker:(ObjectType)marker;
- (void)enumerateKeysAndObjectsWithOptions:(NSEnumerationOptions)options usingBlock:(void (NS_NOESCAPE ^)(KeyType key, ObjectType object, BOOL *stop))block;
- (NSSet<KeyType> *)keysOfEntriesPassingTest:(BOOL (NS_NOESCAPE ^)(KeyType key, ObjectType object, BOOL *stop))test;
- (NSSet<KeyType> *)keysOfEntriesWithOptions:(NSEnumerationOptions)options passingTest:(BOOL (NS_NOESCAPE ^)(KeyType key, ObjectType object, BOOL *stop))test;
+ (id)sharedKeySetForKeys:(NSArray<id<NSCopying>> *)keys;
@end
@interface NSMutableDictionary<KeyType, ObjectType> (NSExtendedMutableDictionary)
- (void)setDictionary:(NSDictionary<KeyType, ObjectType> *)other;
+ (NSMutableDictionary<KeyType, ObjectType> *)dictionaryWithSharedKeySet:(id)keySet;
@end

@interface NSSet<ObjectType> (NSExtendedSet)
+ (instancetype)setWithSet:(NSSet<ObjectType> *)set;
- (instancetype)initWithObjects:(ObjectType)first, ... NS_REQUIRES_NIL_TERMINATION;
- (instancetype)initWithSet:(NSSet<ObjectType> *)set copyItems:(BOOL)copy;
- (NSString *)descriptionWithLocale:(nullable id)locale;
- (NSEnumerator<ObjectType> *)objectEnumerator;
- (void)makeObjectsPerformSelector:(SEL)selector __attribute__((availability(swift, unavailable)));
- (void)makeObjectsPerformSelector:(SEL)selector withObject:(nullable id)argument __attribute__((availability(swift, unavailable)));
- (void)enumerateObjectsWithOptions:(NSEnumerationOptions)options usingBlock:(void (NS_NOESCAPE ^)(ObjectType object, BOOL *stop))block;
- (NSSet<ObjectType> *)objectsPassingTest:(BOOL (NS_NOESCAPE ^)(ObjectType object, BOOL *stop))test;
- (NSSet<ObjectType> *)objectsWithOptions:(NSEnumerationOptions)options passingTest:(BOOL (NS_NOESCAPE ^)(ObjectType object, BOOL *stop))test;
@end
@interface NSMutableSet<ObjectType> (NSExtendedMutableSet)
- (void)setSet:(NSSet<ObjectType> *)other;
@end
@interface NSCountedSet<ObjectType> : NSMutableSet<ObjectType>
- (instancetype)initWithCapacity:(NSUInteger)capacity;
- (instancetype)initWithArray:(NSArray<ObjectType> *)array;
- (instancetype)initWithSet:(NSSet<ObjectType> *)set;
- (NSUInteger)countForObject:(ObjectType)object;
@end

@interface NSOrderedSet<ObjectType> (NSExtendedOrderedSet)
+ (instancetype)orderedSetWithArray:(NSArray<ObjectType> *)array range:(NSRange)range copyItems:(BOOL)copy;
+ (instancetype)orderedSetWithSet:(NSSet<ObjectType> *)set copyItems:(BOOL)copy;
+ (instancetype)orderedSetWithOrderedSet:(NSOrderedSet<ObjectType> *)set range:(NSRange)range copyItems:(BOOL)copy;
- (instancetype)initWithSet:(NSSet<ObjectType> *)set copyItems:(BOOL)copy;
- (instancetype)initWithArray:(NSArray<ObjectType> *)array range:(NSRange)range copyItems:(BOOL)copy;
- (instancetype)initWithOrderedSet:(NSOrderedSet<ObjectType> *)set range:(NSRange)range copyItems:(BOOL)copy;
- (NSString *)descriptionWithLocale:(nullable id)locale;
- (NSString *)descriptionWithLocale:(nullable id)locale indent:(NSUInteger)level;
- (NSArray<ObjectType> *)objectsAtIndexes:(NSIndexSet *)indexes;
- (void)enumerateObjectsWithOptions:(NSEnumerationOptions)options usingBlock:(void (NS_NOESCAPE ^)(ObjectType object, NSUInteger index, BOOL *stop))block;
- (void)enumerateObjectsAtIndexes:(NSIndexSet *)indexes options:(NSEnumerationOptions)options
                       usingBlock:(void (NS_NOESCAPE ^)(ObjectType object, NSUInteger index, BOOL *stop))block;
- (NSUInteger)indexOfObjectPassingTest:(BOOL (NS_NOESCAPE ^)(ObjectType object, NSUInteger index, BOOL *stop))test;
- (NSUInteger)indexOfObjectWithOptions:(NSEnumerationOptions)options passingTest:(BOOL (NS_NOESCAPE ^)(ObjectType object, NSUInteger index, BOOL *stop))test;
- (NSUInteger)indexOfObjectAtIndexes:(NSIndexSet *)indexes options:(NSEnumerationOptions)options
                         passingTest:(BOOL (NS_NOESCAPE ^)(ObjectType object, NSUInteger index, BOOL *stop))test;
- (NSIndexSet *)indexesOfObjectsPassingTest:(BOOL (NS_NOESCAPE ^)(ObjectType object, NSUInteger index, BOOL *stop))test;
- (NSIndexSet *)indexesOfObjectsWithOptions:(NSEnumerationOptions)options passingTest:(BOOL (NS_NOESCAPE ^)(ObjectType object, NSUInteger index, BOOL *stop))test;
- (NSIndexSet *)indexesOfObjectsAtIndexes:(NSIndexSet *)indexes options:(NSEnumerationOptions)options
                              passingTest:(BOOL (NS_NOESCAPE ^)(ObjectType object, NSUInteger index, BOOL *stop))test;
- (NSUInteger)indexOfObject:(ObjectType)object inSortedRange:(NSRange)range options:(NSBinarySearchingOptions)options
            usingComparator:(NSComparator NS_NOESCAPE)comparator;
- (NSArray<ObjectType> *)sortedArrayUsingComparator:(NSComparator NS_NOESCAPE)comparator;
- (NSArray<ObjectType> *)sortedArrayWithOptions:(NSSortOptions)options usingComparator:(NSComparator NS_NOESCAPE)comparator;
- (NSOrderedCollectionDifference<ObjectType> *)differenceFromOrderedSet:(NSOrderedSet<ObjectType> *)other __attribute__((swift_private));
- (NSOrderedCollectionDifference<ObjectType> *)differenceFromOrderedSet:(NSOrderedSet<ObjectType> *)other
                                                            withOptions:(NSOrderedCollectionDifferenceCalculationOptions)options __attribute__((swift_private));
- (NSOrderedCollectionDifference<ObjectType> *)differenceFromOrderedSet:(NSOrderedSet<ObjectType> *)other
                                                            withOptions:(NSOrderedCollectionDifferenceCalculationOptions)options
                                                   usingEquivalenceTest:(BOOL (NS_NOESCAPE ^)(ObjectType a, ObjectType b))equal __attribute__((swift_private));
- (nullable NSOrderedSet<ObjectType> *)orderedSetByApplyingDifference:(NSOrderedCollectionDifference<ObjectType> *)difference __attribute__((swift_private));
@end
@interface NSMutableOrderedSet<ObjectType> (NSExtendedMutableOrderedSet)
- (void)removeObjectsInRange:(NSRange)range;
- (void)replaceObjectsAtIndexes:(NSIndexSet *)indexes withObjects:(NSArray<ObjectType> *)objects;
- (void)replaceObjectsInRange:(NSRange)range withObjects:(const ObjectType _Nonnull [_Nullable])objects count:(NSUInteger)count;
- (void)sortWithOptions:(NSSortOptions)options usingComparator:(NSComparator NS_NOESCAPE)comparator;
- (void)sortRange:(NSRange)range options:(NSSortOptions)options usingComparator:(NSComparator NS_NOESCAPE)comparator;
- (void)applyDifference:(NSOrderedCollectionDifference<ObjectType> *)difference __attribute__((swift_private));
@end

@interface NSIndexSet (NSIndexSetTests)
- (NSUInteger)indexPassingTest:(BOOL (NS_NOESCAPE ^)(NSUInteger index, BOOL *stop))test;
- (NSUInteger)indexWithOptions:(NSEnumerationOptions)options passingTest:(BOOL (NS_NOESCAPE ^)(NSUInteger index, BOOL *stop))test;
- (NSUInteger)indexInRange:(NSRange)range options:(NSEnumerationOptions)options passingTest:(BOOL (NS_NOESCAPE ^)(NSUInteger index, BOOL *stop))test;
- (NSIndexSet *)indexesPassingTest:(BOOL (NS_NOESCAPE ^)(NSUInteger index, BOOL *stop))test;
- (NSIndexSet *)indexesWithOptions:(NSEnumerationOptions)options passingTest:(BOOL (NS_NOESCAPE ^)(NSUInteger index, BOOL *stop))test;
- (NSIndexSet *)indexesInRange:(NSRange)range options:(NSEnumerationOptions)options passingTest:(BOOL (NS_NOESCAPE ^)(NSUInteger index, BOOL *stop))test;
@end

@interface NSHashTable<ObjectType> (NSPointerFunctions)
- (instancetype)initWithPointerFunctions:(NSPointerFunctions *)functions capacity:(NSUInteger)initialCapacity;
@end
@interface NSMapTable<KeyType, ObjectType> (NSPointerFunctions)
- (instancetype)initWithKeyPointerFunctions:(NSPointerFunctions *)keyFunctions valuePointerFunctions:(NSPointerFunctions *)valueFunctions
                                   capacity:(NSUInteger)initialCapacity;
@property (readonly, copy) NSPointerFunctions *keyPointerFunctions, *valuePointerFunctions;
@end
@interface NSPointerArray : NSObject <NSFastEnumeration, NSCopying>
- (instancetype)initWithOptions:(NSPointerFunctionsOptions)options;
- (instancetype)initWithPointerFunctions:(NSPointerFunctions *)functions;
+ (NSPointerArray *)pointerArrayWithOptions:(NSPointerFunctionsOptions)options;
+ (NSPointerArray *)pointerArrayWithPointerFunctions:(NSPointerFunctions *)functions;
+ (NSPointerArray *)strongObjectsPointerArray;
+ (NSPointerArray *)weakObjectsPointerArray;
@property (readonly, copy) NSPointerFunctions *pointerFunctions;
- (nullable void *)pointerAtIndex:(NSUInteger)index;
- (void)addPointer:(nullable void *)pointer;
- (void)removePointerAtIndex:(NSUInteger)index;
- (void)insertPointer:(nullable void *)item atIndex:(NSUInteger)index;
- (void)replacePointerAtIndex:(NSUInteger)index withPointer:(nullable void *)item;
- (void)compact;
@property NSUInteger count;
@property (readonly, copy) NSArray *allObjects;
@end

/* The same tables from C. */
typedef struct {
    NSUInteger (*_Nullable hash)(NSMapTable *table, const void *key);
    BOOL (*_Nullable isEqual)(NSMapTable *table, const void *key, const void *other);
    void (*_Nullable retain)(NSMapTable *table, const void *key);
    void (*_Nullable release)(NSMapTable *table, void *key);
    NSString *_Nullable (*_Nullable describe)(NSMapTable *table, const void *key);
    const void *_Nullable notAKeyMarker;
} NSMapTableKeyCallBacks;
typedef struct {
    void (*_Nullable retain)(NSMapTable *table, const void *value);
    void (*_Nullable release)(NSMapTable *table, void *value);
    NSString *_Nullable (*_Nullable describe)(NSMapTable *table, const void *value);
} NSMapTableValueCallBacks;
typedef struct {
    NSUInteger (*_Nullable hash)(NSHashTable *table, const void *item);
    BOOL (*_Nullable isEqual)(NSHashTable *table, const void *item, const void *other);
    void (*_Nullable retain)(NSHashTable *table, const void *item);
    void (*_Nullable release)(NSHashTable *table, void *item);
    NSString *_Nullable (*_Nullable describe)(NSHashTable *table, const void *item);
} NSHashTableCallBacks;
#define NSNotAnIntMapKey ((const void *)NSIntegerMin)
#define NSNotAnIntegerMapKey ((const void *)NSIntegerMin)
#define NSNotAPointerMapKey ((const void *)UINTPTR_MAX)
extern const NSMapTableKeyCallBacks NSIntegerMapKeyCallBacks, NSNonOwnedPointerMapKeyCallBacks, NSNonOwnedPointerOrNullMapKeyCallBacks,
    NSNonRetainedObjectMapKeyCallBacks, NSObjectMapKeyCallBacks, NSOwnedPointerMapKeyCallBacks, NSIntMapKeyCallBacks;
extern const NSMapTableValueCallBacks NSIntegerMapValueCallBacks, NSNonOwnedPointerMapValueCallBacks, NSObjectMapValueCallBacks,
    NSNonRetainedObjectMapValueCallBacks, NSOwnedPointerMapValueCallBacks, NSIntMapValueCallBacks;
extern const NSHashTableCallBacks NSIntegerHashCallBacks, NSNonOwnedPointerHashCallBacks, NSNonRetainedObjectHashCallBacks, NSObjectHashCallBacks,
    NSOwnedObjectIdentityHashCallBacks, NSOwnedPointerHashCallBacks, NSPointerToStructHashCallBacks, NSIntHashCallBacks;
typedef struct { NSUInteger _pi, _si; void *_Nullable _bs; } NSMapEnumerator;
typedef struct { NSUInteger _pi, _si; void *_Nullable _bs; } NSHashEnumerator;

NSMapTable *NSCreateMapTable(NSMapTableKeyCallBacks keys, NSMapTableValueCallBacks values, NSUInteger capacity);
NSMapTable *NSCreateMapTableWithZone(NSMapTableKeyCallBacks keys, NSMapTableValueCallBacks values, NSUInteger capacity, NSZone *_Nullable zone);
NSMapTable *NSCopyMapTableWithZone(NSMapTable *table, NSZone *_Nullable zone);
void NSFreeMapTable(NSMapTable *_Nullable table);
void NSResetMapTable(NSMapTable *table);
BOOL NSCompareMapTables(NSMapTable *table1, NSMapTable *table2);
BOOL NSMapMember(NSMapTable *table, const void *key, void *_Nullable *_Nullable originalKey, void *_Nullable *_Nullable value);
void *_Nullable NSMapGet(NSMapTable *_Nullable table, const void *_Nullable key);
void NSMapInsert(NSMapTable *table, const void *_Nullable key, const void *_Nullable value);
void NSMapInsertKnownAbsent(NSMapTable *table, const void *_Nullable key, const void *_Nullable value);
void *_Nullable NSMapInsertIfAbsent(NSMapTable *table, const void *_Nullable key, const void *_Nullable value);
void NSMapRemove(NSMapTable *table, const void *_Nullable key);
NSMapEnumerator NSEnumerateMapTable(NSMapTable *table);
BOOL NSNextMapEnumeratorPair(NSMapEnumerator *enumerator, void *_Nullable *_Nullable key, void *_Nullable *_Nullable value);
void NSEndMapTableEnumeration(NSMapEnumerator *enumerator);
NSUInteger NSCountMapTable(NSMapTable *table);
NSString *NSStringFromMapTable(NSMapTable *table);
NSArray *NSAllMapTableKeys(NSMapTable *table);
NSArray *NSAllMapTableValues(NSMapTable *table);

NSHashTable *NSCreateHashTable(NSHashTableCallBacks callBacks, NSUInteger capacity);
NSHashTable *NSCreateHashTableWithZone(NSHashTableCallBacks callBacks, NSUInteger capacity, NSZone *_Nullable zone);
NSHashTable *NSCopyHashTableWithZone(NSHashTable *table, NSZone *_Nullable zone);
void NSFreeHashTable(NSHashTable *_Nullable table);
void NSResetHashTable(NSHashTable *table);
BOOL NSCompareHashTables(NSHashTable *table1, NSHashTable *table2);
void *_Nullable NSHashGet(NSHashTable *table, const void *_Nullable pointer);
void NSHashInsert(NSHashTable *table, const void *_Nullable pointer);
void NSHashInsertKnownAbsent(NSHashTable *table, const void *_Nullable pointer);
void *_Nullable NSHashInsertIfAbsent(NSHashTable *table, const void *_Nullable pointer);
void NSHashRemove(NSHashTable *table, const void *_Nullable pointer);
NSHashEnumerator NSEnumerateHashTable(NSHashTable *table);
void *_Nullable NSNextHashEnumeratorItem(NSHashEnumerator *enumerator);
void NSEndHashTableEnumeration(NSHashEnumerator *enumerator);
NSUInteger NSCountHashTable(NSHashTable *table);
NSString *NSStringFromHashTable(NSHashTable *table);
NSArray *NSAllHashTableObjects(NSHashTable *table);

#pragma clang assume_nonnull end
#endif

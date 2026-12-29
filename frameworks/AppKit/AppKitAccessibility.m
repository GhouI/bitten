/* The NSAccessibility protocol's properties on responders and menu items,
 * kept as associated values (no assistive technology reads them here). */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

NSString *const NSAccessibilityException = @"NSAccessibilityException";
NSString *const NSAccessibilityErrorCodeExceptionInfo = @"NSAccessibilityErrorCodeExceptionInfo";
NSString *const NSAccessibilityMenuBarItemRole = @"AXMenuBarItem";
NSString *const NSAccessibilityPickAction = @"AXPick";
NSString *const NSAccessibilityBackgroundColorTextAttribute = @"AXBackgroundColor";
NSString *const NSAccessibilityCellForColumnAndRowParameterizedAttribute = @"AXCellForColumnAndRow";
NSString *const NSAccessibilityColumnIndexRangeAttribute = @"AXColumnIndexRange";
NSString *const NSAccessibilityColumnsAttribute = @"AXColumns";
NSString *const NSAccessibilityConfirmAction = @"AXConfirm";
NSString *const NSAccessibilityContentsAttribute = @"AXContents";
NSString *const NSAccessibilityEnabledAttribute = @"AXEnabled";
NSString *const NSAccessibilityExpandedAttribute = @"AXExpanded";
NSString *const NSAccessibilityFontFamilyKey = @"AXFontFamily";
NSString *const NSAccessibilityFontNameKey = @"AXFontName";
NSString *const NSAccessibilityFontSizeKey = @"AXFontSize";
NSString *const NSAccessibilityFontTextAttribute = @"AXFont";
NSString *const NSAccessibilityForegroundColorTextAttribute = @"AXForegroundColor";
NSString *const NSAccessibilityHeaderAttribute = @"AXHeader";
NSString *const NSAccessibilityHelpAttribute = @"AXHelp";
NSString *const NSAccessibilityHelpTagRole = @"AXHelpTag";
NSString *const NSAccessibilityHorizontalOrientationValue = @"AXHorizontalOrientation";
NSString *const NSAccessibilityIndexAttribute = @"AXIndex";
NSString *const NSAccessibilityInsertionPointLineNumberAttribute = @"AXInsertionPointLineNumber";
NSString *const NSAccessibilityLanguageTextAttribute = @"AXLanguage";
NSString *const NSAccessibilityLinkTextAttribute = @"AXLink";
NSString *const NSAccessibilityMaxValueAttribute = @"AXMaxValue";
NSString *const NSAccessibilityMinValueAttribute = @"AXMinValue";
NSString *const NSAccessibilityMisspelledTextAttribute = @"AXMisspelled";
NSString *const NSAccessibilityMovedNotification = @"AXMoved";
NSString *const NSAccessibilityNextContentsAttribute = @"AXNextContents";
NSString *const NSAccessibilityNumberOfCharactersAttribute = @"AXNumberOfCharacters";
NSString *const NSAccessibilityOutlineRowSubrole = @"AXOutlineRow";
NSString *const NSAccessibilityPreviousContentsAttribute = @"AXPreviousContents";
NSString *const NSAccessibilityRangeForIndexParameterizedAttribute = @"AXRangeForIndex";
NSString *const NSAccessibilityRoleDescriptionAttribute = @"AXRoleDescription";
NSString *const NSAccessibilityRowCountChangedNotification = @"AXRowCountChanged";
NSString *const NSAccessibilityRowIndexRangeAttribute = @"AXRowIndexRange";
NSString *const NSAccessibilityRowsAttribute = @"AXRows";
NSString *const NSAccessibilitySelectedAttribute = @"AXSelected";
NSString *const NSAccessibilitySelectedChildrenAttribute = @"AXSelectedChildren";
NSString *const NSAccessibilitySelectedChildrenChangedNotification = @"AXSelectedChildrenChanged";
NSString *const NSAccessibilitySelectedColumnsAttribute = @"AXSelectedColumns";
NSString *const NSAccessibilitySelectedRowsAttribute = @"AXSelectedRows";
NSString *const NSAccessibilitySelectedRowsChangedNotification = @"AXSelectedRowsChanged";
NSString *const NSAccessibilitySelectedTextAttribute = @"AXSelectedText";
NSString *const NSAccessibilitySelectedTextRangesAttribute = @"AXSelectedTextRanges";
NSString *const NSAccessibilityServesAsTitleForUIElementsAttribute = @"AXServesAsTitleForUIElements";
NSString *const NSAccessibilityStrikethroughColorTextAttribute = @"AXStrikethroughColor";
NSString *const NSAccessibilityStrikethroughTextAttribute = @"AXStrikethrough";
NSString *const NSAccessibilityTableRowSubrole = @"AXTableRow";
NSString *const NSAccessibilityTabsAttribute = @"AXTabs";
NSString *const NSAccessibilityTitleUIElementAttribute = @"AXTitleUIElement";
NSString *const NSAccessibilityTextAlignmentAttribute = @"AXTextAlignment";
NSString *const NSAccessibilityToggleSubrole = @"AXToggle";
NSString *const NSAccessibilityTopLevelUIElementAttribute = @"AXTopLevelUIElement";
NSString *const NSAccessibilityUnderlineColorTextAttribute = @"AXUnderlineColor";
NSString *const NSAccessibilityUnderlineTextAttribute = @"AXUnderline";
NSString *const NSAccessibilityVerticalOrientationValue = @"AXVerticalOrientation";
NSString *const NSAccessibilityVisibleCharacterRangeAttribute = @"AXVisibleCharacterRange";
NSString *const NSAccessibilityVisibleChildrenAttribute = @"AXVisibleChildren";
NSString *const NSAccessibilityVisibleColumnsAttribute = @"AXVisibleColumns";
NSString *const NSAccessibilityVisibleNameKey = @"AXVisibleName";
NSString *const NSAccessibilityVisibleRowsAttribute = @"AXVisibleRows";
NSString *const NSAccessibilityWindowAttribute = @"AXWindow";

static const char kAccessibilityOverridesKey;

@implementation NSObject (NSAccessibilityOverrides)
- (BOOL)accessibilitySetOverrideValue:(id)value forAttribute:(NSString *)attribute {
    if (attribute.length == 0 || [self isKindOfClass:[NSSegmentedCell class]]) return NO;
    NSMutableDictionary<NSString *, id> *overrides = objc_getAssociatedObject(self, &kAccessibilityOverridesKey);
    if (value) {
        if (!overrides) {
            overrides = [NSMutableDictionary dictionary];
            objc_setAssociatedObject(self, &kAccessibilityOverridesKey, overrides, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        overrides[attribute] = value;
    } else if (overrides) {
        [overrides removeObjectForKey:attribute];
        if (overrides.count == 0)
            objc_setAssociatedObject(self, &kAccessibilityOverridesKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return YES;
}
- (id)_bn_accessibilityOverrideValueForAttribute:(NSString *)attribute {
    if (!attribute.length) return nil;
    NSDictionary<NSString *, id> *overrides = objc_getAssociatedObject(self, &kAccessibilityOverridesKey);
    return overrides[attribute];
}
- (id)accessibilityAttributeValue:(NSString *)attribute {
    if (!attribute.length) return nil;
    id override = [self _bn_accessibilityOverrideValueForAttribute:attribute];
    if (override) return override;
    if ([attribute isEqualToString:@"AXRole"] && [self respondsToSelector:@selector(accessibilityRole)])
        return [(id)self accessibilityRole];
    if ([attribute isEqualToString:@"AXSubrole"] && [self respondsToSelector:@selector(accessibilitySubrole)])
        return [(id)self accessibilitySubrole];
    if ([attribute isEqualToString:@"AXRoleDescription"] && [self respondsToSelector:@selector(accessibilityRoleDescription)])
        return [(id)self accessibilityRoleDescription];
    if ([attribute isEqualToString:@"AXTitle"] && [self respondsToSelector:@selector(accessibilityTitle)])
        return [(id)self accessibilityTitle];
    if ([attribute isEqualToString:@"AXDescription"] && [self respondsToSelector:@selector(accessibilityLabel)])
        return [(id)self accessibilityLabel];
    if ([attribute isEqualToString:@"AXHelp"] && [self respondsToSelector:@selector(accessibilityHelp)])
        return [(id)self accessibilityHelp];
    if ([attribute isEqualToString:@"AXValue"] && [self respondsToSelector:@selector(accessibilityValue)])
        return [(id)self accessibilityValue];
    if ([attribute isEqualToString:@"AXValueDescription"] && [self respondsToSelector:@selector(accessibilityValueDescription)])
        return [(id)self accessibilityValueDescription];
    if ([attribute isEqualToString:@"AXIdentifier"] && [self respondsToSelector:@selector(accessibilityIdentifier)])
        return [(id)self accessibilityIdentifier];
    if ([attribute isEqualToString:@"AXPlaceholderValue"] && [self respondsToSelector:@selector(accessibilityPlaceholderValue)])
        return [(id)self accessibilityPlaceholderValue];
    if ([attribute isEqualToString:@"AXParent"] && [self respondsToSelector:@selector(accessibilityParent)])
        return [(id)self accessibilityParent];
    if ([attribute isEqualToString:@"AXChildren"] && [self respondsToSelector:@selector(accessibilityChildren)])
        return [(id)self accessibilityChildren];
    if ([attribute isEqualToString:@"AXSelectedChildren"] && [self respondsToSelector:@selector(accessibilitySelectedChildren)])
        return [(id)self accessibilitySelectedChildren];
    if ([attribute isEqualToString:@"AXMinValue"] && [self respondsToSelector:@selector(accessibilityMinValue)])
        return [(id)self accessibilityMinValue];
    if ([attribute isEqualToString:@"AXMaxValue"] && [self respondsToSelector:@selector(accessibilityMaxValue)])
        return [(id)self accessibilityMaxValue];
    if ([attribute isEqualToString:@"AXRows"] && [self respondsToSelector:@selector(accessibilityRows)])
        return [(id)self accessibilityRows];
    if ([attribute isEqualToString:@"AXSelectedRows"] && [self respondsToSelector:@selector(accessibilitySelectedRows)])
        return [(id)self accessibilitySelectedRows];
    if ([attribute isEqualToString:@"AXVisibleRows"] && [self respondsToSelector:@selector(accessibilityVisibleRows)])
        return [(id)self accessibilityVisibleRows];
    if ([attribute isEqualToString:@"AXSelectedText"] && [self respondsToSelector:@selector(accessibilitySelectedText)])
        return [(id)self accessibilitySelectedText];
    if ([attribute isEqualToString:@"AXOrientation"] && [self respondsToSelector:@selector(accessibilityOrientation)])
        return [(id)self accessibilityOrientation];
    if ([attribute isEqualToString:@"AXEnabled"] && [self respondsToSelector:@selector(isAccessibilityEnabled)])
        return @([(id)self isAccessibilityEnabled]);
    if ([attribute isEqualToString:@"AXFocused"] && [self respondsToSelector:@selector(isAccessibilityFocused)])
        return @([(id)self isAccessibilityFocused]);
    if ([attribute isEqualToString:@"AXSelected"] && [self respondsToSelector:@selector(isAccessibilitySelected)])
        return @([(id)self isAccessibilitySelected]);
    if ([attribute isEqualToString:@"AXExpanded"] && [self respondsToSelector:@selector(isAccessibilityExpanded)])
        return @([(id)self isAccessibilityExpanded]);
    if ([attribute isEqualToString:@"AXHidden"] && [self respondsToSelector:@selector(isAccessibilityHidden)])
        return @([(id)self isAccessibilityHidden]);
    return nil;
}
- (NSArray<NSString *> *)accessibilityAttributeNames {
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    NSDictionary<NSString *, id> *overrides = objc_getAssociatedObject(self, &kAccessibilityOverridesKey);
    if (overrides) [names addObjectsFromArray:overrides.allKeys];
    NSArray<NSString *> *standard = @[
        @"AXRole", @"AXSubrole", @"AXRoleDescription", @"AXTitle", @"AXDescription", @"AXHelp", @"AXValue",
        @"AXIdentifier", @"AXParent", @"AXChildren", @"AXEnabled", @"AXFocused"
    ];
    for (NSString *attr in standard) {
        if (![names containsObject:attr] && [self accessibilityAttributeValue:attr] != nil)
            [names addObject:attr];
    }
    return [names copy];
}
- (BOOL)accessibilityIsAttributeSettable:(NSString *)attribute {
    (void)attribute;
    return NO;
}
- (void)accessibilitySetValue:(id)value forAttribute:(NSString *)attribute {
    (void)value;
    (void)attribute;
}
@end

@implementation NSResponder (BittenAccessibility)
- (NSString *)accessibilityLabel { return objc_getAssociatedObject(self, @selector(accessibilityLabel)); }
- (void)setAccessibilityLabel:(NSString *)v { objc_setAssociatedObject(self, @selector(accessibilityLabel), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSString *)accessibilityTitle { return objc_getAssociatedObject(self, @selector(accessibilityTitle)); }
- (void)setAccessibilityTitle:(NSString *)v { objc_setAssociatedObject(self, @selector(accessibilityTitle), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSString *)accessibilityHelp { return objc_getAssociatedObject(self, @selector(accessibilityHelp)); }
- (void)setAccessibilityHelp:(NSString *)v { objc_setAssociatedObject(self, @selector(accessibilityHelp), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (id)accessibilityValue { return objc_getAssociatedObject(self, @selector(accessibilityValue)); }
- (void)setAccessibilityValue:(id)v { objc_setAssociatedObject(self, @selector(accessibilityValue), v, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (NSAccessibilityRole)accessibilityRole { return objc_getAssociatedObject(self, @selector(accessibilityRole)); }
- (void)setAccessibilityRole:(NSAccessibilityRole)v { objc_setAssociatedObject(self, @selector(accessibilityRole), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSString *)accessibilitySubrole { return objc_getAssociatedObject(self, @selector(accessibilitySubrole)); }
- (void)setAccessibilitySubrole:(NSString *)v { objc_setAssociatedObject(self, @selector(accessibilitySubrole), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSString *)accessibilityRoleDescription { return objc_getAssociatedObject(self, @selector(accessibilityRoleDescription)); }
- (void)setAccessibilityRoleDescription:(NSString *)v { objc_setAssociatedObject(self, @selector(accessibilityRoleDescription), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSString *)accessibilityIdentifier { return objc_getAssociatedObject(self, @selector(accessibilityIdentifier)); }
- (void)setAccessibilityIdentifier:(NSString *)v { objc_setAssociatedObject(self, @selector(accessibilityIdentifier), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSString *)accessibilityPlaceholderValue { return objc_getAssociatedObject(self, @selector(accessibilityPlaceholderValue)); }
- (void)setAccessibilityPlaceholderValue:(NSString *)v { objc_setAssociatedObject(self, @selector(accessibilityPlaceholderValue), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSString *)accessibilityValueDescription { return objc_getAssociatedObject(self, @selector(accessibilityValueDescription)); }
- (void)setAccessibilityValueDescription:(NSString *)v { objc_setAssociatedObject(self, @selector(accessibilityValueDescription), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSArray *)accessibilityChildren { return objc_getAssociatedObject(self, @selector(accessibilityChildren)); }
- (void)setAccessibilityChildren:(NSArray *)v { objc_setAssociatedObject(self, @selector(accessibilityChildren), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSArray *)accessibilityCustomActions { return objc_getAssociatedObject(self, @selector(accessibilityCustomActions)); }
- (void)setAccessibilityCustomActions:(NSArray *)v { objc_setAssociatedObject(self, @selector(accessibilityCustomActions), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSArray *)accessibilitySelectedChildren { return objc_getAssociatedObject(self, @selector(accessibilitySelectedChildren)); }
- (void)setAccessibilitySelectedChildren:(NSArray *)v { objc_setAssociatedObject(self, @selector(accessibilitySelectedChildren), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (id)accessibilityParent { return objc_getAssociatedObject(self, @selector(accessibilityParent)); }
- (void)setAccessibilityParent:(id)v { objc_setAssociatedObject(self, @selector(accessibilityParent), v, OBJC_ASSOCIATION_ASSIGN); }
- (id)accessibilityMinValue { return objc_getAssociatedObject(self, @selector(accessibilityMinValue)); }
- (void)setAccessibilityMinValue:(id)v { objc_setAssociatedObject(self, @selector(accessibilityMinValue), v, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (id)accessibilityMaxValue { return objc_getAssociatedObject(self, @selector(accessibilityMaxValue)); }
- (void)setAccessibilityMaxValue:(id)v { objc_setAssociatedObject(self, @selector(accessibilityMaxValue), v, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (NSArray *)accessibilityRows { return objc_getAssociatedObject(self, @selector(accessibilityRows)); }
- (void)setAccessibilityRows:(NSArray *)v { objc_setAssociatedObject(self, @selector(accessibilityRows), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSArray *)accessibilitySelectedRows { return objc_getAssociatedObject(self, @selector(accessibilitySelectedRows)); }
- (void)setAccessibilitySelectedRows:(NSArray *)v { objc_setAssociatedObject(self, @selector(accessibilitySelectedRows), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSArray *)accessibilityVisibleRows { return objc_getAssociatedObject(self, @selector(accessibilityVisibleRows)); }
- (void)setAccessibilityVisibleRows:(NSArray *)v { objc_setAssociatedObject(self, @selector(accessibilityVisibleRows), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSString *)accessibilitySelectedText { return objc_getAssociatedObject(self, @selector(accessibilitySelectedText)); }
- (void)setAccessibilitySelectedText:(NSString *)v { objc_setAssociatedObject(self, @selector(accessibilitySelectedText), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSNumber *)accessibilityOrientation { return objc_getAssociatedObject(self, @selector(accessibilityOrientation)); }
- (void)setAccessibilityOrientation:(NSNumber *)v { objc_setAssociatedObject(self, @selector(accessibilityOrientation), v, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (NSNumber *)accessibilityIndex { return objc_getAssociatedObject(self, @selector(accessibilityIndex)); }
- (void)setAccessibilityIndex:(NSNumber *)v { objc_setAssociatedObject(self, @selector(accessibilityIndex), v, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (BOOL)isAccessibilityElement {
    NSNumber *v = objc_getAssociatedObject(self, @selector(isAccessibilityElement));
    return v ? v.boolValue : NO;
}
- (void)setAccessibilityElement:(BOOL)v { objc_setAssociatedObject(self, @selector(isAccessibilityElement), @(v), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (BOOL)isAccessibilityEnabled {
    NSNumber *v = objc_getAssociatedObject(self, @selector(isAccessibilityEnabled));
    return v ? v.boolValue : YES;
}
- (void)setAccessibilityEnabled:(BOOL)v { objc_setAssociatedObject(self, @selector(isAccessibilityEnabled), @(v), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (BOOL)isAccessibilityHidden {
    NSNumber *v = objc_getAssociatedObject(self, @selector(isAccessibilityHidden));
    return v ? v.boolValue : NO;
}
- (void)setAccessibilityHidden:(BOOL)v { objc_setAssociatedObject(self, @selector(isAccessibilityHidden), @(v), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (BOOL)isAccessibilitySelected {
    NSNumber *v = objc_getAssociatedObject(self, @selector(isAccessibilitySelected));
    return v ? v.boolValue : NO;
}
- (void)setAccessibilitySelected:(BOOL)v { objc_setAssociatedObject(self, @selector(isAccessibilitySelected), @(v), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (BOOL)isAccessibilityFocused {
    NSNumber *v = objc_getAssociatedObject(self, @selector(isAccessibilityFocused));
    return v ? v.boolValue : NO;
}
- (void)setAccessibilityFocused:(BOOL)v { objc_setAssociatedObject(self, @selector(isAccessibilityFocused), @(v), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (BOOL)isAccessibilityExpanded {
    NSNumber *v = objc_getAssociatedObject(self, @selector(isAccessibilityExpanded));
    return v ? v.boolValue : NO;
}
- (void)setAccessibilityExpanded:(BOOL)v { objc_setAssociatedObject(self, @selector(isAccessibilityExpanded), @(v), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (NSRect)accessibilityFrame { return NSZeroRect; }
- (BOOL)accessibilityPerformPress { return NO; }
- (BOOL)accessibilityPerformIncrement { return NO; }
- (BOOL)accessibilityPerformDecrement { return NO; }
- (id)accessibilityHitTest:(NSPoint)p { return self; }
- (id)accessibilityFocusedUIElement { return self; }
- (BOOL)isAccessibilityBridgeActive { return NO; }
@end

@implementation NSMenuItem (BittenAccessibility)
- (NSString *)accessibilityLabel { return objc_getAssociatedObject(self, @selector(accessibilityLabel)); }
- (void)setAccessibilityLabel:(NSString *)v { objc_setAssociatedObject(self, @selector(accessibilityLabel), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSString *)accessibilityTitle { return objc_getAssociatedObject(self, @selector(accessibilityTitle)); }
- (void)setAccessibilityTitle:(NSString *)v { objc_setAssociatedObject(self, @selector(accessibilityTitle), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSString *)accessibilityHelp { return objc_getAssociatedObject(self, @selector(accessibilityHelp)); }
- (void)setAccessibilityHelp:(NSString *)v { objc_setAssociatedObject(self, @selector(accessibilityHelp), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (id)accessibilityValue { return objc_getAssociatedObject(self, @selector(accessibilityValue)); }
- (void)setAccessibilityValue:(id)v { objc_setAssociatedObject(self, @selector(accessibilityValue), v, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (NSAccessibilityRole)accessibilityRole { return objc_getAssociatedObject(self, @selector(accessibilityRole)); }
- (void)setAccessibilityRole:(NSAccessibilityRole)v { objc_setAssociatedObject(self, @selector(accessibilityRole), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSString *)accessibilitySubrole { return objc_getAssociatedObject(self, @selector(accessibilitySubrole)); }
- (void)setAccessibilitySubrole:(NSString *)v { objc_setAssociatedObject(self, @selector(accessibilitySubrole), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSString *)accessibilityRoleDescription { return objc_getAssociatedObject(self, @selector(accessibilityRoleDescription)); }
- (void)setAccessibilityRoleDescription:(NSString *)v { objc_setAssociatedObject(self, @selector(accessibilityRoleDescription), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSString *)accessibilityIdentifier { return objc_getAssociatedObject(self, @selector(accessibilityIdentifier)); }
- (void)setAccessibilityIdentifier:(NSString *)v { objc_setAssociatedObject(self, @selector(accessibilityIdentifier), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSString *)accessibilityPlaceholderValue { return objc_getAssociatedObject(self, @selector(accessibilityPlaceholderValue)); }
- (void)setAccessibilityPlaceholderValue:(NSString *)v { objc_setAssociatedObject(self, @selector(accessibilityPlaceholderValue), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSString *)accessibilityValueDescription { return objc_getAssociatedObject(self, @selector(accessibilityValueDescription)); }
- (void)setAccessibilityValueDescription:(NSString *)v { objc_setAssociatedObject(self, @selector(accessibilityValueDescription), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSArray *)accessibilityChildren { return objc_getAssociatedObject(self, @selector(accessibilityChildren)); }
- (void)setAccessibilityChildren:(NSArray *)v { objc_setAssociatedObject(self, @selector(accessibilityChildren), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSArray *)accessibilityCustomActions { return objc_getAssociatedObject(self, @selector(accessibilityCustomActions)); }
- (void)setAccessibilityCustomActions:(NSArray *)v { objc_setAssociatedObject(self, @selector(accessibilityCustomActions), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSArray *)accessibilitySelectedChildren { return objc_getAssociatedObject(self, @selector(accessibilitySelectedChildren)); }
- (void)setAccessibilitySelectedChildren:(NSArray *)v { objc_setAssociatedObject(self, @selector(accessibilitySelectedChildren), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (id)accessibilityParent { return objc_getAssociatedObject(self, @selector(accessibilityParent)); }
- (void)setAccessibilityParent:(id)v { objc_setAssociatedObject(self, @selector(accessibilityParent), v, OBJC_ASSOCIATION_ASSIGN); }
- (id)accessibilityMinValue { return objc_getAssociatedObject(self, @selector(accessibilityMinValue)); }
- (void)setAccessibilityMinValue:(id)v { objc_setAssociatedObject(self, @selector(accessibilityMinValue), v, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (id)accessibilityMaxValue { return objc_getAssociatedObject(self, @selector(accessibilityMaxValue)); }
- (void)setAccessibilityMaxValue:(id)v { objc_setAssociatedObject(self, @selector(accessibilityMaxValue), v, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (NSArray *)accessibilityRows { return objc_getAssociatedObject(self, @selector(accessibilityRows)); }
- (void)setAccessibilityRows:(NSArray *)v { objc_setAssociatedObject(self, @selector(accessibilityRows), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSArray *)accessibilitySelectedRows { return objc_getAssociatedObject(self, @selector(accessibilitySelectedRows)); }
- (void)setAccessibilitySelectedRows:(NSArray *)v { objc_setAssociatedObject(self, @selector(accessibilitySelectedRows), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSArray *)accessibilityVisibleRows { return objc_getAssociatedObject(self, @selector(accessibilityVisibleRows)); }
- (void)setAccessibilityVisibleRows:(NSArray *)v { objc_setAssociatedObject(self, @selector(accessibilityVisibleRows), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSString *)accessibilitySelectedText { return objc_getAssociatedObject(self, @selector(accessibilitySelectedText)); }
- (void)setAccessibilitySelectedText:(NSString *)v { objc_setAssociatedObject(self, @selector(accessibilitySelectedText), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSNumber *)accessibilityOrientation { return objc_getAssociatedObject(self, @selector(accessibilityOrientation)); }
- (void)setAccessibilityOrientation:(NSNumber *)v { objc_setAssociatedObject(self, @selector(accessibilityOrientation), v, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (NSNumber *)accessibilityIndex { return objc_getAssociatedObject(self, @selector(accessibilityIndex)); }
- (void)setAccessibilityIndex:(NSNumber *)v { objc_setAssociatedObject(self, @selector(accessibilityIndex), v, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (BOOL)isAccessibilityElement {
    NSNumber *v = objc_getAssociatedObject(self, @selector(isAccessibilityElement));
    return v ? v.boolValue : NO;
}
- (void)setAccessibilityElement:(BOOL)v { objc_setAssociatedObject(self, @selector(isAccessibilityElement), @(v), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (BOOL)isAccessibilityEnabled {
    NSNumber *v = objc_getAssociatedObject(self, @selector(isAccessibilityEnabled));
    return v ? v.boolValue : YES;
}
- (void)setAccessibilityEnabled:(BOOL)v { objc_setAssociatedObject(self, @selector(isAccessibilityEnabled), @(v), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (BOOL)isAccessibilityHidden {
    NSNumber *v = objc_getAssociatedObject(self, @selector(isAccessibilityHidden));
    return v ? v.boolValue : NO;
}
- (void)setAccessibilityHidden:(BOOL)v { objc_setAssociatedObject(self, @selector(isAccessibilityHidden), @(v), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (BOOL)isAccessibilitySelected {
    NSNumber *v = objc_getAssociatedObject(self, @selector(isAccessibilitySelected));
    return v ? v.boolValue : NO;
}
- (void)setAccessibilitySelected:(BOOL)v { objc_setAssociatedObject(self, @selector(isAccessibilitySelected), @(v), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (BOOL)isAccessibilityFocused {
    NSNumber *v = objc_getAssociatedObject(self, @selector(isAccessibilityFocused));
    return v ? v.boolValue : NO;
}
- (void)setAccessibilityFocused:(BOOL)v { objc_setAssociatedObject(self, @selector(isAccessibilityFocused), @(v), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (BOOL)isAccessibilityExpanded {
    NSNumber *v = objc_getAssociatedObject(self, @selector(isAccessibilityExpanded));
    return v ? v.boolValue : NO;
}
- (void)setAccessibilityExpanded:(BOOL)v { objc_setAssociatedObject(self, @selector(isAccessibilityExpanded), @(v), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (NSRect)accessibilityFrame { return NSZeroRect; }
- (BOOL)accessibilityPerformPress { return NO; }
- (BOOL)accessibilityPerformIncrement { return NO; }
- (BOOL)accessibilityPerformDecrement { return NO; }
- (id)accessibilityHitTest:(NSPoint)p { return self; }
- (id)accessibilityFocusedUIElement { return self; }
- (BOOL)isAccessibilityBridgeActive { return NO; }
@end

@implementation NSMenu (BittenAccessibility)
- (NSString *)accessibilityLabel { return objc_getAssociatedObject(self, @selector(accessibilityLabel)); }
- (void)setAccessibilityLabel:(NSString *)v { objc_setAssociatedObject(self, @selector(accessibilityLabel), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSString *)accessibilityTitle { return objc_getAssociatedObject(self, @selector(accessibilityTitle)); }
- (void)setAccessibilityTitle:(NSString *)v { objc_setAssociatedObject(self, @selector(accessibilityTitle), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSString *)accessibilityHelp { return objc_getAssociatedObject(self, @selector(accessibilityHelp)); }
- (void)setAccessibilityHelp:(NSString *)v { objc_setAssociatedObject(self, @selector(accessibilityHelp), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (id)accessibilityValue { return objc_getAssociatedObject(self, @selector(accessibilityValue)); }
- (void)setAccessibilityValue:(id)v { objc_setAssociatedObject(self, @selector(accessibilityValue), v, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (NSAccessibilityRole)accessibilityRole { return objc_getAssociatedObject(self, @selector(accessibilityRole)); }
- (void)setAccessibilityRole:(NSAccessibilityRole)v { objc_setAssociatedObject(self, @selector(accessibilityRole), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSString *)accessibilitySubrole { return objc_getAssociatedObject(self, @selector(accessibilitySubrole)); }
- (void)setAccessibilitySubrole:(NSString *)v { objc_setAssociatedObject(self, @selector(accessibilitySubrole), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSString *)accessibilityRoleDescription { return objc_getAssociatedObject(self, @selector(accessibilityRoleDescription)); }
- (void)setAccessibilityRoleDescription:(NSString *)v { objc_setAssociatedObject(self, @selector(accessibilityRoleDescription), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSString *)accessibilityIdentifier { return objc_getAssociatedObject(self, @selector(accessibilityIdentifier)); }
- (void)setAccessibilityIdentifier:(NSString *)v { objc_setAssociatedObject(self, @selector(accessibilityIdentifier), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSString *)accessibilityPlaceholderValue { return objc_getAssociatedObject(self, @selector(accessibilityPlaceholderValue)); }
- (void)setAccessibilityPlaceholderValue:(NSString *)v { objc_setAssociatedObject(self, @selector(accessibilityPlaceholderValue), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSString *)accessibilityValueDescription { return objc_getAssociatedObject(self, @selector(accessibilityValueDescription)); }
- (void)setAccessibilityValueDescription:(NSString *)v { objc_setAssociatedObject(self, @selector(accessibilityValueDescription), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSArray *)accessibilityChildren { return objc_getAssociatedObject(self, @selector(accessibilityChildren)); }
- (void)setAccessibilityChildren:(NSArray *)v { objc_setAssociatedObject(self, @selector(accessibilityChildren), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSArray *)accessibilityCustomActions { return objc_getAssociatedObject(self, @selector(accessibilityCustomActions)); }
- (void)setAccessibilityCustomActions:(NSArray *)v { objc_setAssociatedObject(self, @selector(accessibilityCustomActions), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSArray *)accessibilitySelectedChildren { return objc_getAssociatedObject(self, @selector(accessibilitySelectedChildren)); }
- (void)setAccessibilitySelectedChildren:(NSArray *)v { objc_setAssociatedObject(self, @selector(accessibilitySelectedChildren), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (id)accessibilityParent { return objc_getAssociatedObject(self, @selector(accessibilityParent)); }
- (void)setAccessibilityParent:(id)v { objc_setAssociatedObject(self, @selector(accessibilityParent), v, OBJC_ASSOCIATION_ASSIGN); }
- (id)accessibilityMinValue { return objc_getAssociatedObject(self, @selector(accessibilityMinValue)); }
- (void)setAccessibilityMinValue:(id)v { objc_setAssociatedObject(self, @selector(accessibilityMinValue), v, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (id)accessibilityMaxValue { return objc_getAssociatedObject(self, @selector(accessibilityMaxValue)); }
- (void)setAccessibilityMaxValue:(id)v { objc_setAssociatedObject(self, @selector(accessibilityMaxValue), v, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (NSArray *)accessibilityRows { return objc_getAssociatedObject(self, @selector(accessibilityRows)); }
- (void)setAccessibilityRows:(NSArray *)v { objc_setAssociatedObject(self, @selector(accessibilityRows), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSArray *)accessibilitySelectedRows { return objc_getAssociatedObject(self, @selector(accessibilitySelectedRows)); }
- (void)setAccessibilitySelectedRows:(NSArray *)v { objc_setAssociatedObject(self, @selector(accessibilitySelectedRows), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSArray *)accessibilityVisibleRows { return objc_getAssociatedObject(self, @selector(accessibilityVisibleRows)); }
- (void)setAccessibilityVisibleRows:(NSArray *)v { objc_setAssociatedObject(self, @selector(accessibilityVisibleRows), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSString *)accessibilitySelectedText { return objc_getAssociatedObject(self, @selector(accessibilitySelectedText)); }
- (void)setAccessibilitySelectedText:(NSString *)v { objc_setAssociatedObject(self, @selector(accessibilitySelectedText), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSNumber *)accessibilityOrientation { return objc_getAssociatedObject(self, @selector(accessibilityOrientation)); }
- (void)setAccessibilityOrientation:(NSNumber *)v { objc_setAssociatedObject(self, @selector(accessibilityOrientation), v, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (NSNumber *)accessibilityIndex { return objc_getAssociatedObject(self, @selector(accessibilityIndex)); }
- (void)setAccessibilityIndex:(NSNumber *)v { objc_setAssociatedObject(self, @selector(accessibilityIndex), v, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (BOOL)isAccessibilityElement {
    NSNumber *v = objc_getAssociatedObject(self, @selector(isAccessibilityElement));
    return v ? v.boolValue : NO;
}
- (void)setAccessibilityElement:(BOOL)v { objc_setAssociatedObject(self, @selector(isAccessibilityElement), @(v), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (BOOL)isAccessibilityEnabled {
    NSNumber *v = objc_getAssociatedObject(self, @selector(isAccessibilityEnabled));
    return v ? v.boolValue : YES;
}
- (void)setAccessibilityEnabled:(BOOL)v { objc_setAssociatedObject(self, @selector(isAccessibilityEnabled), @(v), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (BOOL)isAccessibilityHidden {
    NSNumber *v = objc_getAssociatedObject(self, @selector(isAccessibilityHidden));
    return v ? v.boolValue : NO;
}
- (void)setAccessibilityHidden:(BOOL)v { objc_setAssociatedObject(self, @selector(isAccessibilityHidden), @(v), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (BOOL)isAccessibilitySelected {
    NSNumber *v = objc_getAssociatedObject(self, @selector(isAccessibilitySelected));
    return v ? v.boolValue : NO;
}
- (void)setAccessibilitySelected:(BOOL)v { objc_setAssociatedObject(self, @selector(isAccessibilitySelected), @(v), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (BOOL)isAccessibilityFocused {
    NSNumber *v = objc_getAssociatedObject(self, @selector(isAccessibilityFocused));
    return v ? v.boolValue : NO;
}
- (void)setAccessibilityFocused:(BOOL)v { objc_setAssociatedObject(self, @selector(isAccessibilityFocused), @(v), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (BOOL)isAccessibilityExpanded {
    NSNumber *v = objc_getAssociatedObject(self, @selector(isAccessibilityExpanded));
    return v ? v.boolValue : NO;
}
- (void)setAccessibilityExpanded:(BOOL)v { objc_setAssociatedObject(self, @selector(isAccessibilityExpanded), @(v), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (NSRect)accessibilityFrame { return NSZeroRect; }
- (BOOL)accessibilityPerformPress { return NO; }
- (BOOL)accessibilityPerformIncrement { return NO; }
- (BOOL)accessibilityPerformDecrement { return NO; }
- (id)accessibilityHitTest:(NSPoint)p { return self; }
- (id)accessibilityFocusedUIElement { return self; }
- (BOOL)isAccessibilityBridgeActive { return NO; }
@end

@implementation NSCell (BittenAccessibility)
- (NSString *)accessibilityLabel { return objc_getAssociatedObject(self, @selector(accessibilityLabel)); }
- (void)setAccessibilityLabel:(NSString *)v { objc_setAssociatedObject(self, @selector(accessibilityLabel), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSString *)accessibilityTitle { return objc_getAssociatedObject(self, @selector(accessibilityTitle)); }
- (void)setAccessibilityTitle:(NSString *)v { objc_setAssociatedObject(self, @selector(accessibilityTitle), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSString *)accessibilityHelp { return objc_getAssociatedObject(self, @selector(accessibilityHelp)); }
- (void)setAccessibilityHelp:(NSString *)v { objc_setAssociatedObject(self, @selector(accessibilityHelp), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (id)accessibilityValue { return objc_getAssociatedObject(self, @selector(accessibilityValue)); }
- (void)setAccessibilityValue:(id)v { objc_setAssociatedObject(self, @selector(accessibilityValue), v, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (NSAccessibilityRole)accessibilityRole { return objc_getAssociatedObject(self, @selector(accessibilityRole)); }
- (void)setAccessibilityRole:(NSAccessibilityRole)v { objc_setAssociatedObject(self, @selector(accessibilityRole), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSString *)accessibilitySubrole { return objc_getAssociatedObject(self, @selector(accessibilitySubrole)); }
- (void)setAccessibilitySubrole:(NSString *)v { objc_setAssociatedObject(self, @selector(accessibilitySubrole), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSString *)accessibilityRoleDescription { return objc_getAssociatedObject(self, @selector(accessibilityRoleDescription)); }
- (void)setAccessibilityRoleDescription:(NSString *)v { objc_setAssociatedObject(self, @selector(accessibilityRoleDescription), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSString *)accessibilityIdentifier { return objc_getAssociatedObject(self, @selector(accessibilityIdentifier)); }
- (void)setAccessibilityIdentifier:(NSString *)v { objc_setAssociatedObject(self, @selector(accessibilityIdentifier), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSString *)accessibilityPlaceholderValue { return objc_getAssociatedObject(self, @selector(accessibilityPlaceholderValue)); }
- (void)setAccessibilityPlaceholderValue:(NSString *)v { objc_setAssociatedObject(self, @selector(accessibilityPlaceholderValue), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSString *)accessibilityValueDescription { return objc_getAssociatedObject(self, @selector(accessibilityValueDescription)); }
- (void)setAccessibilityValueDescription:(NSString *)v { objc_setAssociatedObject(self, @selector(accessibilityValueDescription), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSArray *)accessibilityChildren { return objc_getAssociatedObject(self, @selector(accessibilityChildren)); }
- (void)setAccessibilityChildren:(NSArray *)v { objc_setAssociatedObject(self, @selector(accessibilityChildren), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSArray *)accessibilityCustomActions { return objc_getAssociatedObject(self, @selector(accessibilityCustomActions)); }
- (void)setAccessibilityCustomActions:(NSArray *)v { objc_setAssociatedObject(self, @selector(accessibilityCustomActions), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSArray *)accessibilitySelectedChildren { return objc_getAssociatedObject(self, @selector(accessibilitySelectedChildren)); }
- (void)setAccessibilitySelectedChildren:(NSArray *)v { objc_setAssociatedObject(self, @selector(accessibilitySelectedChildren), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (id)accessibilityParent { return objc_getAssociatedObject(self, @selector(accessibilityParent)); }
- (void)setAccessibilityParent:(id)v { objc_setAssociatedObject(self, @selector(accessibilityParent), v, OBJC_ASSOCIATION_ASSIGN); }
- (id)accessibilityMinValue { return objc_getAssociatedObject(self, @selector(accessibilityMinValue)); }
- (void)setAccessibilityMinValue:(id)v { objc_setAssociatedObject(self, @selector(accessibilityMinValue), v, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (id)accessibilityMaxValue { return objc_getAssociatedObject(self, @selector(accessibilityMaxValue)); }
- (void)setAccessibilityMaxValue:(id)v { objc_setAssociatedObject(self, @selector(accessibilityMaxValue), v, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (NSArray *)accessibilityRows { return objc_getAssociatedObject(self, @selector(accessibilityRows)); }
- (void)setAccessibilityRows:(NSArray *)v { objc_setAssociatedObject(self, @selector(accessibilityRows), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSArray *)accessibilitySelectedRows { return objc_getAssociatedObject(self, @selector(accessibilitySelectedRows)); }
- (void)setAccessibilitySelectedRows:(NSArray *)v { objc_setAssociatedObject(self, @selector(accessibilitySelectedRows), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSArray *)accessibilityVisibleRows { return objc_getAssociatedObject(self, @selector(accessibilityVisibleRows)); }
- (void)setAccessibilityVisibleRows:(NSArray *)v { objc_setAssociatedObject(self, @selector(accessibilityVisibleRows), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSString *)accessibilitySelectedText { return objc_getAssociatedObject(self, @selector(accessibilitySelectedText)); }
- (void)setAccessibilitySelectedText:(NSString *)v { objc_setAssociatedObject(self, @selector(accessibilitySelectedText), v, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSNumber *)accessibilityOrientation { return objc_getAssociatedObject(self, @selector(accessibilityOrientation)); }
- (void)setAccessibilityOrientation:(NSNumber *)v { objc_setAssociatedObject(self, @selector(accessibilityOrientation), v, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (NSNumber *)accessibilityIndex { return objc_getAssociatedObject(self, @selector(accessibilityIndex)); }
- (void)setAccessibilityIndex:(NSNumber *)v { objc_setAssociatedObject(self, @selector(accessibilityIndex), v, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (BOOL)isAccessibilityElement {
    NSNumber *v = objc_getAssociatedObject(self, @selector(isAccessibilityElement));
    return v ? v.boolValue : NO;
}
- (void)setAccessibilityElement:(BOOL)v { objc_setAssociatedObject(self, @selector(isAccessibilityElement), @(v), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (BOOL)isAccessibilityEnabled {
    NSNumber *v = objc_getAssociatedObject(self, @selector(isAccessibilityEnabled));
    return v ? v.boolValue : YES;
}
- (void)setAccessibilityEnabled:(BOOL)v { objc_setAssociatedObject(self, @selector(isAccessibilityEnabled), @(v), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (BOOL)isAccessibilityHidden {
    NSNumber *v = objc_getAssociatedObject(self, @selector(isAccessibilityHidden));
    return v ? v.boolValue : NO;
}
- (void)setAccessibilityHidden:(BOOL)v { objc_setAssociatedObject(self, @selector(isAccessibilityHidden), @(v), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (BOOL)isAccessibilitySelected {
    NSNumber *v = objc_getAssociatedObject(self, @selector(isAccessibilitySelected));
    return v ? v.boolValue : NO;
}
- (void)setAccessibilitySelected:(BOOL)v { objc_setAssociatedObject(self, @selector(isAccessibilitySelected), @(v), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (BOOL)isAccessibilityFocused {
    NSNumber *v = objc_getAssociatedObject(self, @selector(isAccessibilityFocused));
    return v ? v.boolValue : NO;
}
- (void)setAccessibilityFocused:(BOOL)v { objc_setAssociatedObject(self, @selector(isAccessibilityFocused), @(v), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (BOOL)isAccessibilityExpanded {
    NSNumber *v = objc_getAssociatedObject(self, @selector(isAccessibilityExpanded));
    return v ? v.boolValue : NO;
}
- (void)setAccessibilityExpanded:(BOOL)v { objc_setAssociatedObject(self, @selector(isAccessibilityExpanded), @(v), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (NSRect)accessibilityFrame { return NSZeroRect; }
- (BOOL)accessibilityPerformPress { return NO; }
- (BOOL)accessibilityPerformIncrement { return NO; }
- (BOOL)accessibilityPerformDecrement { return NO; }
- (id)accessibilityHitTest:(NSPoint)p { return self; }
- (id)accessibilityFocusedUIElement { return self; }
- (BOOL)isAccessibilityBridgeActive { return NO; }
@end

NSString *const NSAccessibilityUnknownSubrole = @"AXUnknown";
NSString *const NSAccessibilityUnknownRole = @"AXUnknown";
NSString *const NSAccessibilityWindowRole = @"AXWindow";
NSString *const NSAccessibilityDialogSubrole = @"AXDialog";
NSString *const NSAccessibilityFloatingWindowSubrole = @"AXFloatingWindow";
NSString *const NSAccessibilityLayoutChangedNotification = @"AXLayoutChanged";
NSString *const NSAccessibilityUIElementsKey = @"AXUIElements";
NSString *const NSAccessibilityFocusedUIElementChangedNotification = @"AXFocusedUIElementChanged";
NSString *const NSAccessibilityFocusedWindowChangedNotification = @"AXFocusedWindowChanged";
NSString *const NSAccessibilityMainWindowChangedNotification = @"AXMainWindowChanged";
NSString *const NSAccessibilityWindowCreatedNotification = @"AXWindowCreated";
NSString *const NSAccessibilityWindowMiniaturizedNotification = @"AXWindowMiniaturized";
NSString *const NSAccessibilityWindowDeminiaturizedNotification = @"AXWindowDeminiaturized";
NSString *const NSAccessibilityUIElementDestroyedNotification = @"AXUIElementDestroyed";
NSString *const NSAccessibilityApplicationActivatedNotification = @"AXApplicationActivated";
NSString *const NSAccessibilityApplicationDeactivatedNotification = @"AXApplicationDeactivated";
NSString *const NSAccessibilityApplicationHiddenNotification = @"AXApplicationHidden";
NSString *const NSAccessibilityApplicationShownNotification = @"AXApplicationShown";

/* ---- functions ---- */

void NSAccessibilityPostNotification(id element, NSAccessibilityNotificationName notification) {}
void NSAccessibilityPostNotificationWithUserInfo(id element, NSAccessibilityNotificationName notification,
                                                 NSDictionary *userInfo) {}
/* ---- custom accessibility actions ---- */

@implementation NSAccessibilityCustomAction {
    NSString *_name;
    BOOL (^_handler)(void);
    __weak id _target;
    SEL _selector;
}
- (instancetype)initWithName:(NSString *)name handler:(BOOL (^)(void))handler {
    self = [super init];
    _name = [name copy];
    _handler = [handler copy];
    return self;
}
- (instancetype)initWithName:(NSString *)name target:(id)target selector:(SEL)selector {
    self = [super init];
    _name = [name copy];
    _target = target;
    _selector = selector;
    return self;
}
- (NSString *)name { return _name; }
- (void)setName:(NSString *)n { _name = [n copy]; }
- (BOOL (^)(void))handler { return _handler; }
- (void)setHandler:(BOOL (^)(void))h { _handler = [h copy]; }
- (id)target { return _target; }
- (void)setTarget:(id)t { _target = t; }
- (SEL)selector { return _selector; }
- (void)setSelector:(SEL)s { _selector = s; }
@end

/* The nearest element at or above this one that is exposed, and the
 * exposed elements among a list, looking inside the ones that are not. */
static BOOL exposed(id e) {
    return ![e respondsToSelector:@selector(isAccessibilityElement)] || [e isAccessibilityElement];
}

id NSAccessibilityUnignoredAncestor(id element) {
    while (element && !exposed(element))
        element = [element respondsToSelector:@selector(accessibilityParent)] ? [element accessibilityParent] : nil;
    return element;
}

NSArray *NSAccessibilityUnignoredChildren(NSArray *children) {
    NSMutableArray *out = [NSMutableArray array];
    for (id e in children) {
        if (exposed(e)) [out addObject:e];
        else if ([e respondsToSelector:@selector(accessibilityChildren)])
            [out addObjectsFromArray:NSAccessibilityUnignoredChildren([e accessibilityChildren])];
    }
    return out;
}

NSArray *NSAccessibilityUnignoredChildrenForOnlyChild(id child) {
    return child ? NSAccessibilityUnignoredChildren(@[ child ]) : @[];
}

id NSAccessibilityUnignoredDescendant(id element) {
    while (element && !exposed(element)) {
        NSArray *c = [element respondsToSelector:@selector(accessibilityChildren)] ? [element accessibilityChildren] : nil;
        if (c.count != 1) return nil;
        element = c[0];
    }
    return element;
}

NSString *NSAccessibilityRoleDescription(NSString *role, NSString *subrole) {
    NSString *r = subrole.length ? subrole : role;
    if ([r hasPrefix:@"AX"]) r = [r substringFromIndex:2];
    NSMutableString *out = [NSMutableString string];
    for (NSUInteger i = 0; i < r.length; i++) {
        unichar c = [r characterAtIndex:i];
        if (c >= 'A' && c <= 'Z') {
            if (i) [out appendString:@" "];
            c = (unichar)(c + 32);
        }
        [out appendFormat:@"%C", c];
    }
    return out;
}

void NSAccessibilityRaiseBadArgumentException(id element, NSString *attribute, id value) {
    [NSException raise:NSAccessibilityException format:@"Bad argument for the attribute %@ of %@: %@", attribute, element, value];
}

NSString *NSAccessibilityActionDescription(NSString *action) { return NSAccessibilityRoleDescription(action, nil); }

@implementation NSApplication (BittenAccessibility)
- (id)accessibilityApplicationFocusedUIElement { return self.keyWindow.firstResponder; }
@end

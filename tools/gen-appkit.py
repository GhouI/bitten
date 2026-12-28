#!/usr/bin/env python3
"""Generate the AppKit skeleton: every class AppKit exports, in its place in
the class hierarchy, and every exported constant, with the values the public
documentation gives.

  gen-appkit.py header > sdk/include/AppKit/AppKitClasses.h
  gen-appkit.py source > build/.../AppKitClasses.m

The classes' behaviour is written by hand in frameworks/AppKit/*.m (as
categories or full @implementations listed in HANDWRITTEN below); this
table only guarantees that every class and symbol programs link against
exists, so that loading and subclassing work."""
import sys

# class, superclass. Order: superclasses first.
CLASSES = [
    ("NSResponder", "NSObject"),
    ("NSView", "NSResponder"),
    ("NSControl", "NSView"),
    ("NSButton", "NSControl"),
    ("NSPopUpButton", "NSButton"),
    ("NSTextField", "NSControl"),
    ("NSSecureTextField", "NSTextField"),
    ("NSSearchField", "NSTextField"),
    ("NSTokenField", "NSTextField"),
    ("NSTableHeaderView", "NSView"),
    ("NSImageView", "NSControl"),
    ("NSColorWell", "NSControl"),
    ("NSSegmentedControl", "NSControl"),
    ("NSSlider", "NSControl"),
    ("NSStepper", "NSControl"),
    ("NSSwitch", "NSControl"),
    ("NSScroller", "NSControl"),
    ("NSTableView", "NSControl"),
    ("NSOutlineView", "NSTableView"),
    ("NSTableCellView", "NSView"),
    ("NSTableColumn", "NSObject"),
    ("NSTabView", "NSView"),
    ("NSTabViewItem", "NSObject"),
    ("NSBox", "NSView"),
    ("NSGridView", "NSView"),
    ("NSText", "NSView"),
    ("NSTextView", "NSText"),
    ("NSClipView", "NSView"),
    ("NSScrollView", "NSView"),
    ("NSVisualEffectView", "NSView"),
    ("NSProgressIndicator", "NSView"),
    ("NSWindow", "NSResponder"),
    ("NSPanel", "NSWindow"),
    ("NSSavePanel", "NSPanel"),
    ("NSOpenPanel", "NSSavePanel"),
    ("NSWindowController", "NSResponder"),
    ("NSViewController", "NSResponder"),
    ("NSSplitViewController", "NSViewController"),
    ("NSTabViewController", "NSViewController"),
    ("NSTitlebarAccessoryViewController", "NSViewController"),
    ("NSStoryboard", "NSObject"),
    ("NSNib", "NSObject"),
    ("NSController", "NSObject"),
    ("NSObjectController", "NSController"),
    ("NSUserDefaultsController", "NSController"),
    ("NSApplication", "NSResponder"),
    ("NSPopover", "NSResponder"),
    ("NSCell", "NSObject"),
    ("NSActionCell", "NSCell"),
    ("NSButtonCell", "NSActionCell"),
    ("NSPopUpButtonCell", "NSButtonCell"),
    ("NSTextFieldCell", "NSActionCell"),
    ("NSImageCell", "NSCell"),
    ("NSSearchFieldCell", "NSTextFieldCell"),
    ("NSSecureTextFieldCell", "NSTextFieldCell"),
    ("NSTokenFieldCell", "NSTextFieldCell"),
    ("NSTableHeaderCell", "NSTextFieldCell"),
    ("NSStepperCell", "NSActionCell"),
    ("NSSliderCell", "NSActionCell"),
    ("NSSegmentedCell", "NSActionCell"),
    ("NSTextTab", "NSObject"),
    ("NSMenu", "NSObject"),
    ("NSMenuItem", "NSObject"),
    ("NSColor", "NSObject"),
    ("NSColorSpace", "NSObject"),
    ("NSFont", "NSObject"),
    ("NSFontManager", "NSObject"),
    ("NSImage", "NSObject"),
    ("NSImageRep", "NSObject"),
    ("NSBitmapImageRep", "NSImageRep"),
    ("NSImageSymbolConfiguration", "NSObject"),
    ("NSParagraphStyle", "NSObject"),
    ("NSMutableParagraphStyle", "NSParagraphStyle"),
    ("NSShadow", "NSObject"),
    ("NSGradient", "NSObject"),
    ("NSBezierPath", "NSObject"),
    ("NSGraphicsContext", "NSObject"),
    ("NSAppearance", "NSObject"),
    ("NSAnimationContext", "NSObject"),
    ("NSEvent", "NSObject"),
    ("NSCursor", "NSObject"),
    ("NSTrackingArea", "NSObject"),
    ("NSScreen", "NSObject"),
    ("NSWorkspace", "NSObject"),
    ("NSRunningApplication", "NSObject"),
    ("NSWorkspaceOpenConfiguration", "NSObject"),
    ("NSAlert", "NSObject"),
    ("NSSound", "NSObject"),
    ("NSStatusBar", "NSObject"),
    ("NSPasteboard", "NSObject"),
    ("NSPasteboardItem", "NSObject"),
    ("NSDraggingItem", "NSObject"),
    ("NSToolbar", "NSObject"),
    ("NSToolbarItem", "NSObject"),
    ("NSToolbarItemGroup", "NSToolbarItem"),
    ("NSMenuToolbarItem", "NSToolbarItem"),
    ("NSSplitViewItem", "NSObject"),
    ("NSGestureRecognizer", "NSObject"),
    ("NSClickGestureRecognizer", "NSGestureRecognizer"),
    ("NSPressGestureRecognizer", "NSGestureRecognizer"),
    ("NSTouchBar", "NSObject"),
    ("NSTouchBarItem", "NSObject"),
    ("NSCustomTouchBarItem", "NSTouchBarItem"),
    ("NSGroupTouchBarItem", "NSTouchBarItem"),
    ("NSPopoverTouchBarItem", "NSTouchBarItem"),
    ("NSTextAttachment", "NSObject"),
    ("NSTextContainer", "NSObject"),
    ("NSLayoutManager", "NSObject"),
    ("NSTextContentManager", "NSObject"),
    ("NSTextContentStorage", "NSTextContentManager"),
    ("NSTextLayoutManager", "NSObject"),
    ("NSTextRange", "NSObject"),
    ("NSTextInputContext", "NSObject"),
    ("NSAccessibilityCustomAction", "NSObject"),
    ("NSHapticFeedbackManager", "NSObject"),
]

# Classes whose @interface and @implementation are hand-written
# (sdk/include/AppKit/*.h, frameworks/AppKit/*.m) because they carry state.
HANDWRITTEN = {"NSImageCell", "NSNib", "NSResponder", "NSView", "NSWindow", "NSApplication", "NSEvent",
               "NSColor", "NSFont", "NSScreen", "NSGraphicsContext", "NSMenu",
               "NSMenuItem", "NSControl", "NSAppearance", "NSBezierPath", "NSWorkspace", "NSRunningApplication", "NSWorkspaceOpenConfiguration",
               "NSViewController", "NSWindowController", "NSImage", "NSImageRep", "NSBitmapImageRep",
               "NSImageSymbolConfiguration", "NSPasteboard", "NSPasteboardItem", "NSColorSpace", "NSVisualEffectView", "NSAnimationContext", "NSShadow", "NSTrackingArea", "NSScroller", "NSClipView", "NSScrollView", "NSTextField", "NSImageView", "NSButton", "NSPopUpButton", "NSProgressIndicator", "NSSegmentedControl", "NSCursor", "NSParagraphStyle", "NSMutableParagraphStyle", "NSGradient", "NSSound", "NSHapticFeedbackManager", "NSAccessibilityCustomAction", "NSGestureRecognizer", "NSClickGestureRecognizer", "NSPressGestureRecognizer", "NSToolbar", "NSToolbarItem", "NSToolbarItemGroup", "NSMenuToolbarItem", "NSTitlebarAccessoryViewController", "NSPopover", "NSAlert", "NSStatusBar", "NSSplitViewController", "NSSplitViewItem", "NSText", "NSTextView", "NSTextAttachment", "NSTextContainer", "NSLayoutManager", "NSTextRange", "NSTextInputContext", "NSFontManager", "NSDraggingItem", "NSPanel", "NSSavePanel", "NSOpenPanel", "NSCell", "NSActionCell", "NSButtonCell", "NSPopUpButtonCell", "NSTextFieldCell", "NSStepperCell", "NSColorWell", "NSTouchBar", "NSTouchBarItem", "NSCustomTouchBarItem", "NSGroupTouchBarItem", "NSPopoverTouchBarItem"}

NOTIFICATIONS = """
NSAccessibilityCreatedNotification NSAccessibilityDrawerCreatedNotification
NSAccessibilityHelpTagCreatedNotification NSAccessibilityMovedNotification NSAccessibilityResizedNotification
NSAccessibilityRowCollapsedNotification NSAccessibilityRowCountChangedNotification
NSAccessibilityRowExpandedNotification NSAccessibilitySelectedCellsChangedNotification
NSAccessibilitySelectedChildrenChangedNotification NSAccessibilitySelectedChildrenMovedNotification
NSAccessibilitySelectedColumnsChangedNotification NSAccessibilitySelectedRowsChangedNotification
NSAccessibilitySheetCreatedNotification NSAccessibilityUnitsChangedNotification
NSAccessibilityWindowMovedNotification NSAccessibilityWindowResizedNotification
NSScreenColorSpaceDidChangeNotification NSWindowWillMoveNotification
NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification NSWorkspaceSessionDidResignActiveNotification
NSWorkspaceWillPowerOffNotification
NSTextDidChangeNotification NSTextDidBeginEditingNotification NSTextDidEndEditingNotification
NSToolbarWillAddItemNotification NSToolbarDidRemoveItemNotification NSPopoverWillShowNotification
NSPopoverDidCloseNotification
NSApplicationDidBecomeActiveNotification NSApplicationDidChangeScreenParametersNotification
NSApplicationDidHideNotification NSApplicationDidResignActiveNotification NSApplicationWillHideNotification
NSApplicationWillUnhideNotification
NSApplicationDidUnhideNotification NSApplicationWillBecomeActiveNotification
NSApplicationWillResignActiveNotification NSApplicationWillTerminateNotification
NSApplicationDidFinishLaunchingNotification NSApplicationWillFinishLaunchingNotification
NSWindowDidBecomeKeyNotification NSWindowDidBecomeMainNotification
NSWindowDidChangeOcclusionStateNotification NSWindowDidChangeScreenNotification
NSWindowDidDeminiaturizeNotification NSWindowDidEndLiveResizeNotification
NSWindowDidEndSheetNotification NSWindowDidEnterFullScreenNotification
NSWindowDidExitFullScreenNotification NSWindowDidMiniaturizeNotification NSWindowWillMiniaturizeNotification
NSWindowDidMoveNotification NSWindowDidResignKeyNotification NSWindowDidResignMainNotification
NSWindowDidResizeNotification NSWindowDidUpdateNotification NSWindowWillBeginSheetNotification
NSWindowWillCloseNotification NSWindowWillEnterFullScreenNotification
NSWindowWillExitFullScreenNotification NSWindowWillStartLiveResizeNotification
NSViewFrameDidChangeNotification NSViewBoundsDidChangeNotification
NSWorkspaceSessionDidBecomeActiveNotification NSWorkspaceScreensDidWakeNotification
NSWorkspaceScreensDidSleepNotification NSWorkspaceWillSleepNotification
NSWorkspaceDidMountNotification NSWorkspaceWillUnmountNotification
NSWorkspaceDidWakeNotification NSWorkspaceDidUnhideApplicationNotification
NSWorkspaceDidTerminateApplicationNotification NSWorkspaceDidLaunchApplicationNotification
NSWorkspaceDidHideApplicationNotification NSWorkspaceDidActivateApplicationNotification
NSWorkspaceActiveSpaceDidChangeNotification
NSTextViewDidChangeSelectionNotification NSTextInputContextKeyboardSelectionDidChangeNotification
NSSystemColorsDidChangeNotification NSScrollViewWillStartLiveScrollNotification
NSScrollViewDidLiveScrollNotification NSScrollViewDidEndLiveScrollNotification
NSPreferredScrollerStyleDidChangeNotification NSPopoverWillCloseNotification
NSPopoverDidShowNotification NSMenuWillSendActionNotification NSMenuDidRemoveItemNotification
NSMenuDidEndTrackingNotification NSMenuDidChangeItemNotification NSMenuDidBeginTrackingNotification
NSMenuDidAddItemNotification NSFontSetChangedNotification
NSAccessibilityValueChangedNotification NSAccessibilityTitleChangedNotification
NSAccessibilitySelectedTextChangedNotification NSAccessibilityAnnouncementRequestedNotification
NSColorPanelColorDidChangeNotification NSWindowDidChangeBackingPropertiesNotification
NSControlTintDidChangeNotification NSTableViewSelectionDidChangeNotification NSWorkspaceDidUnmountNotification
""".split()

# String constants whose value is their own name (Apple's convention for
# keys and identifiers); some documented values differ and are listed in
# STRING_VALUES.
ATTRIBUTED_STRING_KEYS = """
NSParagraphStyleAttributeName NSForegroundColorAttributeName NSFontAttributeName
NSUnderlineStyleAttributeName NSBaselineOffsetAttributeName NSBackgroundColorAttributeName
NSShadowAttributeName NSObliquenessAttributeName NSStrikethroughStyleAttributeName NSUnderlineColorAttributeName
""".split()

STRINGS = """
NSWorkspaceApplicationKey NSValueTransformerBindingOption NSValueTransformerNameBindingOption
NSContinuouslyUpdatesValueBindingOption NSNullPlaceholderBindingOption
NSAllowsEditingMultipleValuesSelectionBindingOption NSConditionallySetsEnabledBindingOption
NSRaisesForNotApplicableKeysBindingOption NSValidatesImmediatelyBindingOption
NSValueBinding NSTitleBinding
NSMaxValueBinding NSHiddenBinding
NSToolbarSidebarTrackingSeparatorItemIdentifier NSToolbarFlexibleSpaceItemIdentifier
NSToolbarSpaceItemIdentifier NSToolbarToggleSidebarItemIdentifier NSToolbarShowColorsItemIdentifier
NSToolbarShowFontsItemIdentifier NSToolbarPrintItemIdentifier NSToolbarCloudSharingItemIdentifier
NSToolbarInspectorTrackingSeparatorItemIdentifier NSToolbarToggleInspectorItemIdentifier
NSPasteboardURLReadingFileURLsOnlyKey NSFilenamesPboardType NSStringPboardType
NSImageHintInterpolation NSImageHintCTM NSImageNameApplicationIcon NSImageNameInfo NSImageNameTouchBarIconViewTemplate
NSFontTextStyleTitle3 NSFontTextStyleTitle2 NSFontTextStyleSubheadline NSFontTextStyleFootnote
NSFontTextStyleCaption1 NSFontTextStyleBody NSFontTextStyleHeadline NSFontTextStyleTitle1
NSFontTextStyleLargeTitle NSFontTextStyleCallout NSFontTextStyleCaption2
NSFontCascadeListAttribute
NSEventTrackingRunLoopMode NSDeviceRGBColorSpace
NSAppearanceNameDarkAqua NSAppearanceNameAqua
NSAccessibilityTextAreaRole NSAccessibilityStaticTextRole NSAccessibilitySplitterRole
NSAccessibilitySplitGroupRole NSAccessibilityRowRole NSAccessibilityRadioButtonRole
NSAccessibilityListRole NSAccessibilityImageRole NSAccessibilityHandleRole NSAccessibilityGroupRole
NSAccessibilityButtonRole NSAccessibilityAnnouncementKey NSAccessibilityPriorityKey
NSAccessibilityApplicationRole NSAccessibilitySheetRole NSAccessibilityTabGroupRole
NSAccessibilityStandardWindowSubrole NSAccessibilitySystemDialogSubrole
NSAccessibilityCloseButtonSubrole NSAccessibilityFullScreenButtonSubrole
NSAccessibilityRoleAttribute NSAccessibilitySubroleAttribute NSAccessibilityParentAttribute
NSAccessibilityChildrenAttribute NSAccessibilityPositionAttribute NSAccessibilitySizeAttribute
NSAccessibilityOrientationAttribute NSAccessibilityMinimizedAttribute NSAccessibilityMainAttribute
NSAccessibilityHiddenAttribute NSAccessibilityFocusedWindowAttribute
NSAccessibilityCloseButtonAttribute NSAccessibilityFullScreenButtonAttribute
NSAccessibilityCellRole NSAccessibilityCheckBoxRole NSAccessibilityColorWellRole NSAccessibilityColumnRole
NSAccessibilityComboBoxRole NSAccessibilityGrowAreaRole NSAccessibilityIncrementorRole NSAccessibilityLinkRole
NSAccessibilityMenuBarRole NSAccessibilityMenuButtonRole NSAccessibilityMenuItemRole NSAccessibilityMenuRole
NSAccessibilityOutlineRole NSAccessibilityPopUpButtonRole NSAccessibilityProgressIndicatorRole
NSAccessibilityScrollBarRole NSAccessibilitySliderRole NSAccessibilityTableRole NSAccessibilityTextFieldRole
NSAccessibilityToolbarRole NSAccessibilityValueIndicatorRole NSAccessibilitySearchFieldSubrole
NSAccessibilitySecureTextFieldSubrole NSAccessibilitySwitchSubrole NSAccessibilityTabButtonSubrole
NSAccessibilityDecrementAction NSAccessibilityIncrementAction NSAccessibilityPressAction
NSAccessibilityRaiseAction NSAccessibilityShowMenuAction NSAccessibilityFocusedAttribute
NSAccessibilityValueAttribute NSAccessibilityTitleAttribute NSAccessibilityDescriptionAttribute
NSAccessibilityMinimizeButtonAttribute NSAccessibilityZoomButtonAttribute
NSAccessibilitySelectedTextRangeAttribute NSAccessibilityAttributedStringForRangeParameterizedAttribute
NSAccessibilityBoundsForRangeParameterizedAttribute NSAccessibilityLineForIndexParameterizedAttribute
NSAccessibilityRangeForLineParameterizedAttribute NSAccessibilityRangeForPositionParameterizedAttribute
NSAccessibilityStringForRangeParameterizedAttribute NSAccessibilityStyleRangeForIndexParameterizedAttribute
NSFileContentsPboardType NSHTMLTextDocumentType NSImageHintUserInterfaceLayoutDirection NSImageNameComputer
NSCharacterEncodingDocumentOption NSWorkspaceRecycleOperation
NSAccessibilityAscendingSortDirectionValue NSAccessibilityBackgroundColorTextAttribute
NSAccessibilityCancelAction NSAccessibilityCellForColumnAndRowParameterizedAttribute
NSAccessibilityChildrenInNavigationOrderAttribute NSAccessibilityColumnCountAttribute
NSAccessibilityColumnHeaderUIElementsAttribute NSAccessibilityColumnIndexRangeAttribute
NSAccessibilityColumnsAttribute NSAccessibilityConfirmAction NSAccessibilityContentListSubrole
NSAccessibilityContentsAttribute NSAccessibilityDefinitionListSubrole
NSAccessibilityDescendingSortDirectionValue NSAccessibilityDisclosedByRowAttribute
NSAccessibilityDisclosedRowsAttribute NSAccessibilityDisclosingAttribute
NSAccessibilityDisclosureLevelAttribute NSAccessibilityDisclosureTriangleRole NSAccessibilityEnabledAttribute
NSAccessibilityExpandedAttribute NSAccessibilityFontSizeKey NSAccessibilityFontTextAttribute
NSAccessibilityForegroundColorTextAttribute NSAccessibilityGridRole NSAccessibilityHeaderAttribute
NSAccessibilityHelpAttribute NSAccessibilityHelpTagRole NSAccessibilityHorizontalOrientationValue
NSAccessibilityHorizontalScrollBarAttribute NSAccessibilityIndexAttribute
NSAccessibilityInsertionPointLineNumberAttribute NSAccessibilityLevelIndicatorRole
NSAccessibilityLinkedUIElementsAttribute NSAccessibilityMarkedMisspelledTextAttribute
NSAccessibilityMaxValueAttribute NSAccessibilityMinValueAttribute NSAccessibilityNumberOfCharactersAttribute
NSAccessibilityOutlineRowSubrole NSAccessibilityPlaceholderValueAttribute
NSAccessibilityRTFForRangeParameterizedAttribute NSAccessibilityRadioGroupRole
NSAccessibilityRangeForIndexParameterizedAttribute NSAccessibilityRequiredAttribute
NSAccessibilityRoleDescriptionAttribute NSAccessibilityRowCountAttribute
NSAccessibilityRowHeaderUIElementsAttribute NSAccessibilityRowIndexRangeAttribute NSAccessibilityRowsAttribute
NSAccessibilityScrollAreaRole NSAccessibilitySearchCurrentElementKey NSAccessibilitySearchDirectionKey
NSAccessibilitySearchDirectionNext NSAccessibilitySearchDirectionPrevious NSAccessibilitySearchIdentifiersKey
NSAccessibilitySearchResultsLimitKey NSAccessibilitySearchTextKey NSAccessibilitySelectedAttribute
NSAccessibilitySelectedChildrenAttribute NSAccessibilitySelectedRowsAttribute
NSAccessibilitySelectedTextAttribute NSAccessibilitySortDirectionAttribute NSAccessibilitySplittersAttribute
NSAccessibilityStrikethroughTextAttribute NSAccessibilityTabsAttribute NSAccessibilityTitleUIElementAttribute
NSAccessibilityToolbarButtonAttribute NSAccessibilityTopLevelUIElementAttribute NSAccessibilityURLAttribute
NSAccessibilityUnderlineTextAttribute NSAccessibilityUnknownSortDirectionValue
NSAccessibilityValueDescriptionAttribute NSAccessibilityVerticalOrientationValue
NSAccessibilityVerticalScrollBarAttribute NSAccessibilityVisibleCellsAttribute
NSAccessibilityVisibleCharacterRangeAttribute NSAccessibilityVisibleChildrenAttribute
NSAccessibilityVisibleColumnsAttribute NSAccessibilityVisibleRowsAttribute NSAccessibilityWindowAttribute
NSFontNameAttribute NSFontSymbolicTrait NSFontTraitsAttribute NSImageCompressionFactor
NSMarkedClauseSegmentAttributeName NSPrintAllPages NSPrintFirstPage NSPrintLastPage
NSTextInputReplacementRangeAttributeName NSTouchBarItemIdentifierCandidateList
NSTouchBarItemIdentifierCharacterPicker NSWritingDirectionAttributeName
""".split()

# Documented values that are not simply the constant's name.
STRING_VALUES = {
    "NSAppearanceNameAqua": "NSAppearanceNameAqua",
    "NSAppearanceNameDarkAqua": "NSAppearanceNameDarkAqua",
    "NSValueBinding": "value",
    "NSTitleBinding": "title",
    "NSHiddenBinding": "hidden",
    "NSMaxValueBinding": "maxValue",
    "NSValueTransformerBindingOption": "NSValueTransformer",
    "NSValueTransformerNameBindingOption": "NSValueTransformerName",
    "NSContinuouslyUpdatesValueBindingOption": "NSContinuouslyUpdatesValue",
    "NSNullPlaceholderBindingOption": "NSNullPlaceholder",
    "NSAllowsEditingMultipleValuesSelectionBindingOption": "NSAllowsEditingMultipleValuesSelection",
    "NSConditionallySetsEnabledBindingOption": "NSConditionallySetsEnabled",
    "NSRaisesForNotApplicableKeysBindingOption": "NSRaisesForNotApplicableKeys",
    "NSValidatesImmediatelyBindingOption": "NSValidatesImmediately",
    "NSImageNameApplicationIcon": "NSApplicationIcon",
    "NSImageNameInfo": "NSInfo",
    "NSImageNameTouchBarIconViewTemplate": "NSTouchBarIconViewTemplate",
    "NSFilenamesPboardType": "NSFilenamesPboardType",
    "NSStringPboardType": "NSStringPboardType",
    "NSFontAttributeName": "NSFont",
    "NSForegroundColorAttributeName": "NSColor",
    "NSBackgroundColorAttributeName": "NSBackgroundColor",
    "NSParagraphStyleAttributeName": "NSParagraphStyle",
    "NSUnderlineStyleAttributeName": "NSUnderline",
    "NSBaselineOffsetAttributeName": "NSBaselineOffset",
    "NSShadowAttributeName": "NSShadow",
    "NSAccessibilityButtonRole": "AXButton",
    "NSAccessibilityGroupRole": "AXGroup",
    "NSAccessibilityImageRole": "AXImage",
    "NSAccessibilityListRole": "AXList",
    "NSAccessibilityRowRole": "AXRow",
    "NSAccessibilityRadioButtonRole": "AXRadioButton",
    "NSAccessibilitySplitGroupRole": "AXSplitGroup",
    "NSAccessibilitySplitterRole": "AXSplitter",
    "NSAccessibilityStaticTextRole": "AXStaticText",
    "NSAccessibilityTextAreaRole": "AXTextArea",
    "NSAccessibilityHandleRole": "AXHandle",
    "NSAccessibilityApplicationRole": "AXApplication",
    "NSAccessibilitySheetRole": "AXSheet",
    "NSAccessibilityTabGroupRole": "AXTabGroup",
    "NSAccessibilityStandardWindowSubrole": "AXStandardWindow",
    "NSAccessibilitySystemDialogSubrole": "AXSystemDialog",
    "NSAccessibilityCloseButtonSubrole": "AXCloseButton",
    "NSAccessibilityFullScreenButtonSubrole": "AXFullScreenButton",
    "NSAccessibilityRoleAttribute": "AXRole",
    "NSAccessibilitySubroleAttribute": "AXSubrole",
    "NSAccessibilityParentAttribute": "AXParent",
    "NSAccessibilityChildrenAttribute": "AXChildren",
    "NSAccessibilityPositionAttribute": "AXPosition",
    "NSAccessibilitySizeAttribute": "AXSize",
    "NSAccessibilityOrientationAttribute": "AXOrientation",
    "NSAccessibilityMinimizedAttribute": "AXMinimized",
    "NSAccessibilityMainAttribute": "AXMain",
    "NSAccessibilityHiddenAttribute": "AXHidden",
    "NSAccessibilityFocusedWindowAttribute": "AXFocusedWindow",
    "NSAccessibilityCloseButtonAttribute": "AXCloseButton",
    "NSAccessibilityFullScreenButtonAttribute": "AXFullScreenButton",
    "NSAccessibilityCellRole": "AXCell",
    "NSAccessibilityCheckBoxRole": "AXCheckBox",
    "NSAccessibilityColorWellRole": "AXColorWell",
    "NSAccessibilityColumnRole": "AXColumn",
    "NSAccessibilityComboBoxRole": "AXComboBox",
    "NSAccessibilityGrowAreaRole": "AXGrowArea",
    "NSAccessibilityIncrementorRole": "AXIncrementor",
    "NSAccessibilityLinkRole": "AXLink",
    "NSAccessibilityMenuBarRole": "AXMenuBar",
    "NSAccessibilityMenuButtonRole": "AXMenuButton",
    "NSAccessibilityMenuItemRole": "AXMenuItem",
    "NSAccessibilityMenuRole": "AXMenu",
    "NSAccessibilityOutlineRole": "AXOutline",
    "NSAccessibilityPopUpButtonRole": "AXPopUpButton",
    "NSAccessibilityProgressIndicatorRole": "AXProgressIndicator",
    "NSAccessibilityScrollBarRole": "AXScrollBar",
    "NSAccessibilitySliderRole": "AXSlider",
    "NSAccessibilityTableRole": "AXTable",
    "NSAccessibilityTextFieldRole": "AXTextField",
    "NSAccessibilityToolbarRole": "AXToolbar",
    "NSAccessibilityValueIndicatorRole": "AXValueIndicator",
    "NSAccessibilitySearchFieldSubrole": "AXSearchField",
    "NSAccessibilitySecureTextFieldSubrole": "AXSecureTextField",
    "NSAccessibilitySwitchSubrole": "AXSwitch",
    "NSAccessibilityTabButtonSubrole": "AXTabButton",
    "NSAccessibilityDecrementAction": "AXDecrement",
    "NSAccessibilityIncrementAction": "AXIncrement",
    "NSAccessibilityPressAction": "AXPress",
    "NSAccessibilityRaiseAction": "AXRaise",
    "NSAccessibilityShowMenuAction": "AXShowMenu",
    "NSAccessibilityFocusedAttribute": "AXFocused",
    "NSAccessibilityValueAttribute": "AXValue",
    "NSAccessibilityTitleAttribute": "AXTitle",
    "NSAccessibilityDescriptionAttribute": "AXDescription",
    "NSAccessibilityMinimizeButtonAttribute": "AXMinimizeButton",
    "NSAccessibilityZoomButtonAttribute": "AXZoomButton",
    "NSAccessibilitySelectedTextRangeAttribute": "AXSelectedTextRange",
    "NSAccessibilityAttributedStringForRangeParameterizedAttribute": "AXAttributedStringForRange",
    "NSAccessibilityBoundsForRangeParameterizedAttribute": "AXBoundsForRange",
    "NSAccessibilityLineForIndexParameterizedAttribute": "AXLineForIndex",
    "NSAccessibilityRangeForLineParameterizedAttribute": "AXRangeForLine",
    "NSAccessibilityRangeForPositionParameterizedAttribute": "AXRangeForPosition",
    "NSAccessibilityStringForRangeParameterizedAttribute": "AXStringForRange",
    "NSAccessibilityStyleRangeForIndexParameterizedAttribute": "AXStyleRangeForIndex",
    "NSFileContentsPboardType": "NXFileContentsPboardType",
    "NSHTMLTextDocumentType": "NSHTML",
    "NSImageNameComputer": "NSComputer",
    "NSCharacterEncodingDocumentOption": "CharacterEncoding",
    "NSWorkspaceRecycleOperation": "recycle",
    "NSObliquenessAttributeName": "NSObliqueness",
    "NSStrikethroughStyleAttributeName": "NSStrikethrough",
    "NSUnderlineColorAttributeName": "NSUnderlineColor",
    "NSAccessibilityAscendingSortDirectionValue": "AXAscendingSortDirection",
    "NSAccessibilityBackgroundColorTextAttribute": "AXBackgroundColor",
    "NSAccessibilityCancelAction": "AXCancel",
    "NSAccessibilityCellForColumnAndRowParameterizedAttribute": "AXCellForColumnAndRow",
    "NSAccessibilityChildrenInNavigationOrderAttribute": "AXChildrenInNavigationOrder",
    "NSAccessibilityColumnCountAttribute": "AXColumnCount",
    "NSAccessibilityColumnHeaderUIElementsAttribute": "AXColumnHeaderUIElements",
    "NSAccessibilityColumnIndexRangeAttribute": "AXColumnIndexRange",
    "NSAccessibilityColumnsAttribute": "AXColumns",
    "NSAccessibilityConfirmAction": "AXConfirm",
    "NSAccessibilityContentListSubrole": "AXContentList",
    "NSAccessibilityContentsAttribute": "AXContents",
    "NSAccessibilityCreatedNotification": "AXCreated",
    "NSAccessibilityDefinitionListSubrole": "AXDefinitionList",
    "NSAccessibilityDescendingSortDirectionValue": "AXDescendingSortDirection",
    "NSAccessibilityDisclosedByRowAttribute": "AXDisclosedByRow",
    "NSAccessibilityDisclosedRowsAttribute": "AXDisclosedRows",
    "NSAccessibilityDisclosingAttribute": "AXDisclosing",
    "NSAccessibilityDisclosureLevelAttribute": "AXDisclosureLevel",
    "NSAccessibilityDisclosureTriangleRole": "AXDisclosureTriangle",
    "NSAccessibilityDrawerCreatedNotification": "AXDrawerCreated",
    "NSAccessibilityEnabledAttribute": "AXEnabled",
    "NSAccessibilityExpandedAttribute": "AXExpanded",
    "NSAccessibilityFontSizeKey": "AXFontSize",
    "NSAccessibilityFontTextAttribute": "AXFont",
    "NSAccessibilityForegroundColorTextAttribute": "AXForegroundColor",
    "NSAccessibilityGridRole": "AXGrid",
    "NSAccessibilityHeaderAttribute": "AXHeader",
    "NSAccessibilityHelpAttribute": "AXHelp",
    "NSAccessibilityHelpTagCreatedNotification": "AXHelpTagCreated",
    "NSAccessibilityHelpTagRole": "AXHelpTag",
    "NSAccessibilityHorizontalOrientationValue": "AXHorizontalOrientation",
    "NSAccessibilityHorizontalScrollBarAttribute": "AXHorizontalScrollBar",
    "NSAccessibilityIndexAttribute": "AXIndex",
    "NSAccessibilityInsertionPointLineNumberAttribute": "AXInsertionPointLineNumber",
    "NSAccessibilityLevelIndicatorRole": "AXLevelIndicator",
    "NSAccessibilityLinkedUIElementsAttribute": "AXLinkedUIElements",
    "NSAccessibilityMarkedMisspelledTextAttribute": "AXMarkedMisspelled",
    "NSAccessibilityMaxValueAttribute": "AXMaxValue",
    "NSAccessibilityMinValueAttribute": "AXMinValue",
    "NSAccessibilityMovedNotification": "AXMoved",
    "NSAccessibilityNumberOfCharactersAttribute": "AXNumberOfCharacters",
    "NSAccessibilityOutlineRowSubrole": "AXOutlineRow",
    "NSAccessibilityPlaceholderValueAttribute": "AXPlaceholderValue",
    "NSAccessibilityRTFForRangeParameterizedAttribute": "AXRTFForRange",
    "NSAccessibilityRadioGroupRole": "AXRadioGroup",
    "NSAccessibilityRangeForIndexParameterizedAttribute": "AXRangeForIndex",
    "NSAccessibilityRequiredAttribute": "AXRequired",
    "NSAccessibilityResizedNotification": "AXResized",
    "NSAccessibilityRoleDescriptionAttribute": "AXRoleDescription",
    "NSAccessibilityRowCollapsedNotification": "AXRowCollapsed",
    "NSAccessibilityRowCountAttribute": "AXRowCount",
    "NSAccessibilityRowCountChangedNotification": "AXRowCountChanged",
    "NSAccessibilityRowExpandedNotification": "AXRowExpanded",
    "NSAccessibilityRowHeaderUIElementsAttribute": "AXRowHeaderUIElements",
    "NSAccessibilityRowIndexRangeAttribute": "AXRowIndexRange",
    "NSAccessibilityRowsAttribute": "AXRows",
    "NSAccessibilityScrollAreaRole": "AXScrollArea",
    "NSAccessibilitySearchCurrentElementKey": "AXSearchCurrentElement",
    "NSAccessibilitySearchDirectionKey": "AXSearchDirection",
    "NSAccessibilitySearchDirectionNext": "AXSearchDirectionNext",
    "NSAccessibilitySearchDirectionPrevious": "AXSearchDirectionPrevious",
    "NSAccessibilitySearchIdentifiersKey": "AXSearchIdentifiers",
    "NSAccessibilitySearchResultsLimitKey": "AXSearchResultsLimit",
    "NSAccessibilitySearchTextKey": "AXSearchText",
    "NSAccessibilitySelectedAttribute": "AXSelected",
    "NSAccessibilitySelectedCellsChangedNotification": "AXSelectedCellsChanged",
    "NSAccessibilitySelectedChildrenAttribute": "AXSelectedChildren",
    "NSAccessibilitySelectedChildrenChangedNotification": "AXSelectedChildrenChanged",
    "NSAccessibilitySelectedChildrenMovedNotification": "AXSelectedChildrenMoved",
    "NSAccessibilitySelectedColumnsChangedNotification": "AXSelectedColumnsChanged",
    "NSAccessibilitySelectedRowsAttribute": "AXSelectedRows",
    "NSAccessibilitySelectedRowsChangedNotification": "AXSelectedRowsChanged",
    "NSAccessibilitySelectedTextAttribute": "AXSelectedText",
    "NSAccessibilitySheetCreatedNotification": "AXSheetCreated",
    "NSAccessibilitySortDirectionAttribute": "AXSortDirection",
    "NSAccessibilitySplittersAttribute": "AXSplitters",
    "NSAccessibilityStrikethroughTextAttribute": "AXStrikethrough",
    "NSAccessibilityTabsAttribute": "AXTabs",
    "NSAccessibilityTitleUIElementAttribute": "AXTitleUIElement",
    "NSAccessibilityToolbarButtonAttribute": "AXToolbarButton",
    "NSAccessibilityTopLevelUIElementAttribute": "AXTopLevelUIElement",
    "NSAccessibilityURLAttribute": "AXURL",
    "NSAccessibilityUnderlineTextAttribute": "AXUnderline",
    "NSAccessibilityUnitsChangedNotification": "AXUnitsChanged",
    "NSAccessibilityUnknownSortDirectionValue": "AXUnknownSortDirection",
    "NSAccessibilityValueDescriptionAttribute": "AXValueDescription",
    "NSAccessibilityVerticalOrientationValue": "AXVerticalOrientation",
    "NSAccessibilityVerticalScrollBarAttribute": "AXVerticalScrollBar",
    "NSAccessibilityVisibleCellsAttribute": "AXVisibleCells",
    "NSAccessibilityVisibleCharacterRangeAttribute": "AXVisibleCharacterRange",
    "NSAccessibilityVisibleChildrenAttribute": "AXVisibleChildren",
    "NSAccessibilityVisibleColumnsAttribute": "AXVisibleColumns",
    "NSAccessibilityVisibleRowsAttribute": "AXVisibleRows",
    "NSAccessibilityWindowAttribute": "AXWindow",
    "NSAccessibilityWindowMovedNotification": "AXWindowMoved",
    "NSAccessibilityWindowResizedNotification": "AXWindowResized",
    "NSFontSymbolicTrait": "NSCTFontSymbolicTrait",
    "NSFontTraitsAttribute": "NSCTFontTraitsAttribute",
    "NSMarkedClauseSegmentAttributeName": "NSMarkedClauseSegment",
    "NSTextInputReplacementRangeAttributeName": "NSTextInputReplacementRange",
    "NSWritingDirectionAttributeName": "NSWritingDirection",
}

# CGFloat constants (NSFontWeight values are the documented weights).
FLOATS = {
    "NSFontWeightUltraLight": -0.8, "NSFontWeightThin": -0.6, "NSFontWeightLight": -0.4,
    "NSFontWeightRegular": 0.0, "NSFontWeightMedium": 0.23, "NSFontWeightSemibold": 0.3,
    "NSFontWeightBold": 0.4, "NSFontWeightHeavy": 0.56, "NSFontWeightBlack": 0.62,
    "NSViewNoIntrinsicMetric": -1.0,
}


def header():
    out = ["/* Generated by tools/gen-appkit.py: the AppKit classes that have no",
           " * hand-written interface yet, and the exported constants. */",
           "#import <AppKit/AppKitCells.h>", "", "#pragma clang assume_nonnull begin"]
    for c, s in CLASSES:
        if c not in HANDWRITTEN:
            out.append(f"@interface {c} : {s}\n@end")
    out.append("")
    for n in NOTIFICATIONS:
        out.append(f"APPKIT_EXTERN NSNotificationName const {n};")
    for n in ATTRIBUTED_STRING_KEYS:
        out.append(f"APPKIT_EXTERN NSAttributedStringKey const {n};")
    for n in STRINGS:
        out.append(f"APPKIT_EXTERN NSString *const {n};")
    for n in FLOATS:
        out.append(f"APPKIT_EXTERN const CGFloat {n};")
    out.append("#pragma clang assume_nonnull end")
    return "\n".join(out) + "\n"


def source():
    out = ["/* Generated by tools/gen-appkit.py. */",
           "#import <AppKit/AppKit.h>", ""]
    for c, s in CLASSES:
        if c not in HANDWRITTEN:
            out.append(f"@implementation {c}\n@end")
    out.append("")
    for n in NOTIFICATIONS + ATTRIBUTED_STRING_KEYS + STRINGS:
        v = STRING_VALUES.get(n, n)
        out.append(f'NSString *const {n} = @"{v}";')
    for n, v in FLOATS.items():
        out.append(f"const CGFloat {n} = {v};")
    return "\n".join(out) + "\n"


if __name__ == "__main__":
    sys.stdout.write(header() if sys.argv[1] == "header" else source())

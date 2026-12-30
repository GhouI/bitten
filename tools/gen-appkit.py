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
HANDWRITTEN = {"NSImageCell", "NSTextTab", "NSNib", "NSResponder", "NSView", "NSWindow", "NSApplication", "NSEvent",
               "NSColor", "NSFont", "NSScreen", "NSGraphicsContext", "NSMenu",
               "NSMenuItem", "NSControl", "NSAppearance", "NSBezierPath", "NSWorkspace", "NSRunningApplication", "NSWorkspaceOpenConfiguration",
               "NSViewController", "NSWindowController", "NSImage", "NSImageRep", "NSBitmapImageRep",
               "NSImageSymbolConfiguration", "NSPasteboard", "NSPasteboardItem", "NSColorSpace", "NSVisualEffectView", "NSAnimationContext", "NSShadow", "NSTrackingArea", "NSScroller", "NSClipView", "NSScrollView", "NSTextField", "NSImageView", "NSButton", "NSPopUpButton", "NSProgressIndicator", "NSSegmentedControl", "NSCursor", "NSParagraphStyle", "NSMutableParagraphStyle", "NSGradient", "NSSound", "NSHapticFeedbackManager", "NSAccessibilityCustomAction", "NSGestureRecognizer", "NSClickGestureRecognizer", "NSPressGestureRecognizer", "NSToolbar", "NSToolbarItem", "NSToolbarItemGroup", "NSMenuToolbarItem", "NSTitlebarAccessoryViewController", "NSPopover", "NSAlert", "NSStatusBar", "NSSplitViewController", "NSSplitViewItem", "NSText", "NSTextView", "NSTextAttachment", "NSTextContainer", "NSLayoutManager", "NSTextRange", "NSTextInputContext", "NSFontManager", "NSDraggingItem", "NSPanel", "NSSavePanel", "NSOpenPanel", "NSCell", "NSActionCell", "NSButtonCell", "NSPopUpButtonCell", "NSTextFieldCell", "NSStepperCell", "NSColorWell", "NSTouchBar", "NSTouchBarItem", "NSCustomTouchBarItem", "NSGroupTouchBarItem", "NSPopoverTouchBarItem"}
HANDWRITTEN |= {"NSTableView", "NSOutlineView", "NSTableColumn", "NSTableCellView", "NSTableHeaderView", "NSTableHeaderCell",
                "NSController", "NSObjectController", "NSTabView", "NSTabViewItem", "NSTokenField"}

NOTIFICATIONS = """
NSImageRepRegistryDidChangeNotification
NSAccessibilityCreatedNotification NSAccessibilityDrawerCreatedNotification
NSAccessibilityHelpTagCreatedNotification NSAccessibilityResizedNotification
NSAccessibilityRowCollapsedNotification
NSAccessibilityRowExpandedNotification NSAccessibilitySelectedCellsChangedNotification
NSAccessibilitySelectedChildrenMovedNotification
NSAccessibilitySelectedColumnsChangedNotification
NSAccessibilitySheetCreatedNotification NSAccessibilityUnitsChangedNotification
NSAccessibilityWindowMovedNotification NSAccessibilityWindowResizedNotification
NSWindowWillMoveNotification
NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification NSWorkspaceSessionDidResignActiveNotification
NSWorkspaceWillPowerOffNotification NSWorkspaceDidDeactivateApplicationNotification
NSScreenColorSpaceDidChangeNotification NSWindowDidChangeScreenProfileNotification NSWindowDidExposeNotification
NSRuleEditorRowsDidChangeNotification
NSControlTextDidBeginEditingNotification NSControlTextDidEndEditingNotification
NSTextDidChangeNotification NSTextDidBeginEditingNotification NSTextDidEndEditingNotification
NSToolbarWillAddItemNotification NSToolbarDidRemoveItemNotification NSPopoverWillShowNotification
NSPopoverDidCloseNotification
NSApplicationDidBecomeActiveNotification NSApplicationDidChangeScreenParametersNotification
NSApplicationDidHideNotification NSApplicationDidResignActiveNotification NSApplicationWillHideNotification
NSApplicationWillUnhideNotification
NSApplicationWillUpdateNotification NSApplicationDidUpdateNotification
NSApplicationDidChangeOcclusionStateNotification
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
NSWorkspaceWillLaunchApplicationNotification NSWorkspaceDidRenameVolumeNotification
NSWorkspaceDidPerformFileOperationNotification NSWorkspaceDidChangeFileLabelsNotification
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
NSShadowAttributeName NSObliquenessAttributeName NSLigatureAttributeName NSStrikethroughStyleAttributeName NSUnderlineColorAttributeName
""".split()

STRINGS = """
NSImageCompressionMethod NSImageDitherTransparency NSImageRGBColorTable NSImageInterlaced NSImageColorSyncProfileData NSImageGamma
NSImageFrameCount NSImageCurrentFrame NSImageCurrentFrameDuration NSImageLoopCount NSImageProgressive NSImageEXIFData NSImageIPTCData
NSCalibratedBlackColorSpace NSDeviceBlackColorSpace
NSImageCompressionFactor NSImageFallbackBackgroundColor NSImageNameNetwork NSImageNameUserGroup NSCalibratedWhiteColorSpace
NSWorkspaceLaunchConfigurationArguments NSWorkspaceLaunchConfigurationEnvironment
NSWorkspaceLaunchConfigurationAppleEvent NSWorkspaceLaunchConfigurationArchitecture
NSWorkspaceVolumeURLKey NSWorkspaceVolumeLocalizedNameKey NSWorkspaceVolumeOldURLKey NSWorkspaceVolumeOldLocalizedNameKey
NSWorkspaceDesktopImageScalingKey NSWorkspaceDesktopImageAllowClippingKey NSWorkspaceDesktopImageFillColorKey
NSWorkspaceMoveOperation NSWorkspaceCopyOperation NSWorkspaceLinkOperation NSWorkspaceCompressOperation
NSWorkspaceDecompressOperation NSWorkspaceEncryptOperation NSWorkspaceDecryptOperation NSWorkspaceDestroyOperation
NSWorkspaceDuplicateOperation
NSAccessibilityFocusedUIElementAttribute NSAccessibilityLanguageAttribute NSAccessibilityLayoutAreaRole
NSDisplayNameBindingOption NSMultipleValuesPlaceholderBindingOption NSNoSelectionPlaceholderBindingOption
NSNotApplicablePlaceholderBindingOption
NSVoiceAge NSVoiceGender NSVoiceLocaleIdentifier NSVoiceName NSSpeechPitchBaseProperty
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
NSPasteboardURLReadingFileURLsOnlyKey NSPasteboardURLReadingContentsConformToTypesKey NSFilenamesPboardType NSStringPboardType
NSImageHintInterpolation NSImageHintCTM NSImageNameApplicationIcon NSImageNameInfo NSImageNameTouchBarIconViewTemplate
NSFontTextStyleTitle3 NSFontTextStyleTitle2 NSFontTextStyleSubheadline NSFontTextStyleFootnote
NSFontTextStyleCaption1 NSFontTextStyleBody NSFontTextStyleHeadline NSFontTextStyleTitle1
NSFontTextStyleLargeTitle NSFontTextStyleCallout NSFontTextStyleCaption2
NSFontCascadeListAttribute NSFontFixedAdvanceAttribute
NSImageNamePreferencesGeneral NSImageNameColorPanel NSImageNameAdvanced NSToolbarSeparatorItemIdentifier
NSViewAnimationStartFrameKey NSViewAnimationEndFrameKey NSTouchBarItemIdentifierCharacterPicker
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
NSAccessibilityAscendingSortDirectionValue
NSAccessibilityCancelAction
NSAccessibilityChildrenInNavigationOrderAttribute NSAccessibilityColumnCountAttribute
NSAccessibilityColumnHeaderUIElementsAttribute
NSAccessibilityContentListSubrole
NSAccessibilityDefinitionListSubrole
NSAccessibilityDescendingSortDirectionValue NSAccessibilityDisclosedByRowAttribute
NSAccessibilityDisclosedRowsAttribute NSAccessibilityDisclosingAttribute
NSAccessibilityDisclosureLevelAttribute NSAccessibilityDisclosureTriangleRole
NSAccessibilityGridRole
NSAccessibilityHorizontalScrollBarAttribute
NSAccessibilityLevelIndicatorRole
NSAccessibilityLinkedUIElementsAttribute NSAccessibilityMarkedMisspelledTextAttribute
NSAccessibilityPlaceholderValueAttribute
NSAccessibilityRTFForRangeParameterizedAttribute NSAccessibilityRadioGroupRole
NSAccessibilityRequiredAttribute
NSAccessibilityRowCountAttribute
NSAccessibilityRowHeaderUIElementsAttribute
NSAccessibilityScrollAreaRole NSAccessibilitySearchCurrentElementKey NSAccessibilitySearchDirectionKey
NSAccessibilitySearchDirectionNext NSAccessibilitySearchDirectionPrevious NSAccessibilitySearchIdentifiersKey
NSAccessibilitySearchResultsLimitKey NSAccessibilitySearchTextKey
NSAccessibilitySortDirectionAttribute NSAccessibilitySplittersAttribute
NSAccessibilityToolbarButtonAttribute NSAccessibilityURLAttribute
NSAccessibilityUnknownSortDirectionValue
NSAccessibilityValueDescriptionAttribute
NSAccessibilityVerticalScrollBarAttribute NSAccessibilityVisibleCellsAttribute
NSFontNameAttribute NSFontSymbolicTrait NSFontTraitsAttribute
NSMarkedClauseSegmentAttributeName
NSTextInputReplacementRangeAttributeName NSTouchBarItemIdentifierCandidateList
NSWritingDirectionAttributeName
NSContentArrayBinding NSContentBinding NSContentValuesBinding NSContentObjectsBinding NSEnabledBinding
NSEditableBinding NSFilterPredicateBinding NSPredicateBinding NSSelectedObjectBinding NSSelectedTagBinding
NSSelectedValueBinding NSSelectedIndexBinding NSSelectionIndexesBinding NSSelectionIndexPathsBinding
NSSortDescriptorsBinding NSMinValueBinding NSImageBinding NSToolTipBinding NSAttributedStringBinding
NSTextColorBinding NSFontBinding NSManagedObjectContextBinding NSPredicateFormatBindingOption
NSDisplayPatternBindingOption NSInsertsNullPlaceholderBindingOption NSObservedObjectKey NSObservedKeyPathKey
NSOptionsKey NSImageNameAddTemplate NSImageNameRemoveTemplate NSImageNameTouchBarSkipAhead15SecondsTemplate
NSImageNameTouchBarSkipAhead30SecondsTemplate NSImageNameTouchBarSkipBack15SecondsTemplate
NSImageNameTouchBarSkipBack30SecondsTemplate NSAboutPanelOptionApplicationIcon
NSAboutPanelOptionApplicationName NSAboutPanelOptionApplicationVersion NSAboutPanelOptionCredits
NSAboutPanelOptionVersion NSTextEncodingNameDocumentOption
NSBackingPropertyOldScaleFactorKey NSBackingPropertyOldColorSpaceKey
""".split()

# Documented values that are not simply the constant's name.
STRING_VALUES = {
    "NSAppearanceNameAqua": "NSAppearanceNameAqua",
    "NSAppearanceNameDarkAqua": "NSAppearanceNameDarkAqua",
    "NSValueBinding": "value",
    "NSContentArrayBinding": "contentArray",
    "NSContentBinding": "content",
    "NSContentValuesBinding": "contentValues",
    "NSContentObjectsBinding": "contentObjects",
    "NSEnabledBinding": "enabled",
    "NSEditableBinding": "editable",
    "NSFilterPredicateBinding": "filterPredicate",
    "NSPredicateBinding": "predicate",
    "NSSelectedObjectBinding": "selectedObject",
    "NSSelectedTagBinding": "selectedTag",
    "NSSelectedValueBinding": "selectedValue",
    "NSSelectedIndexBinding": "selectedIndex",
    "NSSelectionIndexesBinding": "selectionIndexes",
    "NSSelectionIndexPathsBinding": "selectionIndexPaths",
    "NSSortDescriptorsBinding": "sortDescriptors",
    "NSMinValueBinding": "minValue",
    "NSImageBinding": "image",
    "NSToolTipBinding": "toolTip",
    "NSAttributedStringBinding": "attributedString",
    "NSTextColorBinding": "textColor",
    "NSFontBinding": "font",
    "NSManagedObjectContextBinding": "managedObjectContext",
    "NSPredicateFormatBindingOption": "NSPredicateFormat",
    "NSDisplayPatternBindingOption": "NSDisplayPattern",
    "NSInsertsNullPlaceholderBindingOption": "NSInsertsNullPlaceholder",
    "NSObservedObjectKey": "NSObservedObject",
    "NSObservedKeyPathKey": "NSObservedKeyPath",
    "NSOptionsKey": "NSOptions",
    "NSImageNameAddTemplate": "NSAddTemplate",
    "NSImageNameRemoveTemplate": "NSRemoveTemplate",
    "NSImageNameTouchBarSkipAhead15SecondsTemplate": "NSTouchBarSkipAhead15SecondsTemplate",
    "NSImageNameTouchBarSkipAhead30SecondsTemplate": "NSTouchBarSkipAhead30SecondsTemplate",
    "NSImageNameTouchBarSkipBack15SecondsTemplate": "NSTouchBarSkipBack15SecondsTemplate",
    "NSImageNameTouchBarSkipBack30SecondsTemplate": "NSTouchBarSkipBack30SecondsTemplate",
    "NSAboutPanelOptionApplicationIcon": "ApplicationIcon",
    "NSAboutPanelOptionApplicationName": "ApplicationName",
    "NSAboutPanelOptionApplicationVersion": "ApplicationVersion",
    "NSAboutPanelOptionCredits": "Credits",
    "NSAboutPanelOptionVersion": "Version",
    "NSTextEncodingNameDocumentOption": "TextEncodingName",
    "NSImageNameNetwork": "NSNetwork",
    "NSImageNameUserGroup": "NSUserGroup",
    "NSAccessibilityFocusedUIElementAttribute": "AXFocusedUIElement",
    "NSAccessibilityLanguageAttribute": "AXLanguage",
    "NSAccessibilityLayoutAreaRole": "AXLayoutArea",
    "NSDisplayNameBindingOption": "NSDisplayName",
    "NSMultipleValuesPlaceholderBindingOption": "NSMultipleValuesPlaceholder",
    "NSNoSelectionPlaceholderBindingOption": "NSNoSelectionPlaceholder",
    "NSNotApplicablePlaceholderBindingOption": "NSNotApplicablePlaceholder",
    "NSVoiceAge": "VoiceAge",
    "NSVoiceGender": "VoiceGender",
    "NSVoiceLocaleIdentifier": "VoiceLocaleIdentifier",
    "NSVoiceName": "VoiceName",
    "NSSpeechPitchBaseProperty": "pbas",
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
    "NSLigatureAttributeName": "NSLigature",
    "NSFontFixedAdvanceAttribute": "NSCTFontFixedAdvanceAttribute",
    "NSImageNamePreferencesGeneral": "NSPreferencesGeneral",
    "NSImageNameColorPanel": "NSColorPanel",
    "NSImageNameAdvanced": "NSAdvanced",
    "NSToolbarSeparatorItemIdentifier": "NSToolbarSeparatorItem",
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
    "NSWorkspaceMoveOperation": "move",
    "NSWorkspaceCopyOperation": "copy",
    "NSWorkspaceLinkOperation": "link",
    "NSWorkspaceCompressOperation": "compress",
    "NSWorkspaceDecompressOperation": "decompress",
    "NSWorkspaceEncryptOperation": "encrypt",
    "NSWorkspaceDecryptOperation": "decrypt",
    "NSWorkspaceDestroyOperation": "destroy",
    "NSWorkspaceDuplicateOperation": "duplicate",
    "NSObliquenessAttributeName": "NSObliqueness",
    "NSStrikethroughStyleAttributeName": "NSStrikethrough",
    "NSUnderlineColorAttributeName": "NSUnderlineColor",
    "NSAccessibilityAscendingSortDirectionValue": "AXAscendingSortDirection",
    "NSAccessibilityCancelAction": "AXCancel",
    "NSAccessibilityChildrenInNavigationOrderAttribute": "AXChildrenInNavigationOrder",
    "NSAccessibilityColumnCountAttribute": "AXColumnCount",
    "NSAccessibilityColumnHeaderUIElementsAttribute": "AXColumnHeaderUIElements",
    "NSAccessibilityContentListSubrole": "AXContentList",
    "NSAccessibilityCreatedNotification": "AXCreated",
    "NSAccessibilityDefinitionListSubrole": "AXDefinitionList",
    "NSAccessibilityDescendingSortDirectionValue": "AXDescendingSortDirection",
    "NSAccessibilityDisclosedByRowAttribute": "AXDisclosedByRow",
    "NSAccessibilityDisclosedRowsAttribute": "AXDisclosedRows",
    "NSAccessibilityDisclosingAttribute": "AXDisclosing",
    "NSAccessibilityDisclosureLevelAttribute": "AXDisclosureLevel",
    "NSAccessibilityDisclosureTriangleRole": "AXDisclosureTriangle",
    "NSAccessibilityDrawerCreatedNotification": "AXDrawerCreated",
    "NSAccessibilityGridRole": "AXGrid",
    "NSAccessibilityHelpTagCreatedNotification": "AXHelpTagCreated",
    "NSAccessibilityHorizontalScrollBarAttribute": "AXHorizontalScrollBar",
    "NSAccessibilityLevelIndicatorRole": "AXLevelIndicator",
    "NSAccessibilityLinkedUIElementsAttribute": "AXLinkedUIElements",
    "NSAccessibilityMarkedMisspelledTextAttribute": "AXMarkedMisspelled",
    "NSAccessibilityPlaceholderValueAttribute": "AXPlaceholderValue",
    "NSAccessibilityRTFForRangeParameterizedAttribute": "AXRTFForRange",
    "NSAccessibilityRadioGroupRole": "AXRadioGroup",
    "NSAccessibilityRequiredAttribute": "AXRequired",
    "NSAccessibilityResizedNotification": "AXResized",
    "NSAccessibilityRowCollapsedNotification": "AXRowCollapsed",
    "NSAccessibilityRowCountAttribute": "AXRowCount",
    "NSAccessibilityRowExpandedNotification": "AXRowExpanded",
    "NSAccessibilityRowHeaderUIElementsAttribute": "AXRowHeaderUIElements",
    "NSAccessibilityScrollAreaRole": "AXScrollArea",
    "NSAccessibilitySearchCurrentElementKey": "AXSearchCurrentElement",
    "NSAccessibilitySearchDirectionKey": "AXSearchDirection",
    "NSAccessibilitySearchDirectionNext": "AXSearchDirectionNext",
    "NSAccessibilitySearchDirectionPrevious": "AXSearchDirectionPrevious",
    "NSAccessibilitySearchIdentifiersKey": "AXSearchIdentifiers",
    "NSAccessibilitySearchResultsLimitKey": "AXSearchResultsLimit",
    "NSAccessibilitySearchTextKey": "AXSearchText",
    "NSAccessibilitySelectedCellsChangedNotification": "AXSelectedCellsChanged",
    "NSAccessibilitySelectedChildrenMovedNotification": "AXSelectedChildrenMoved",
    "NSAccessibilitySelectedColumnsChangedNotification": "AXSelectedColumnsChanged",
    "NSAccessibilitySheetCreatedNotification": "AXSheetCreated",
    "NSAccessibilitySortDirectionAttribute": "AXSortDirection",
    "NSAccessibilitySplittersAttribute": "AXSplitters",
    "NSAccessibilityToolbarButtonAttribute": "AXToolbarButton",
    "NSAccessibilityURLAttribute": "AXURL",
    "NSAccessibilityUnitsChangedNotification": "AXUnitsChanged",
    "NSAccessibilityUnknownSortDirectionValue": "AXUnknownSortDirection",
    "NSAccessibilityValueDescriptionAttribute": "AXValueDescription",
    "NSAccessibilityVerticalScrollBarAttribute": "AXVerticalScrollBar",
    "NSAccessibilityVisibleCellsAttribute": "AXVisibleCells",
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
           "#import <AppKit/AppKitCells.h>", "#import <AppKit/AppKitBindings.h>", "#import <AppKit/AppKitTabView.h>", "", "#pragma clang assume_nonnull begin"]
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

/* What a collection view, its items and its layout use of one another. */
#import <AppKit/AppKit.h>

@interface NSCollectionViewLayout (BittenLayout)
- (void)_bn_setView:(NSCollectionView *)view;
@end
@interface NSCollectionView (BittenLayout)
- (void)_bn_layoutInvalidated;
@end

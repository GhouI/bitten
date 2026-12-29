/* Types that programs declare (UTTypeDeclarations.m), for UTType.m. */
#import <Foundation/Foundation.h>

/* Parents, extensions, MIME types, name, identifier, bundle path, declaration. */
NSArray<NSArray *> *bn_declared_types(void);
/* What Info.plist says of a type; nil for the system's own. */
NSDictionary<NSString *, id> *bn_declaration(NSArray *entry);
NSString *bn_declaring_bundle(NSArray *entry);
/* UTType.m: a file's type identifier, or nil when there is no such file. */
NSString *bn_type_of_file(NSString *path);

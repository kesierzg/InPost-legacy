#import <Foundation/Foundation.h>

// Keys are the Polish text. Not NSLocalizedString, so the language setting
// works without restarting the app.
NSString *InPostLocalized(NSString *key);
#define L(s) InPostLocalized(s)

NSString *InPostLanguage(void);

static inline BOOL InPostIsEnglish(void) {
    return [InPostLanguage() isEqualToString:@"en"];
}

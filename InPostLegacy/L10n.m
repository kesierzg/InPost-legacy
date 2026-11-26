#import "L10n.h"

NSString *InPostLanguage(void) {
    NSString *pick = [[NSUserDefaults standardUserDefaults] stringForKey:@"inpost.language"];
    if ([pick isEqualToString:@"pl"] || [pick isEqualToString:@"en"]) return pick;
    NSArray *loc = [[NSBundle mainBundle] preferredLocalizations];
    return (loc.count && [[loc objectAtIndex:0] hasPrefix:@"en"]) ? @"en" : @"pl";
}

NSString *InPostLocalized(NSString *key) {
    if (!InPostIsEnglish()) return key;
    static NSBundle *en;
    if (!en) en = [NSBundle bundleWithPath:[[NSBundle mainBundle] pathForResource:@"en" ofType:@"lproj"]];
    return en ? [en localizedStringForKey:key value:key table:nil] : key;
}

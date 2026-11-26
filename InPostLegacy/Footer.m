#import "Footer.h"
#import "Theme.h"

@implementation InPostFooter {
    __unsafe_unretained UITableView *_table;   // the table owns us
    UILabel *_label;
}

- (id)initWithTable:(UITableView *)table fontSize:(CGFloat)size {
    if ((self = [super initWithFrame:CGRectMake(0, 0, table.bounds.size.width, 44)])) {
        _table = table;
        self.backgroundColor = [UIColor clearColor];
        _label = [[UILabel alloc] initWithFrame:CGRectInset(self.bounds, 16, 10)];
        _label.numberOfLines = 0;
        _label.textAlignment = NSTextAlignmentCenter;
        _label.font = [UIFont systemFontOfSize:size];
        _label.textColor = InPostGray();
        _label.backgroundColor = [UIColor clearColor];
        [self addSubview:_label];
        table.tableFooterView = self;
    }
    return self;
}

- (NSString *)text { return _label.text; }

- (void)setText:(NSString *)text {
    _label.text = text;
    CGFloat w = _table.bounds.size.width - 32;
    CGFloat h = text.length ? [text sizeWithFont:_label.font constrainedToSize:CGSizeMake(w, 1000)
                                   lineBreakMode:NSLineBreakByWordWrapping].height : 0;
    _label.frame = CGRectMake(16, 10, w, ceilf(h));
    self.frame = CGRectMake(0, 0, _table.bounds.size.width, MAX(44, ceilf(h) + 20));
    _table.tableFooterView = self;   // re-set so the table notices the new height
}

@end

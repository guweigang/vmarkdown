#pragma once
#import <WebKit/WebKit.h>

// Produce a small, closed set of MathML tags. No LaTeX input is HTML.
@interface VMDMathReader : NSObject {
    NSString *source;
    NSUInteger cursor;
    BOOL invalid;
}
- (NSString *)expression:(int)depth;
@end

@implementation VMDMathReader
- (unichar)peek {
    while (cursor < source.length && [NSCharacterSet.whitespaceAndNewlineCharacterSet characterIsMember:[source characterAtIndex:cursor]]) cursor++;
    return cursor < source.length ? [source characterAtIndex:cursor] : 0;
}
- (NSString *)atom:(int)depth {
    unichar ch = [self peek];
    if (!ch || depth > 48 || ch=='}' || ch=='^' || ch=='_') { invalid=YES; return @""; }
    if (ch=='{') {
        cursor++;
        NSString *group = [self expression:depth+1];
        if ([self peek]!='}') invalid=YES;
        else cursor++;
        return group;
    }
    if (ch=='\\') {
        NSUInteger start = ++cursor;
        while (cursor<source.length && [NSCharacterSet.letterCharacterSet characterIsMember:[source characterAtIndex:cursor]]) cursor++;
        NSString *name = [source substringWithRange:NSMakeRange(start,cursor-start)];
        if ([name isEqual:@"frac"]) {
            NSString *a = [self atom:depth+1];
            NSString *b = [self atom:depth+1];
            return [NSString stringWithFormat:@"<mfrac>%@%@</mfrac>",a,b];
        }
        if ([name isEqual:@"sqrt"]) return [NSString stringWithFormat:@"<msqrt>%@</msqrt>",[self atom:depth+1]];
        static NSDictionary *commands;
        if (!commands) commands = [@{@"alpha":@"α",@"beta":@"β",@"gamma":@"γ",@"delta":@"δ",@"theta":@"θ",
            @"pi":@"π",@"sigma":@"σ",@"tau":@"τ",@"phi":@"φ",@"omega":@"ω",@"lambda":@"λ",@"mu":@"μ",
            @"Delta":@"Δ",@"Omega":@"Ω",@"int":@"∫",@"sum":@"∑",@"prod":@"∏",@"infty":@"∞",
            @"times":@"×",@"cdot":@"⋅",@"pm":@"±",@"div":@"÷",@"le":@"≤",@"ge":@"≥",@"leq":@"≤",
            @"geq":@"≥",@"neq":@"≠",@"approx":@"≈",@"to":@"→",@"partial":@"∂",@"sin":@"sin",
            @"cos":@"cos",@"tan":@"tan",@"log":@"log",@"ln":@"ln",@"lim":@"lim"} retain];
        NSString *symbol = commands[name];
        if (!symbol) {invalid=YES; return @"";}
        return [NSString stringWithFormat:@"<mo>%@</mo>",symbol];
    }
    NSRange r = [source rangeOfComposedCharacterSequenceAtIndex:cursor];
    cursor = NSMaxRange(r);
    NSString *value = [source substringWithRange:r];
    value = [[[value stringByReplacingOccurrencesOfString:@"&" withString:@"&amp;"]
        stringByReplacingOccurrencesOfString:@"<" withString:@"&lt;"] stringByReplacingOccurrencesOfString:@">" withString:@"&gt;"];
    NSString *tag = [NSCharacterSet.decimalDigitCharacterSet characterIsMember:ch] ? @"mn" :
        ([NSCharacterSet.letterCharacterSet characterIsMember:ch] ? @"mi" : @"mo");
    return [NSString stringWithFormat:@"<%@>%@</%@>",tag,value,tag];
}
- (NSString *)expression:(int)depth {
    NSMutableString *result = [NSMutableString stringWithString:@"<mrow>"];
    while (!invalid && [self peek] && [self peek]!='}') {
        NSString *base = [self atom:depth], *sub=nil, *sup=nil;
        for (int i=0; i<2 && !invalid; i++) {
            unichar ch = [self peek];
            if (ch=='^' && !sup) {cursor++; sup=[self atom:depth+1];}
            else if (ch=='_' && !sub) {cursor++; sub=[self atom:depth+1];}
            else break;
        }
        if (sub && sup) [result appendFormat:@"<msubsup>%@%@%@</msubsup>",base,sub,sup];
        else if (sub) [result appendFormat:@"<msub>%@%@</msub>",base,sub];
        else if (sup) [result appendFormat:@"<msup>%@%@</msup>",base,sup];
        else [result appendString:base];
    }
    [result appendString:@"</mrow>"];
    return result;
}
- (NSString *)parse:(NSString *)text {
    if (!text.length || text.length>4096) return nil;
    source=text;
    cursor=0;
    invalid=NO;
    NSString *result = [self expression:0];
    return invalid || cursor!=source.length ? nil : result;
}
@end

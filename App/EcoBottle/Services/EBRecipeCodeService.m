#import "EBRecipeCodeService.h"
#import <CoreImage/CoreImage.h>
#include <stdlib.h>
#include <string.h>

static const char *kEBBase58Alphabet = "123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz";
static NSErrorDomain const EBRecipeCodeErrorDomain = @"com.ecobottle.recipecode";

@implementation EBRecipeCodeService

+ (NSString *)base58Encode:(NSData *)data {
    const uint8_t *bytes = (const uint8_t *)data.bytes;
    NSUInteger len = data.length;
    NSUInteger zeros = 0;
    while (zeros < len && bytes[zeros] == 0) { zeros++; }

    NSUInteger bufLen = (len - zeros) * 138 / 100 + 2;
    uint8_t *buf = (uint8_t *)calloc(bufLen, 1);
    for (NSUInteger i = zeros; i < len; ++i) {
        int carry = bytes[i];
        for (NSInteger j = (NSInteger)bufLen - 1; j >= 0; --j) {
            carry += 256 * buf[j];
            buf[j] = (uint8_t)(carry % 58);
            carry /= 58;
        }
    }
    NSUInteger it = 0;
    while (it < bufLen && buf[it] == 0) { it++; }

    NSMutableString *out = [NSMutableString stringWithCapacity:zeros + (bufLen - it)];
    for (NSUInteger i = 0; i < zeros; ++i) { [out appendString:@"1"]; }
    for (; it < bufLen; ++it) {
        [out appendFormat:@"%c", kEBBase58Alphabet[buf[it]]];
    }
    free(buf);
    return out;
}

+ (nullable NSData *)base58Decode:(NSString *)str {
    NSString *trimmed = [str stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) { return nil; }
    NSUInteger zeros = 0;
    while (zeros < trimmed.length && [trimmed characterAtIndex:zeros] == '1') { zeros++; }

    NSUInteger outLen = trimmed.length * 733 / 1000 + 2;
    uint8_t *out = (uint8_t *)calloc(outLen, 1);
    for (NSUInteger i = zeros; i < trimmed.length; ++i) {
        unichar ch = [trimmed characterAtIndex:i];
        const char *found = (ch < 128) ? strchr(kEBBase58Alphabet, (char)ch) : NULL;
        if (!found) { free(out); return nil; }
        int carry = (int)(found - kEBBase58Alphabet);
        for (NSInteger j = (NSInteger)outLen - 1; j >= 0; --j) {
            carry += 58 * out[j];
            out[j] = (uint8_t)(carry % 256);
            carry /= 256;
        }
    }
    NSUInteger it = 0;
    while (it < outLen && out[it] == 0) { it++; }

    NSMutableData *result = [NSMutableData dataWithLength:zeros + (outLen - it)];
    uint8_t *dst = (uint8_t *)result.mutableBytes;
    memset(dst, 0, zeros);
    for (NSUInteger k = 0; it + k < outLen; ++k) {
        dst[zeros + k] = out[it + k];
    }
    free(out);
    return result;
}

+ (nullable NSString *)encodeConfig:(EBBottleConfig *)config seed:(uint64_t)seed error:(NSError **)error {
    NSDictionary *payload = @{
        @"v": @1,
        @"seed": @(seed),
        @"cfg": [config toDictionary],
    };
    NSData *json = [NSJSONSerialization dataWithJSONObject:payload options:0 error:error];
    if (!json) { return nil; }
    NSData *compressed = [json compressedDataUsingAlgorithm:NSDataCompressionAlgorithmZlib error:error];
    if (!compressed) { return nil; }
    return [@"ECO-" stringByAppendingString:[self base58Encode:compressed]];
}

+ (BOOL)decodeRecipeCode:(NSString *)code
               outConfig:(EBBottleConfig **)outConfig
                 outSeed:(uint64_t *)outSeed
                   error:(NSError **)error {
    NSString *clean = [code stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([clean hasPrefix:@"ECO-"]) {
        clean = [clean substringFromIndex:4];
    }
    NSData *compressed = [self base58Decode:clean];
    if (!compressed) {
        if (error) {
            *error = [NSError errorWithDomain:EBRecipeCodeErrorDomain code:1
                                     userInfo:@{NSLocalizedDescriptionKey: @"配方码格式无效（非有效 Base58）"}];
        }
        return NO;
    }
    NSData *json = [compressed decompressedDataUsingAlgorithm:NSDataCompressionAlgorithmZlib error:error];
    if (!json) { return NO; }
    id obj = [NSJSONSerialization JSONObjectWithData:json options:0 error:error];
    if (![obj isKindOfClass:[NSDictionary class]] || ![obj[@"cfg"] isKindOfClass:[NSDictionary class]]) {
        if (error) {
            *error = [NSError errorWithDomain:EBRecipeCodeErrorDomain code:2
                                     userInfo:@{NSLocalizedDescriptionKey: @"配方数据损坏"}];
        }
        return NO;
    }
    if (outConfig) { *outConfig = [[EBBottleConfig alloc] initWithDictionary:obj[@"cfg"]]; }
    if (outSeed) { *outSeed = [obj[@"seed"] unsignedLongLongValue]; }
    return YES;
}

+ (nullable UIImage *)qrCodeImageForRecipeCode:(NSString *)code size:(CGFloat)size {
    NSData *data = [code dataUsingEncoding:NSUTF8StringEncoding];
    if (!data) { return nil; }
    CIFilter *filter = [CIFilter filterWithName:@"CIQRCodeGenerator"];
    [filter setValue:data forKey:@"inputMessage"];
    [filter setValue:@"M" forKey:@"inputCorrectionLevel"];
    CIImage *ciImg = filter.outputImage;
    if (!ciImg) { return nil; }

    CGFloat scale = size / fmax(1.0, ciImg.extent.size.width);
    CIContext *ctx = [CIContext contextWithOptions:nil];
    CGImageRef cg = [ctx createCGImage:ciImg fromRect:ciImg.extent];
    if (!cg) { return nil; }

    UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), YES, 1.0);
    CGContextRef g = UIGraphicsGetCurrentContext();
    CGContextSetInterpolationQuality(g, kCGInterpolationNone);
    CGContextTranslateCTM(g, 0, size);
    CGContextScaleCTM(g, 1.0, -1.0);
    CGContextDrawImage(g, CGRectMake(0, 0, ciImg.extent.size.width * scale, ciImg.extent.size.height * scale), cg);
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    CGImageRelease(cg);
    return img;
}

@end

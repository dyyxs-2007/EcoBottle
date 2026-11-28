#import "EBSpringtailSystem.h"
#include <math.h>
#include <stdint.h>

static const NSUInteger kMaxSpringtailInstances = 48;

@implementation EBSpringtailSystem {
    float _radius;
    float _surfaceY;
    NSMutableArray<SCNNode *> *_nodes;
    float _angles[kMaxSpringtailInstances];
    float _radii[kMaxSpringtailInstances];
    float _headings[kMaxSpringtailInstances];
    uint32_t _rngState;
}

- (instancetype)initWithRadiusM:(float)radiusM surfaceY:(float)surfaceY {
    self = [super init];
    if (self) {
        _radius = radiusM * 0.85f;
        _surfaceY = surfaceY + 0.0018f;
        _rootNode = [SCNNode node];
        _rootNode.name = @"springtails_root";
        _nodes = [NSMutableArray arrayWithCapacity:kMaxSpringtailInstances];
        _rngState = 0x51A7BEEFu;

        SCNSphere *body = [SCNSphere sphereWithRadius:0.0011];
        body.segmentCount = 6;
        SCNMaterial *mat = [SCNMaterial material];
        mat.diffuse.contents = [UIColor colorWithWhite:0.96 alpha:1.0];
        mat.roughness.contents = @(0.6);
        body.materials = @[mat];

        for (NSUInteger i = 0; i < kMaxSpringtailInstances; ++i) {
            SCNNode *n = [SCNNode nodeWithGeometry:body];
            n.scale = SCNVector3Make(0.75f, 0.55f, 1.5f);
            float a = [self nextRand] * (float)(2.0 * M_PI);
            float r = sqrtf([self nextRand]) * _radius;
            _angles[i] = a;
            _radii[i] = r;
            _headings[i] = [self nextRand] * (float)(2.0 * M_PI);
            n.position = SCNVector3Make(r * cosf(a), _surfaceY, r * sinf(a));
            n.hidden = YES;
            [_rootNode addChildNode:n];
            [_nodes addObject:n];
        }
    }
    return self;
}

- (float)nextRand {
    _rngState = _rngState * 1664525u + 1013904223u;
    return (float)(_rngState >> 8) / 16777216.0f;
}

- (void)updateWithSpringtailCount:(NSInteger)count deltaTime:(NSTimeInterval)dt {
    NSUInteger active = (NSUInteger)MAX(0, MIN((NSInteger)kMaxSpringtailInstances, count / 3 + (count > 0 ? 1 : 0)));
    _visibleCount = active;
    float step = (float)MIN(0.05, MAX(0.0, dt)) * 0.015f;

    for (NSUInteger i = 0; i < kMaxSpringtailInstances; ++i) {
        SCNNode *n = _nodes[i];
        if (i >= active) {
            n.hidden = YES;
            continue;
        }
        n.hidden = NO;
        if (step > 0.0f) {
            _headings[i] += ([self nextRand] - 0.5f) * 0.8f;
            float x = _radii[i] * cosf(_angles[i]) + cosf(_headings[i]) * step;
            float z = _radii[i] * sinf(_angles[i]) + sinf(_headings[i]) * step;
            float dist = sqrtf(x * x + z * z);
            if (dist > _radius) {
                _headings[i] += (float)M_PI;
                x *= _radius / dist;
                z *= _radius / dist;
            }
            _radii[i] = sqrtf(x * x + z * z);
            _angles[i] = atan2f(z, x);
            n.position = SCNVector3Make(x, _surfaceY, z);
            n.eulerAngles = SCNVector3Make(0, -_headings[i], 0);
        }
    }
}

@end

// Drive the main-queue fallback with a deterministic clock and an in-memory
// pointer. No system event is installed, posted or moved.
#import <Cocoa/Cocoa.h>
#import <assert.h>
#import <time.h>

static uint64_t testTime = 10 * NSEC_PER_SEC;
static dispatch_block_t pending;
static int scheduled, warps;
static CGPoint pointer;
static BOOL failRead;
static CGEventRef sample;

static void captureAfter(dispatch_time_t deadline, dispatch_queue_t queue, dispatch_block_t task) {
    assert(queue == dispatch_get_main_queue() && !pending && task);
    scheduled++;
    pending = [task copy];
}
static void fire(void) {
    assert(pending);
    dispatch_block_t task = pending;
    pending = nil;
    task();
}
static CGEventRef sampleCursor(CGEventSourceRef source) {
    if (failRead)
        return NULL;
    CGEventSetLocation(sample, pointer);
    return (CGEventRef)CFRetain(sample);
}
static CGError warp(CGPoint loc) {
    assert(CGPointEqualToPoint(loc, pointer));
    warps++;
    return kCGErrorSuccess;
}
#define clock_gettime_nsec_np(which) testTime
#define dispatch_after captureAfter
#define CGEventSourceButtonState(source, button) false
#define CGEventCreate sampleCursor
#define CGWarpMouseCursorPosition warp
#define main dormantMain
#include "Guard.m"
#undef main

int main(void) {
    @autoreleasepool {
        pointer = CGPointMake(100, 120);
        sample = CGEventCreateMouseEvent(NULL, kCGEventMouseMoved, pointer, kCGMouseButtonLeft);
        assert(sample);
        PadState *inner = &pads[BuiltInPad], *external = &pads[ExternalPad];
        filtering = inner->motion = external->motion = YES;
        startRebase();
        CGPoint intended = CGPointMake(150, 160);
        for (int i = 0; i < 5000; i++)
            recordMove(inner, 1, intended, now(), NO, YES);
        assert(scheduled == 1 && pending && lockedInterval && warps == 5000);
        testTime += 50 * NSEC_PER_MSEC;
        recordMove(external, 2, intended, now(), NO, YES);
        finishEdge(1);
        testTime += 8 * NSEC_PER_MSEC;
        fire();
        assert(pending && scheduled == 2 && cursorOwner == external && pin.epoch == 2 && !restored);
        testTime += 51 * NSEC_PER_MSEC;
        fire();
        assert(!pending && !pin.pending && !lockedInterval && restored == 1 && warps == 5002);
        recordMove(inner, 3, intended, now(), NO, YES);
        failRead = YES;
        recordMove(inner, 3, intended, now(), NO, YES);
        assert(!pin.pending && !lockedInterval && !cursorOwner);
        fire();
        failRead = NO;
        recordMove(inner, 4, intended, now(), NO, YES);
        recordMove(inner, 4, CGPointMake(NAN, 0), now(), NO, YES);
        assert(!pin.pending && !lockedInterval && !cursorOwner);
        fire();
        recordMove(inner, 5, intended, now(), NO, YES);
        endRebase();
        int before = warps;
        testTime += NSEC_PER_SEC;
        fire();
        assert(!pending && !releaseScheduled && !cursorOwner && !pin.pending && warps == before);
        CFRelease(sample);
        puts("PASS 5000 moves, one pending timeout, handoff, quiet release, bad coordinates and shutdown");
    }
    return 0;
}

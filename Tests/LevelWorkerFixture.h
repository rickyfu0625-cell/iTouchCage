// A running request can enqueue its successor after our first queue barrier.
// Wait for both the serial queue and its scheduling flag before inspecting
// the device doubles. The main queue stays paused for delayed-feedback tests.
static void settleLevels(void) {
    assert(levelQueue);
    for (int i = 0; i < 20; i++) {
        __block BOOL pending;
        dispatch_sync(levelQueue, ^{
            os_unfair_lock_lock(&lock);
            pending = workerScheduled;
            os_unfair_lock_unlock(&lock);
        });
        if (!pending)
            return;
    }
    assert(!"Level worker did not settle");
}

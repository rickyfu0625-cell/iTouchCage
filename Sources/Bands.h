// Keep raw contact positions for diagnostics and for a true drag crossing
// the boundary. All other gestures use the number of fingers in the center.
static int interior(Contacts c) { return c.count - c.edge; }
static int contactIndex(const Contacts *c, int id) {
    for (int k = 0; k < c->count; k++)
        if (c->ids[k] == id)
            return k;
    return -1;
}
static BOOL atEdge(const Contacts *c, int i) { return !!(c->edgeMask & (1u << i)); }
// Return whether the contact moved enough to affect feedback on the other
// pad. Reuse the identity lookup instead of walking the whole frame again.
static BOOL markContact(Contacts *n, const Contacts *old, int id, CGPoint p, double t, Margins bounds) {
    const int i = n->count++;
    const BOOL edge = inBand(p, bounds);
    n->p[i] = p;
    n->ident = n->ids[i] = id;
    if (edge) {
        n->edge++;
        n->edgeMask |= 1u << i;
    }
    int k = contactIndex(old, id);
    BOOL same = k >= 0 && atEdge(old, k) == edge && !old->invalid;
    n->entered[i] = same ? old->entered[k] : t;
    n->origin[i] = same ? old->origin[k] : p;
    n->travel[i] = same ? fmax(old->travel[k], gap(n->origin[i], p)) : 0;
    return k < 0 || gap(old->p[k], p) > .002;
}
// A central tap with an already resting palm must not look like a new
// edge click. A newly placed edge while a finger rests inside is different.
static void classifyPress(Contacts *n, const Contacts *old, double t) {
    int inner = interior(*n);
    if (!n->edge)
        return;
    double newestEdge = 0, oldestInner = t, longest = 0;
    BOOL sameEdges = old->edge == n->edge && !old->invalid;
    for (int i = 0; i < n->count; i++) {
        if (atEdge(n, i)) {
            newestEdge = fmax(newestEdge, n->entered[i]);
            if (n->entered[i] >= t)
                sameEdges = NO;
        } else {
            oldestInner = fmin(oldestInner, n->entered[i]);
            longest = fmax(longest, n->travel[i]);
        }
    }
    BOOL resting = inner > 0 && oldestInner - newestEdge >= .035;
    if (inner == 1 && resting) {
        n->solo = YES;
        if (n->count >= 3) {
            n->clickUntil = t + .18;
            return;
        }
        if (t - oldestInner <= .30 && longest < .038)
            n->tapCandidate = YES;
        return;
    }
    if (inner >= 3)
        return;
    if (!inner && sameEdges) {
        n->centerTapThrough = old->tapCandidate ? t + .080 : old->centerTapThrough;
    }
    n->clickUntil = t + .18;
}


static int nearly_printed(double actual, double expected) {
    return fabs(actual - expected) <= 0.00501;
}

static int verify_view_data(const char *text, const char *marker, const D30View *expected) {
    const char *p = strstr(text, marker);
    if (!p) return 0;
    p = strchr(p, '{');
    if (!p) return 0;
    char cls[D30_CLASS_CAP + 1] = {0};
    unsigned u[9] = {0};
    double d[12] = {0};
    int n = sscanf(p,
        "{%80[^,],p%u,h%u,a%u/%u,k%u,n%u/%u,d%u,e%u,l=%lf,%lf,%lf,%lf;b=%lf,%lf,%lf,%lf;w=%lf,%lf,%lf,%lf}",
        cls,&u[0],&u[1],&u[2],&u[3],&u[4],&u[5],&u[6],&u[7],&u[8],
        &d[0],&d[1],&d[2],&d[3],&d[4],&d[5],&d[6],&d[7],&d[8],&d[9],&d[10],&d[11]);
    if (n != 22 || strcmp(cls, expected->cls) != 0) return 0;
    const unsigned eu[9] = {expected->present, expected->hidden, expected->alphaKnown,
        expected->alphaVisible, expected->kind, expected->node, expected->parent,
        expected->depth, expected->error};
    for (unsigned i = 0; i < 9; ++i) if (u[i] != eu[i]) return 0;
    const double ed[12] = {expected->local.x,expected->local.y,expected->local.w,expected->local.h,
        expected->bounds.x,expected->bounds.y,expected->bounds.w,expected->bounds.h,
        expected->window.x,expected->window.y,expected->window.w,expected->window.h};
    for (unsigned i = 0; i < 12; ++i) if (!nearly_printed(d[i], ed[i])) return 0;
    return 1;
}

static int verify_full_record_data(const D30Record *r, const char *text) {
    unsigned role, route, nativeRule, viewID, windowID, source, sourceObserved;
    unsigned ownerTruncated, ownerCycle, sourceError;
    unsigned bars, barOverflow, nodes, scanned, scanTruncated, scanCycle, scanError;
    unsigned anchor, windowChanged, readError, sliderKnown, entryKnown, geometryOnly;
    unsigned sliderPresent, sliderIsView, frameChanged, guideReached, flags;
    unsigned ownersSeen = 0;
    unsigned long long sequence;
    double mono;
    if (sscanf(strstr(text, "seq="), "seq=%llu mono=%lf role=%u route=%u native=%u view=%u win=%u src=%u/%u",
        &sequence,&mono,&role,&route,&nativeRule,&viewID,&windowID,&source,&sourceObserved) != 9) return 0;
    if (sequence != r->sequence || !nearly_printed(mono, r->mono) || role != r->role || route != r->route ||
        nativeRule != r->nativeRule || viewID != r->viewID || windowID != r->windowID ||
        source != r->source || sourceObserved != r->sourceObserved) return 0;
    const char *owner = strstr(text, "owners=");
    const char *ownerEnd = strstr(text, " ownerFlags=");
    if (!owner || !ownerEnd) return 0;
    owner += strlen("owners=");
    for (unsigned i = 0; i < r->ownerCount && i < D30_OWNER_MAX; ++i) {
        size_t len = strlen(r->owners[i]);
        if ((size_t)(ownerEnd - owner) < len || memcmp(owner, r->owners[i], len) != 0) return 0;
        owner += len; ++ownersSeen;
        if (i + 1 < r->ownerCount && i + 1 < D30_OWNER_MAX) {
            if (owner >= ownerEnd || *owner != '>') return 0;
            ++owner;
        }
    }
    if (owner != ownerEnd || ownersSeen != r->ownerCount) return 0;
    if (sscanf(ownerEnd, " ownerFlags=%u/%u/%u", &ownerTruncated,&ownerCycle,&sourceError) != 3 ||
        ownerTruncated != r->ownerTruncated || ownerCycle != r->ownerCycle || sourceError != r->sourceError) return 0;
    if (!verify_view_data(text, " before={", &r->before) ||
        !verify_view_data(text, " after={", &r->after) ||
        !verify_view_data(text, " parent={", &r->parent)) return 0;
    double rects[8];
    if (sscanf(strstr(text, " proposal="), " proposal=%lf,%lf,%lf,%lf outgoing=%lf,%lf,%lf,%lf",
        &rects[0],&rects[1],&rects[2],&rects[3],&rects[4],&rects[5],&rects[6],&rects[7]) != 8) return 0;
    const double er[8] = {r->proposal.x,r->proposal.y,r->proposal.w,r->proposal.h,
        r->outgoing.x,r->outgoing.y,r->outgoing.w,r->outgoing.h};
    for (unsigned i = 0; i < 8; ++i) if (!nearly_printed(rects[i], er[i])) return 0;
    if (sscanf(strstr(text, "bars="), "bars=%u/%u", &bars, &barOverflow) != 2 ||
        bars != r->barCount || barOverflow != r->barOverflow) return 0;
    for (unsigned i = 0; i < r->barCount && i < 3; ++i) {
        char marker[32]; unsigned gotIndex, gotRule;
        snprintf(marker, sizeof(marker), "bar%u(", i);
        const char *bp = strstr(text, marker);
        if (!bp || sscanf(bp, "bar%u(rule%u,value=", &gotIndex, &gotRule) != 2 ||
            gotIndex != i || gotRule != r->bars[i].rule) return 0;
        if (r->bars[i].valueKnown) {
            double value;
            if (sscanf(bp, "bar%*u(rule%*u,value=%lf)", &value) != 1 ||
                !nearly_printed(value, r->bars[i].value)) return 0;
        } else if (!strstr(bp, "value=?)=")) return 0;
        snprintf(marker, sizeof(marker), "bar%u(", i);
        const char *view = strstr(bp, ")=");
        if (!view || !verify_view_data(view + 2, "{", &r->bars[i].view)) return 0;
    }
    const char *stat = strstr(text, "nodes=");
    if (!stat || sscanf(stat,
        "nodes=%u scanned=%u scanFlags=%u/%u/%u anchor=%u winChanged=%u readError=%u sliderClass=%u moreViewClass=%u geometryOnly=%u",
        &nodes,&scanned,&scanTruncated,&scanCycle,&scanError,&anchor,&windowChanged,&readError,
        &sliderKnown,&entryKnown,&geometryOnly) != 11 || nodes != r->nodeCount || scanned != r->scanned ||
        scanTruncated != r->scanTruncated || scanCycle != r->scanCycle || scanError != r->scanError ||
        anchor != r->anchorPresent || windowChanged != r->windowChanged || readError != r->readError ||
        sliderKnown != r->sliderKnown || entryKnown != r->entryKnown || geometryOnly != r->geometryOnly) return 0;
    for (unsigned i = 0; i < r->nodeCount && i < D30_NODE_MAX; ++i) {
        char marker[32]; snprintf(marker, sizeof(marker), "candidate%u={", i);
        if (!verify_view_data(text, marker, &r->nodes[i])) return 0;
    }
    char sliderClass[D30_CLASS_CAP + 1] = {0};
    if (sscanf(strstr(text, "sliderState="), "sliderState=%u/%u/%80s changed=%u guideReached=%u flags=%u",
        &sliderPresent,&sliderIsView,sliderClass,&frameChanged,&guideReached,&flags) != 6 ||
        sliderPresent != r->sliderPresent || sliderIsView != r->sliderIsView ||
        strcmp(sliderClass, r->sliderClass) != 0 || frameChanged != r->frameChanged ||
        guideReached != r->guideReached || flags != r->branchFlags) return 0;
    return 1;
}

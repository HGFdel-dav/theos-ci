#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <math.h>
#include "DYYYPlaybackLayoutDiagnosticCore.h"

static unsigned g_checks;
#define CHECK(expr) do { \
    ++g_checks; \
    if (!(expr)) { \
        fprintf(stderr, "FAIL %s:%d: %s\n", __func__, __LINE__, #expr); \
        return 0; \
    } \
} while (0)

static int test_budget_total_and_refund(void) {
    D30Budget b = {0};
    CHECK(!D30Reserve(&b, 0));
    CHECK(!D30Reserve(&b, 8));
    CHECK(b.total == 0 && b.pending == 0);
    for (unsigned i = 0; i < 64; ++i) {
        unsigned role = (i % 7) + 1;
        CHECK(D30Reserve(&b, role));
        CHECK(b.pending == 1);
        D30Release(&b);
        CHECK(b.pending == 0);
    }
    CHECK(b.total == 64);
    for (unsigned role = 1; role <= 7; ++role) CHECK(b.roles[role] == (role == 1 ? 10u : 9u));
    CHECK(!D30Reserve(&b, 1));
    CHECK(!D30Reserve(&b, 8));
    CHECK(b.total == 64 && b.roles[1] == 10 && b.pending == 0);
    CHECK(!D30Reserve(&b, UINT32_MAX));
    CHECK(b.total == 64 && b.pending == 0);
    return 1;
}

static int test_budget_role_limit(void) {
    D30Budget b = {0};
    for (unsigned i = 0; i < 24; ++i) {
        CHECK(D30Reserve(&b, 4));
        D30Release(&b);
    }
    CHECK(b.total == 24 && b.roles[4] == 24 && b.pending == 0);
    CHECK(!D30Reserve(&b, 4));
    CHECK(b.total == 24 && b.roles[4] == 24 && b.pending == 0);
    CHECK(D30Reserve(&b, 5));
    CHECK(b.total == 25 && b.roles[5] == 1 && b.pending == 1);
    D30Release(&b);
    return 1;
}

static int test_budget_pending_limit(void) {
    D30Budget b = {0};
    CHECK(D30Reserve(&b, 1));
    CHECK(D30Reserve(&b, 2));
    CHECK(b.total == 2 && b.pending == 2);
    CHECK(!D30Reserve(&b, 3));
    CHECK(b.total == 2 && b.roles[3] == 0 && b.pending == 2);
    D30Release(&b);
    CHECK(b.pending == 1);
    CHECK(D30Reserve(&b, 3));
    CHECK(b.total == 3 && b.roles[3] == 1 && b.pending == 2);
    D30Release(&b);
    D30Release(&b);
    CHECK(b.pending == 0 && b.total == 3);
    return 1;
}

static int test_rect_boundaries(void) {
    D30Rect r = D30MakeRect(1.0e7, -1.0e7, 1.0e7, 1.0e7);
    CHECK(r.valid == 1 && r.x == 1.0e7 && r.y == -1.0e7);
    CHECK(r.w == 1.0e7 && r.h == 1.0e7);
    r = D30MakeRect(-1.0e7, 1.0e7, 0, 0);
    CHECK(r.valid == 1 && r.w == 0 && r.h == 0);
    CHECK(D30MakeRect(1.0e7 + 1, 0, 1, 1).valid == 0);
    CHECK(D30MakeRect(-1.0e7 - 1, 0, 1, 1).valid == 0);
    CHECK(D30MakeRect(0, 1.0e7 + 1, 1, 1).valid == 0);
    CHECK(D30MakeRect(0, -1.0e7 - 1, 1, 1).valid == 0);
    CHECK(D30MakeRect(0, 0, -0.01, 1).valid == 0);
    CHECK(D30MakeRect(0, 0, 1, -0.01).valid == 0);
    CHECK(D30MakeRect(0, 0, 1.0e7 + 1, 1).valid == 0);
    CHECK(D30MakeRect(0, 0, 1, 1.0e7 + 1).valid == 0);
    CHECK(D30MakeRect(NAN, 0, 1, 1).valid == 0);
    CHECK(D30MakeRect(0, INFINITY, 1, 1).valid == 0);
    CHECK(D30MakeRect(0, 0, NAN, 1).valid == 0);
    CHECK(D30MakeRect(0, 0, 1, -INFINITY).valid == 0);
    r = D30MakeRect(NAN, 0, 1, 1);
    CHECK(r.valid == 0 && r.x == 0 && r.y == 0 && r.w == 0 && r.h == 0);
    return 1;
}

static int test_class_sanitization(void) {
    char out[128];
    memset(out, 'Q', sizeof(out));
    D30Class(out, "Bad-Class name/with#symbols$");
    CHECK(strcmp(out, "Bad_Class_name_with_symbols$") == 0);
    D30Class(out, "Keep_underscore.dot$42");
    CHECK(strcmp(out, "Keep_underscore.dot$42") == 0);
    char long_name[141];
    memset(long_name, 'A', sizeof(long_name) - 1);
    long_name[sizeof(long_name) - 1] = 0;
    memset(out, 'Q', sizeof(out));
    D30Class(out, long_name);
    CHECK(strlen(out) == D30_CLASS_CAP && out[D30_CLASS_CAP] == 0);
    for (unsigned i = 0; i < D30_CLASS_CAP; ++i) CHECK(out[i] == 'A');
    CHECK(out[D30_CLASS_CAP + 1] == 'Q');
    D30Class(out, NULL);
    CHECK(out[0] == 0);
    return 1;
}

static D30View make_view(const char *name, unsigned seed) {
    D30View v;
    memset(&v, 0, sizeof(v));
    D30Class(v.cls, name);
    v.local = D30MakeRect(seed + 0.1, seed + 0.2, seed + 10.3, seed + 20.4);
    v.bounds = D30MakeRect(seed + 1.1, seed + 2.2, seed + 30.3, seed + 40.4);
    v.window = D30MakeRect(seed + 3.1, seed + 4.2, seed + 50.3, seed + 60.4);
    v.present = seed % 2;
    v.hidden = (seed + 1) % 2;
    v.alphaKnown = 1;
    v.alphaVisible = seed % 2;
    v.kind = seed + 5;
    v.node = seed + 6;
    v.parent = seed + 7;
    v.depth = seed % 5;
    v.error = seed % 3;
    return v;
}

static int has(const char *text, const char *fragment) {
    return strstr(text, fragment) != NULL;
}

#include "format_parser.inc"

static void fill_max_class(char *out, char c) {
    memset(out, c, D30_CLASS_CAP);
    out[D30_CLASS_CAP] = 0;
}

static int test_full_record_format(void) {
    D30Record r;
    memset(&r, 0, sizeof(r));
    r.sequence = UINT64_C(1234567890123);
    r.mono = 9876.543;
    r.role = 7; r.route = 27; r.nativeRule = 9; r.viewID = 101; r.windowID = 202;
    r.source = 11; r.sourceObserved = 1;
    r.ownerCount = D30_OWNER_MAX; r.ownerTruncated = 1; r.ownerCycle = 2; r.sourceError = 3;
    for (unsigned i = 0; i < D30_OWNER_MAX; ++i) {
        char name[40]; snprintf(name, sizeof(name), "Owner_%u.Class", i);
        D30Class(r.owners[i], name);
    }
    r.before = make_view("Before.Class", 1);
    r.after = make_view("After.Class", 2);
    r.parent = make_view("Parent.Class", 3);
    r.proposal = D30MakeRect(-11.25, 22.5, 333.75, 44.125);
    r.outgoing = D30MakeRect(55.5, -66.25, 777.75, 88.875);
    r.barCount = 3; r.barOverflow = 4;
    for (unsigned i = 0; i < 3; ++i) {
        r.bars[i].view = make_view(i == 0 ? "BarZero" : i == 1 ? "BarOne" : "BarTwo", 10 + i);
        r.bars[i].rule = i + 1;
        r.bars[i].valueKnown = (i != 1);
        r.bars[i].value = 12.5 + i;
    }
    r.nodeCount = D30_NODE_MAX; r.scanned = 32;
    r.scanTruncated = 1; r.scanCycle = 2; r.scanError = 3; r.anchorPresent = 1;
    r.windowChanged = 1; r.readError = 2;
    r.sliderKnown = 1; r.entryKnown = 2; r.geometryOnly = 3;
    r.sliderPresent = 1; r.sliderIsView = 1; r.frameChanged = 1; r.guideReached = 1;
    r.branchFlags = 31;
    D30Class(r.sliderClass, "Slider.Class");
    for (unsigned i = 0; i < D30_NODE_MAX; ++i) {
        char name[40]; snprintf(name, sizeof(name), "Candidate_%u.View", i);
        r.nodes[i] = make_view(name, 20 + i);
    }

    char out[D30_LINE_CAP];
    memset(out, 0xA5, sizeof(out));
    size_t n = D30Format(&r, out, sizeof(out));
    CHECK(n > 0 && n < D30_LINE_CAP);
    CHECK(strlen(out) == n && out[n] == 0);
    CHECK(verify_full_record_data(&r,out));
    CHECK(has(out, "owners=Owner_0.Class>Owner_1.Class>Owner_2.Class>Owner_3.Class>Owner_4.Class>Owner_5.Class>Owner_6.Class>Owner_7.Class ownerFlags=1/2/3"));
    CHECK(has(out, "before={Before.Class,p1,h0,a1/1,k6,n7/8,d1,e1,l=1.10,1.20,11.30,21.40"));
    CHECK(has(out, " after={After.Class,p0,h1,a1/0,k7,n8/9,d2,e2,l=2.10,2.20,12.30,22.40"));
    CHECK(has(out, " parent={Parent.Class,p1,h0,a1/1,k8,n9/10,d3,e0,l=3.10,3.20,13.30,23.40"));
    CHECK(has(out, " proposal=-11.25,22.50,333.75,44.12 outgoing=55.50,-66.25,777.75,88.88"));
    CHECK(has(out, "bars=3/4 bar0(rule1,value=12.50)={BarZero"));
    CHECK(has(out, "bar1(rule2,value=?)={BarOne"));
    CHECK(has(out, "bar2(rule3,value=14.50)={BarTwo"));
    CHECK(has(out, "nodes=8 scanned=32 scanFlags=1/2/3 anchor=1 winChanged=1 readError=2 sliderClass=1 moreViewClass=2 geometryOnly=3"));
    CHECK(has(out, "candidate-links=unverified candidate0={Candidate_0.View"));
    CHECK(has(out, "candidate7={Candidate_7.View"));
    CHECK(has(out, "bounded=partial-unknown sliderState=1/1/Slider.Class changed=1 guideReached=1 flags=31"));

    /* Every exposed record field should affect the formatter, not a cache key. */
    char baseline[D30_LINE_CAP], variant[D30_LINE_CAP];
    D30Record changed = r;
    CHECK(D30Format(&r, baseline, sizeof(baseline)) == n);
    changed = r; changed.ownerTruncated++;
    CHECK(D30Format(&changed, variant, sizeof(variant)) > 0 && strcmp(baseline, variant) != 0);
    changed = r; changed.before.local = D30MakeRect(9, 8, 7, 6);
    CHECK(D30Format(&changed, variant, sizeof(variant)) > 0 && strcmp(baseline, variant) != 0);
    changed = r; changed.nodes[7].hidden++;
    CHECK(D30Format(&changed, variant, sizeof(variant)) > 0 && strcmp(baseline, variant) != 0);
    changed = r; changed.sliderClass[0] = 'X';
    CHECK(D30Format(&changed, variant, sizeof(variant)) > 0 && strcmp(baseline, variant) != 0);
    changed = r; changed.geometryOnly++;
    CHECK(D30Format(&changed, variant, sizeof(variant)) > 0 && strcmp(baseline, variant) != 0);
    return 1;
}

static int test_formatter_buffer_contract(void) {
    D30Record r;
    memset(&r, 0, sizeof(r));
    r.role = 1; r.anchorPresent = 1;
    char full[D30_LINE_CAP];
    size_t required = D30Format(&r, full, sizeof(full));
    CHECK(required > 0 && required < D30_LINE_CAP);
    char small[D30_LINE_CAP];
    memset(small, 'Z', sizeof(small));
    CHECK(D30Format(&r, small, required) == 0);
    CHECK(small[0] == 0);
    CHECK((unsigned char)small[required] == 'Z');
    char exact[D30_LINE_CAP];
    CHECK(D30Format(&r, exact, required + 1) == required);
    CHECK(strlen(exact) == required);
    CHECK(D30Format(&r, NULL, 12) == 0);
    CHECK(D30Format(&r, exact, 0) == 0);
    CHECK(D30_LINE_CAP == 8192);
    return 1;
}

static D30Record maximum_record(void) {
    D30Record r;
    memset(&r, 0, sizeof(r));
    r.sequence = UINT64_MAX; r.mono = 123456789.125;
    r.role = 7; r.route = 27; r.nativeRule = 8;
    r.viewID = UINT32_MAX; r.windowID = UINT32_MAX - 1;
    r.source = 12; r.sourceObserved = 1;
    r.ownerCount = 8; r.ownerTruncated = 1; r.ownerCycle = 1; r.sourceError = 1;
    for (unsigned i = 0; i < 8; ++i) fill_max_class(r.owners[i], (char)('A' + i));
    D30View *views[14] = {&r.before, &r.after, &r.parent, &r.bars[0].view,
        &r.bars[1].view, &r.bars[2].view, &r.nodes[0], &r.nodes[1], &r.nodes[2],
        &r.nodes[3], &r.nodes[4], &r.nodes[5], &r.nodes[6], &r.nodes[7]};
    for (unsigned i = 0; i < 14; ++i) {
        *views[i] = make_view("unused", i + 1);
        fill_max_class(views[i]->cls, (char)('a' + i));
        views[i]->local = D30MakeRect(-1e7, -1e7, 1e7, 1e7);
        views[i]->bounds = D30MakeRect(1e7, -1e7, 1e7, 1e7);
        views[i]->window = D30MakeRect(-1e7, 1e7, 1e7, 1e7);
    }
    r.proposal = D30MakeRect(-1e7, -1e7, 1e7, 1e7);
    r.outgoing = D30MakeRect(1e7, 1e7, 1e7, 1e7);
    r.barCount = 3; r.barOverflow = 1;
    for (unsigned i = 0; i < 3; ++i) {
        r.bars[i].rule = i + 1; r.bars[i].valueKnown = 1;
        r.bars[i].value = 1e7 - i * 0.25;
    }
    r.nodeCount = 8; r.scanned = 32;
    r.scanTruncated = 1; r.scanCycle = 1; r.scanError = 1; r.anchorPresent = 1;
    r.windowChanged = 1; r.readError = 1;
    r.sliderKnown = 1; r.entryKnown = 1; r.geometryOnly = 1;
    r.sliderPresent = 1; r.sliderIsView = 1; r.frameChanged = 1; r.guideReached = 1;
    r.branchFlags = 31;
    fill_max_class(r.sliderClass, 'S');
    return r;
}

static int test_maximum_record(void) {
    D30Record r = maximum_record();
    struct { unsigned char pre[16]; char out[8192]; unsigned char post[16]; } box;
    memset(&box, 0xA5, sizeof(box));
    size_t n = D30Format(&r, box.out, sizeof(box.out));
    CHECK(n > 0 && n < 8192 && n == strlen(box.out));
    for (unsigned i = 0; i < 16; ++i) CHECK(box.pre[i] == 0xA5 && box.post[i] == 0xA5);
    printf("METRIC maximum_record_bytes=%zu capacity=8192\n", n);
    /* Exercise every failing capacity, not just one representative small buffer. */
    for (size_t cap = 1; cap <= n; ++cap) {
        memset(box.out, 0xA5, sizeof(box.out));
        CHECK(D30Format(&r, box.out, cap) == 0);
        CHECK(box.out[0] == 0);
        CHECK((unsigned char)box.out[cap] == 0xA5);
    }
    CHECK(D30Format(&r, box.out, n + 1) == n);
    CHECK(box.out[n] == 0);
    return 1;
}

static int test_bound_classification(void) {
    D30Record r = {0}; char out[8192];
    CHECK(D30Format(&r, out, sizeof(out)) > 0 && has(out, "bounded=root-unresolved"));
    r.anchorPresent = 1;
    CHECK(D30Format(&r, out, sizeof(out)) > 0 && has(out, "bounded=no-candidate-in-bound"));
    r.nodeCount = 1;
    CHECK(D30Format(&r, out, sizeof(out)) > 0 && has(out, "bounded=candidates-unverified"));
    r.scanCycle = 1;
    CHECK(D30Format(&r, out, sizeof(out)) > 0 && has(out, "bounded=partial-unknown"));
    r.scanCycle = 0; r.scanError = 1;
    CHECK(D30Format(&r, out, sizeof(out)) > 0 && has(out, "bounded=partial-unknown"));
    r.scanError = 0; r.scanTruncated = 1;
    CHECK(D30Format(&r, out, sizeof(out)) > 0 && has(out, "bounded=partial-unknown"));
    return 1;
}

int main(int argc, char **argv) {
    if (argc == 2 && strcmp(argv[1], "--dump-maximum") == 0) {
        D30Record r = maximum_record(); char out[8192];
        size_t n = D30Format(&r, out, sizeof(out));
        if (!n) return 2;
        return fwrite(out, 1, n, stdout) == n ? 0 : 3;
    }
    int (*tests[])(void) = {
        test_budget_total_and_refund,
        test_budget_role_limit,
        test_budget_pending_limit,
        test_rect_boundaries,
        test_class_sanitization,
        test_full_record_format,
        test_formatter_buffer_contract,
        test_maximum_record,
        test_bound_classification
    };
    const char *names[] = {"budget_total_and_refund", "budget_role_limit", "budget_pending_limit",
        "rect_boundaries", "class_sanitization", "full_record_format", "formatter_buffer_contract",
        "maximum_record", "bound_classification"};
    for (unsigned i = 0; i < sizeof(tests) / sizeof(tests[0]); ++i) {
        if (!tests[i]()) return 1;
        printf("PASS %s\n", names[i]);
    }
    printf("PASS checks=%u\n", g_checks);
    return 0;
}

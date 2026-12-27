// Simulator-only subset of Survey.m. Ordinals in __swift5_proto, zero based.
// Never use the file-based pick loader here. An empty list means "all" there.
static int library_selection(void) {
    static const uint32_t ids328[] = {
#include "Library328.inc"
    };
    static const uint32_t ids342[] = {
#include "Library342.inc"
    };
    const char *v = getenv("CC_SURVEY_LIBRARY");
    if (!v || g_phases != (1u << 3) || g_limit || !g_verbose || !g_aconf ||
        g_nunits || g_npick || getenv("CC_SURVEY_PICK")) return 0;
    const uint32_t *ids;
    unsigned n, total;
    if (!strcmp(v, "328")) {
        ids = ids328; n = sizeof ids328 / sizeof *ids328; total = 112561;
        if (n != 226) return 0;
    } else if (!strcmp(v, "342")) {
        ids = ids342; n = sizeof ids342 / sizeof *ids342; total = 114067;
        if (n != 231) return 0;
    } else return 0;
    int app = -1;
    for (int i = 0; i < g_nlaunch; i++) {
        if (strcmp(g_app[i].rel, "Frameworks/ChatGPT.framework/ChatGPT")) continue;
        if (app >= 0 || strcmp(g_app[i].tag, "ChatGPT") ||
            g_app[i].nproto != total || !g_app[i].proto) return 0;
        app = i;
    }
    if (app < 0 || !n || n > MAX_PICK) return 0;
    g_pick = calloc(n, sizeof *g_pick);
    if (!g_pick) return 0;
    for (unsigned i = 0; i < n; i++) {
        if (ids[i] >= total || (i && ids[i] <= ids[i-1])) return 0;
        g_pick[i] = (Pick){'3', "ChatGPT", ids[i]};
    }
    g_npick = (int)n;
    g_units[g_nunits++] = (Unit){3, app, total};
    return 1;
}

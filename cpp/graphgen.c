#include <ctype.h>
#include <errno.h>
#include <inttypes.h>
#include <limits.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <direct.h>

#define MAKE_DIR(path) _mkdir(path)

#define DEFAULT_PREFIX "../graphs/graph"
#define INF UINT64_MAX

typedef struct { uint32_t u, v, w; } Edge;
typedef struct { Edge *edges; size_t count, cap; uint32_t n, max_w; } Graph;
typedef struct { uint64_t dist; uint32_t v; } Node;
typedef struct { Node *data; size_t count, cap; } Heap;

static void fail(const char *message) {
    fprintf(stderr, "Error: %s\n", message);
    exit(EXIT_FAILURE);
}

static void *grow(void *data, size_t *cap, size_t element_size) {
    size_t new_cap = *cap ? *cap * 2 : 128;
    if (new_cap <= *cap || new_cap > SIZE_MAX / element_size) fail("Too much data");
    void *p = realloc(data, new_cap * element_size);
    if (!p) fail("Out of memory");
    *cap = new_cap;
    return p;
}

static uint32_t number(const char *text) {
    char *end;
    errno = 0;
    unsigned long long value = strtoull(text, &end, 10);
    if (errno || end == text || *end || value > UINT32_MAX) fail("Invalid number");
    return (uint32_t)value;
}

static int bits(uint64_t value) {
    int n = 0;
    do { n++; value >>= 1; } while (value);
    return n;
}

static uint32_t rng = 42;
static uint32_t random32(void) {
    rng ^= rng << 13;
    rng ^= rng >> 17;
    rng ^= rng << 5;
    return rng;
}
static uint32_t random_below(uint32_t limit) { return random32() % limit; }
static uint32_t random_weight(uint32_t lo, uint32_t hi) {
    return lo + random_below(hi - lo + 1);
}

static void add_edge(Graph *g, uint32_t u, uint32_t v, uint32_t w, int directed) {
    if (u >= g->n || v >= g->n || !w) fail("Invalid edge");
    for (int copy = 0; copy < (directed ? 1 : 2); copy++) {
        if (g->count == g->cap)
            g->edges = grow(g->edges, &g->cap, sizeof(*g->edges));
        g->edges[g->count++] = (Edge){u, v, w};
        uint32_t temp = u; u = v; v = temp;
    }
    if (w > g->max_w) g->max_w = w;
}

static void heap_push(Heap *h, uint64_t dist, uint32_t v) {
    if (h->count == h->cap)
        h->data = grow(h->data, &h->cap, sizeof(*h->data));
    size_t i = h->count++;
    while (i && h->data[(i - 1) / 2].dist > dist) {
        h->data[i] = h->data[(i - 1) / 2];
        i = (i - 1) / 2;
    }
    h->data[i] = (Node){dist, v};
}

static Node heap_pop(Heap *h) {
    Node first = h->data[0], last = h->data[--h->count];
    if (!h->count) return first;
    size_t i = 0;
    while (2 * i + 1 < h->count) {
        size_t child = 2 * i + 1;
        if (child + 1 < h->count && h->data[child + 1].dist < h->data[child].dist)
            child++;
        if (last.dist <= h->data[child].dist) break;
        h->data[i] = h->data[child];
        i = child;
    }
    h->data[i] = last;
    return first;
}

static void dijkstra(const Graph *g, const int *head, const int *next,
                     uint32_t source, uint64_t *dist, Heap *heap) {
    for (uint32_t i = 0; i < g->n; i++) dist[i] = INF;
    heap->count = 0;
    dist[source] = 0;
    heap_push(heap, 0, source);
    while (heap->count) {
        Node current = heap_pop(heap);
        if (current.dist != dist[current.v]) continue;
        for (int e = head[current.v]; e != -1; e = next[e]) {
            Edge a = g->edges[e];
            if (current.dist > INF - a.w) fail("Distance overflow");
            uint64_t new_dist = current.dist + a.w;
            if (new_dist < dist[a.v]) {
                dist[a.v] = new_dist;
                heap_push(heap, new_dist, a.v);
            }
        }
    }
}

static FILE *output_file(const char *prefix, const char *suffix) {
    char path[1024];
    int n = snprintf(path, sizeof(path), "%s%s", prefix, suffix);
    if (n < 0 || (size_t)n >= sizeof(path)) fail("Output path too long");
    for (char *p = path + 1; *p; p++) {
        if (*p != '/'
#ifdef _WIN32
            && *p != '\\'
#endif
        ) continue;
        if (p == path + 2 && path[1] == ':') continue;
        char separator = *p;
        *p = '\0';
        if (MAKE_DIR(path) && errno != EEXIST) { perror(path); exit(EXIT_FAILURE); }
        *p = separator;
    }
    FILE *file = fopen(path, "w");
    if (!file) { perror(path); exit(EXIT_FAILURE); }
    return file;
}

static void import_edges(Graph *g, const char *path, int directed, int one_based,
                         uint32_t min_w, uint32_t max_w) {
    FILE *file = fopen(path, "r");
    if (!file) { perror(path); exit(EXIT_FAILURE); }
    char line[4096];
    while (fgets(line, sizeof(line), file)) {
        if (!strchr(line, '\n') && !feof(file)) fail("Input line too long");
        for (char *p = line; *p; p++) if (*p == ',') *p = ' ';
        char *comment = strchr(line, '#');
        if (comment) *comment = '\0';
        char *p = line;
        while (isspace((unsigned char)*p)) p++;
        if (!*p) continue;

        unsigned long long u, v, w = 0;
        char extra;
        int fields = sscanf(p, "%llu %llu %llu %c", &u, &v, &w, &extra);
        if (fields < 2 || fields > 3) fail("Invalid input edge format");
        if (one_based) {
            if (!u || !v) fail("One-based vertex cannot be zero");
            u--; v--;
        }
        if (u >= g->n || v >= g->n || (fields == 3 && (!w || w > UINT32_MAX)))
            fail("Invalid input edge");
        add_edge(g, (uint32_t)u, (uint32_t)v,
                 fields == 3 ? (uint32_t)w : random_weight(min_w, max_w), directed);
    }
    if (ferror(file)) fail("Error reading input");
    fclose(file);
}

int main(int argc, char **argv) {
    if (argc < 4) {
        fprintf(stderr, "Usage: %s {grid ROWS COLS | random N EDGES | import N FILE} "
                        "[--seed N] [--min-weight N] [--max-weight N] "
                        "[--out PREFIX] [--directed] [--one-based]\n", argv[0]);
        return EXIT_FAILURE;
    }

    const char *mode = argv[1], *out = NULL;
    uint32_t seed = 42, min_w = 1, max_w = 10;
    int directed = 0, one_based = 0;
    for (int i = 4; i < argc; i++) {
        if (!strcmp(argv[i], "--directed")) directed = 1;
        else if (!strcmp(argv[i], "--one-based")) one_based = 1;
        else {
            if (++i == argc) fail("Missing option value");
            if (!strcmp(argv[i - 1], "--seed")) seed = number(argv[i]);
            else if (!strcmp(argv[i - 1], "--min-weight")) min_w = number(argv[i]);
            else if (!strcmp(argv[i - 1], "--max-weight")) max_w = number(argv[i]);
            else if (!strcmp(argv[i - 1], "--out")) out = argv[i];
            else fail("Unknown option");
        }
    }
    if (!min_w || max_w < min_w || max_w == UINT32_MAX) fail("Invalid weight range");
    if ((directed || one_based) && strcmp(mode, "import"))
        fail("--directed/--one-based require import mode");
    rng = seed ? seed : UINT32_C(0x6D2B79F5);

    Graph g = {0};
    if (!strcmp(mode, "grid")) {
        uint32_t rows = number(argv[2]), cols = number(argv[3]);
        uint64_t total = (uint64_t)rows * cols;
        if (total < 2 || total > UINT32_MAX) fail("Invalid grid size");
        g.n = (uint32_t)total;
        for (uint32_t r = 0; r < rows; r++) for (uint32_t c = 0; c < cols; c++) {
            uint32_t u = r * cols + c;
            if (c + 1 < cols) add_edge(&g, u, u + 1, random_weight(min_w, max_w), 0);
            if (r + 1 < rows) add_edge(&g, u, u + cols, random_weight(min_w, max_w), 0);
        }
    } else if (!strcmp(mode, "random")) {
        g.n = number(argv[2]);
        uint32_t requested = number(argv[3]);
        if (g.n < 2 || requested < g.n - 1 ||
            requested > (uint64_t)g.n * (g.n - 1) / 2) fail("Invalid random graph size");
        if ((uint64_t)g.n * g.n > SIZE_MAX) fail("Graph too large");
        uint8_t *seen = calloc((size_t)g.n * g.n, 1);
        if (!seen) fail("Out of memory");
        for (uint32_t v = 1; v < g.n; v++) {
            uint32_t u = random_below(v);
            add_edge(&g, u, v, random_weight(min_w, max_w), 0);
            seen[(size_t)u * g.n + v] = seen[(size_t)v * g.n + u] = 1;
        }
        for (uint32_t count = g.n - 1; count < requested; ) {
            uint32_t u = random_below(g.n), v = random_below(g.n);
            if (u == v || seen[(size_t)u * g.n + v]) continue;
            add_edge(&g, u, v, random_weight(min_w, max_w), 0);
            seen[(size_t)u * g.n + v] = seen[(size_t)v * g.n + u] = 1;
            count++;
        }
        free(seen);
    } else if (!strcmp(mode, "import")) {
        g.n = number(argv[2]);
        if (g.n < 2) fail("Graph requires at least two vertices");
        import_edges(&g, argv[3], directed, one_based, min_w, max_w);
    } else fail("Unknown graph mode");

    if (!g.count || g.count > INT_MAX) fail("Invalid number of edges");
    int vertex_bits = bits(g.n - 1);
    int weight_bits = bits(g.max_w);
    if (weight_bits < 4) weight_bits = 4;
    int edge_bits = 2 * vertex_bits + weight_bits;
    if (edge_bits > 64) fail("Edges cannot fit in 64 bits");

    int *head = malloc((size_t)g.n * sizeof(*head));
    int *next = malloc(g.count * sizeof(*next));
    uint64_t *dist = malloc((size_t)g.n * sizeof(*dist));
    if (!head || !next || !dist) fail("Out of memory");
    for (uint32_t i = 0; i < g.n; i++) head[i] = -1;
    for (size_t i = 0; i < g.count; i++) {
        next[i] = head[g.edges[i].u];
        head[g.edges[i].u] = (int)i;
    }

    Heap heap = {0};
    uint64_t max_distance = 0;
    for (uint32_t s = 0; s < g.n; s++) {
        dijkstra(&g, head, next, s, dist, &heap);
        for (uint32_t v = 0; v < g.n; v++)
            if (dist[v] != INF && dist[v] > max_distance) max_distance = dist[v];
    }
    int distance_bits = weight_bits > 8 ? weight_bits : 8;
    while (distance_bits < 63 && max_distance >= ((UINT64_C(1) << distance_bits) - 1))
        distance_bits++;
    if (distance_bits == 63 && max_distance >= ((UINT64_C(1) << 63) - 1))
        fail("Distances cannot fit in reference format");
    uint64_t infinity = (UINT64_C(1) << distance_bits) - 1;

    char default_out[256];
    if (!out) {
        snprintf(default_out, sizeof(default_out), "%s%" PRIu32, DEFAULT_PREFIX, g.n);
        out = default_out;
    }
    FILE *rom = output_file(out, ".mem");
    for (size_t i = 0; i < g.count; i++) {
        Edge e = g.edges[i];
        uint64_t packed = ((uint64_t)e.u << (vertex_bits + weight_bits)) |
                          ((uint64_t)e.v << weight_bits) | e.w;
        fprintf(rom, "%0*" PRIX64 "\n", (edge_bits + 3) / 4, packed);
    }
    if (fclose(rom)) fail("Could not close graph memory file");

    FILE *expected = output_file(out, "_expected.mem");
    for (uint32_t s = 0; s < g.n; s++) {
        dijkstra(&g, head, next, s, dist, &heap);
        for (uint32_t v = 0; v < g.n; v++)
            fprintf(expected, "%0*" PRIX64 "\n", (distance_bits + 3) / 4,
                    dist[v] == INF ? infinity : dist[v]);
    }
    if (fclose(expected)) fail("Could not close expected memory file");

    free(g.edges); free(head); free(next); free(dist); free(heap.data);
    return EXIT_SUCCESS;
}

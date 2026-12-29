/* Fastfetch avec une scène animée en caractères dans le greeting fish.
 * ANIM_SCENE=arch|saturne|trou-noir|orbe|noeud|galaxie|quasar|supernova|foret choisit la scène et
 * ANIM_STYLE=braille|blocs|barres|points|trames|ascii impose les
 * caractères (braille par défaut). Sinon les scènes défilent
 * dans un ordre aléatoire, sans répétition avant la fin du cycle.
 * Les infos de fastfetch s'affichent à côté du dessin ou en dessous selon
 * la place disponible. Le dessin continue en arrière-plan jusqu'à la
 * première commande, à Ctrl+L ou à la fermeture du terminal, sans limite
 * de temps par défaut. ANIM_DUREE permet de fixer une durée en secondes.
 * Quand la fenêtre change de taille, la mise en page est refaite, animation
 * finie ou non, jusqu'à la première commande (voir « mise en page »).
 *
 *   anim --frame 2.5 [largeur]   affiche une seule image à l'instant indiqué
 *                               (en secondes), pour essayer une scène
 */
#define _GNU_SOURCE
#include <fcntl.h>
#include <limits.h>
#include <math.h>
#include <poll.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>

#define PAD_TOP 1
#define PAD_LEFT 2
#define PAD_RIGHT 3 /* espace entre le logo et les infos */
#define WMAX 68     /* largeur maximale du dessin */
#define HMAX 34
#define FPS 30
#define DUREE 0 /* sans limite par défaut */

#define ESC "\033["

static int W = WMAX, H = HMAX;  /* dimensions du dessin en cases */

static volatile sig_atomic_t stop_flag;
static void on_signal(int s) { (void)s; stop_flag = 1; }

static double now(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec + ts.tv_nsec / 1e9;
}

/* ---- lecture de la sortie fastfetch ------------------------------------ */

static char *read_all(FILE *f) {
    size_t cap = 1 << 14, len = 0;
    char *buf = malloc(cap);
    if (!buf) return NULL;
    size_t r;
    while ((r = fread(buf + len, 1, cap - len - 1, f)) > 0) {
        len += r;
        if (cap - len < 1024) {
            char *more = realloc(buf, cap *= 2);
            if (!more) { free(buf); return NULL; }
            buf = more;
        }
    }
    buf[len] = 0;
    return buf;
}

/* Largeur affichée maximale (UTF-8 + sauts de colonne ESC[nG) et nombre de lignes. */
static void measure(const char *s, int *maxw, int *nl) {
    int col = 0;
    *maxw = 0; *nl = 0;
    for (const unsigned char *p = (const unsigned char *)s; *p;) {
        if (*p == '\n') {
            (*nl)++; col = 0; p++;
        } else if (*p == 0x1b && p[1] == '[') {
            p += 2;
            int num = 0, has = 0;
            while (*p && !((*p >= 'A' && *p <= 'Z') || (*p >= 'a' && *p <= 'z'))) {
                if (*p >= '0' && *p <= '9') { num = num * 10 + (*p - '0'); has = 1; }
                p++;
            }
            if (*p == 'G' && (has ? num : 1) - 1 > col) col = (has ? num : 1) - 1;
            if (*p) p++;
        } else {
            if ((*p & 0xC0) != 0x80 && *p != '\r') col++;
            p++;
        }
        if (col > *maxw) *maxw = col;
    }
}

static char *run(const char *cmd) {
    FILE *p = popen(cmd, "r");
    if (!p) return NULL;
    char *s = read_all(p);
    pclose(p);
    return s;
}

/* ---- couleurs ----------------------------------------------------------
 * Couleurs 24 bits calculées à partir de la palette du terminal, demandée
 * au terminal (requêtes OSC 11 et OSC 4) pour le fond et les reflets des infos.
 * Sans réponse, des valeurs par défaut. */

typedef struct { double r, g, b; } rgb;

static rgb pal_bg = { 0.07, 0.07, 0.09 };   /* fond du terminal */
static rgb pal_wb = { 0.95, 0.95, 0.97 };   /* gris clair (15) */
static int pal_known;                       /* le terminal a donné son fond */

/* "rgb:RRRR/GGGG/BBBB" (1 à 4 chiffres hexa par composante) */
static int parse_rgb(const char *s, rgb *out) {
    const char *p = strstr(s, "rgb:");
    if (!p) return 0;
    p += 4;
    double v[3];
    for (int i = 0; i < 3; i++) {
        char *end;
        unsigned long x = strtoul(p, &end, 16);
        int nd = (int)(end - p);
        if (nd < 1 || nd > 4) return 0;
        v[i] = x / (double)((1UL << (4 * nd)) - 1);
        p = end;
        if (i < 2) { if (*p != '/') return 0; p++; }
    }
    out->r = v[0]; out->g = v[1]; out->b = v[2];
    return 1;
}

/* Passe le terminal en lecture directe le temps d'une requête, puis le rend
 * comme il était. Ctrl+C attend la fin, sinon l'écho resterait coupé. */
static int raw_on(int tty, struct termios *old, sigset_t *mask) {
    if (tty < 0 || tcgetattr(tty, old) != 0) return 0;
    sigset_t block;
    sigemptyset(&block);
    sigaddset(&block, SIGINT);
    sigprocmask(SIG_BLOCK, &block, mask);
    struct termios raw = *old;
    raw.c_lflag &= ~(ICANON | ECHO);
    raw.c_cc[VMIN] = 0; raw.c_cc[VTIME] = 0;
    tcsetattr(tty, TCSANOW, &raw);
    return 1;
}
static void raw_off(int tty, const struct termios *old, const sigset_t *mask) {
    tcsetattr(tty, TCSANOW, old);
    sigprocmask(SIG_SETMASK, mask, NULL);
}
/* Des touches déjà tapées attendent : une requête les avalerait en cherchant
 * sa réponse. On y renonce, elles restent pour fish. */
static int typed(int tty) {
    struct pollfd pfd = { .fd = tty, .events = POLLIN };
    return poll(&pfd, 1, 0) > 0;
}

/* Envoie une requête OSC et lit la réponse (terminée par BEL ou ST). */
static int osc_query(int tty, const char *q, rgb *out) {
    if (typed(tty)) return 0;
    if (write(tty, q, strlen(q)) != (ssize_t)strlen(q)) return 0;
    char buf[128]; size_t n = 0;
    struct pollfd pfd = { .fd = tty, .events = POLLIN };
    double end = now() + 0.15;
    while (n < sizeof buf - 1 && now() < end) {
        if (poll(&pfd, 1, 20) <= 0) continue;
        if (read(tty, buf + n, 1) != 1) continue;
        n++;
        if (buf[n - 1] == '\a' || (n >= 2 && buf[n - 2] == 0x1b && buf[n - 1] == '\\')) break;
    }
    buf[n] = 0;
    return parse_rgb(buf, out);
}

static void query_palette(int tty) {
    struct termios old;
    sigset_t mask;
    if (!raw_on(tty, &old, &mask)) return;
    pal_known = osc_query(tty, "\033]11;?\a", &pal_bg);
    if (pal_known)
        osc_query(tty, "\033]4;15;?\a", &pal_wb);
    raw_off(tty, &old, &mask);
}

static rgb mix(rgb a, rgb b, double t) {
    return (rgb){ a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t };
}

static int to8(double v) { v = v < 0 ? 0 : v > 1 ? 1 : v; return (int)(v * 255 + 0.5); }

#define WMIN 20      /* en dessous, le dessin ne se lit plus */

static void set_size(int width) {
    W = width;
    H = width / 2;
}

/* ---- une image ----------------------------------------------------------
 * Une scène remplit d'abord une image de sous-pixels, 2 x 4 par case :
 * quel objet, quelle lumière, quelle couleur. Un style la traduit ensuite en
 * caractères. Scènes et styles sont donc indépendants.
 *   id > 0 : solide ;   id < 0 : lueur, qui se fond dans le noir ;
 *   id = 0 : rien. */

typedef struct { int id; float lum; rgb col; } sample;
typedef struct { double x, y, z; } vec;

#define SXMAX (WMAX * 2)
#define SYMAX (HMAX * 4)
static sample sub[SYMAX][SXMAX];

static char rows_buf[HMAX][WMAX * 48];
#define T_REST 3.0  /* instant de l'image fixe (tout allumé) */
static int still;       /* image finale : pas de reflets */
static void render_info(double t);

static uint32_t cch[HMAX][WMAX];    /* caractère de chaque case (Unicode) */
static rgb ccol[HMAX][WMAX];
static rgb cback[HMAX][WMAX];       /* fond de la case (r < 0 : aucun) */

static size_t scene;

static double smooth(double a, double b, double t) {
    t = (t - a) / (b - a);
    t = t < 0 ? 0 : t > 1 ? 1 : t;
    return t * t * (3 - 2 * t);
}
static double clamp01(double x) { return x < 0 ? 0 : x > 1 ? 1 : x; }
static double sq(double x) { return x * x; }
static double dot3(vec a, vec b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
static vec unit(vec a) {
    double n = 1 / sqrt(dot3(a, a) + 1e-18);
    return (vec){ a.x * n, a.y * n, a.z * n };
}
static rgb RGB(int r, int g, int b) { return (rgb){ r / 255.0, g / 255.0, b / 255.0 }; }
static rgb scale(rgb c, double k) { return (rgb){ c.r * k, c.g * k, c.b * k }; }
static double peak(rgb c) { return fmax(c.r, fmax(c.g, c.b)); }

static uint32_t hash32(uint32_t x) {
    x ^= x >> 16; x *= 0x7feb352d; x ^= x >> 15; x *= 0x846ca68b; x ^= x >> 16;
    return x;
}

/* ---- styles --------------------------------------------------------------
 * Les scènes sont pensées pour le braille ; ANIM_STYLE en impose un autre. */

enum { BRAILLE, BLOCS, BARRES, POINTS, TRAMES, ASCII, NSTYLES };
static const char *const STYLE_NAMES[NSTYLES] = {
    "braille", "blocs", "barres", "points", "trames", "ascii" };
static int style_fixed = -1;

static const uint32_t G_BARRES[] = { 0x2581, 0x2582, 0x2583, 0x2584, 0x2585, 0x2586, 0x2587, 0x2588 };
static const uint32_t G_POINTS[] = { 0xB7, 0xB7, 0x2022, 0x2022, 0x25CF };
static const uint32_t G_TRAMES[] = { 0x2591, 0x2592, 0x2593, 0x2588 };
static const uint32_t G_ASCII[] = { '.', ':', '-', '=', '+', '*', 'o', '#', '%' };
#define PICK(set, l) set[(int)(clamp01(l) * 0.999 * (sizeof set / sizeof *set))]

static unsigned dir_char(double dcol, double drow) {
    double a = fabs(atan2(drow * 2, dcol));
    if (a > M_PI / 2) a = M_PI - a;
    if (a < M_PI / 8) return '-';
    if (a > 3 * M_PI / 8) return '|';
    return (drow > 0) == (dcol > 0) ? '\\' : '/';
}

/* Trait qui suit le bord d'un solide ; 0 si la case n'a pas de bord lisible. */
static uint32_t edge_char(sample *const s[8], int id) {
    static const float RY[4] = { -1, -0.4f, 0.4f, 1 };
    double gx = 0, gy = 0;
    int cnt = 0;
    for (int k = 0; k < 8; k++) {
        if (s[k]->id != id) continue;
        cnt++;
        gx += k & 1 ? 0.75 : -0.75;
        gy += RY[k >> 1] * 0.55;
    }
    if (fabs(gx) + fabs(gy) < 0.3) return 0;
    if (fabs(gy) < 0.35 * fabs(gx)) return gx > 0 ? '(' : ')';
    unsigned c = dir_char(-gy, gx / 2);
    return c == '-' && (gy < 0 ? cnt < 4 : cnt > 4) ? (gy < 0 ? '"' : '_') : c;
}

/* Blocs : la case est coupée en quatre quarts, et le meilleur partage en deux
 * couleurs donne le caractère, l'encre et le fond. */
static void cell_blocs(sample *const s[8], int x, int y) {
    static const uint32_t Q[16] = {             /* bits : hg, hd, bg, bd */
        ' ', 0x2598, 0x259D, 0x2580, 0x2596, 0x258C, 0x259E, 0x259B,
        0x2597, 0x259A, 0x2590, 0x259C, 0x2584, 0x2599, 0x259F, 0x2588 };
    rgb q[4], under = cback[y][x].r < 0 ? pal_bg : cback[y][x];
    int full = 0;
    for (int i = 0; i < 4; i++) {
        const int a = (i >> 1) * 4 + (i & 1);
        rgb c = { 0, 0, 0 };
        int n = 0;
        for (int k = a; k <= a + 2; k += 2) {
            if (!s[k]->id) { c.r += under.r; c.g += under.g; c.b += under.b; continue; }
            rgb v = s[k]->id < 0 ? mix(under, s[k]->col, smooth(0, 0.45, s[k]->lum)) : s[k]->col;
            c.r += v.r; c.g += v.g; c.b += v.b;
            n++;
        }
        q[i] = scale(c, 0.5);
        if (n) full |= 1 << i;
    }
    if (!full) return;
    int best = full;
    if (full == 15) {                           /* deux couleurs au mieux */
        double err = 1e9;
        for (int m = 8; m < 16; m++) {
            double e = 0;
            for (int side = 0; side < 2; side++) {
                double v[3] = { 0 }, v2 = 0;
                int n = 0;
                for (int i = 0; i < 4; i++) {
                    if ((m >> i & 1) != side) continue;
                    v[0] += q[i].r; v[1] += q[i].g; v[2] += q[i].b;
                    v2 += sq(q[i].r) + sq(q[i].g) + sq(q[i].b);
                    n++;
                }
                if (n) e += v2 - (sq(v[0]) + sq(v[1]) + sq(v[2])) / n;
            }
            if (e < err - 1e-5) { err = e; best = m; }
        }
    }
    rgb a[2] = { { 0, 0, 0 }, { 0, 0, 0 } };
    int n[2] = { 0, 0 };
    for (int i = 0; i < 4; i++) {
        int k = best >> i & 1;
        a[k].r += q[i].r; a[k].g += q[i].g; a[k].b += q[i].b;
        n[k]++;
    }
    cch[y][x] = Q[best];
    ccol[y][x] = scale(a[1], 1.0 / n[1]);
    if (full == 15 && n[0]) cback[y][x] = scale(a[0], 1.0 / n[0]);
}

static void cell(int x, int y, int style, double t) {
    static const unsigned char BAYER[4][4] = {
        { 0, 8, 2, 10 }, { 12, 4, 14, 6 }, { 3, 11, 1, 9 }, { 15, 7, 13, 5 } };
    static const unsigned char DOT[8] = { 0x01, 0x08, 0x02, 0x10, 0x04, 0x20, 0x40, 0x80 };
    sample *s[8];
    int cnt = 0, top = 0, ntop = 0;
    double sum = 0, big = 0;
    rgb c = { 0, 0, 0 };
    for (int k = 0; k < 8; k++) {
        s[k] = &sub[y * 4 + (k >> 1)][x * 2 + (k & 1)];
        if (!s[k]->id) continue;
        cnt++;
        double l = s[k]->lum;
        sum += l; big = fmax(big, l);
        c.r += s[k]->col.r; c.g += s[k]->col.g; c.b += s[k]->col.b;
        if (s[k]->id > top) top = s[k]->id;
    }
    cch[y][x] = ' ';
    if (!cnt) return;
    for (int k = 0; k < 8; k++) ntop += s[k]->id == top;
    c = scale(c, 1.0 / cnt);
    /* un objet fin ne doit pas s'éteindre dans la moyenne de sa case */
    double lum = clamp01(0.6 * sum / (top > 0 ? cnt : 8) + 0.4 * big);

    /* au démarrage les cases se décodent une à une */
    uint32_t h = hash32(x * 7193u + y * 911u);
    double born = 0.15 + 0.9 * (h & 1023) / 1023.0;
    if (!still && t < born) {
        if (t > born - 0.22 && (top > 0 || lum > 0.1)) {
            cch[y][x] = 0x2800 + (hash32(h + (uint32_t)(t * 24)) & 255);
            ccol[y][x] = mix(pal_bg, c, 0.7);
        }
        return;
    }

    switch (style) {
    case BLOCS:
        cell_blocs(s, x, y);
        return;
    case BRAILLE: {
        int bits = 0, n = 0;
        rgb k1 = { 0, 0, 0 };
        for (int k = 0; k < 8; k++) {
            if (!s[k]->id) continue;
            int px = x * 2 + (k & 1), py = y * 4 + (k >> 1);
            double th = (BAYER[py & 3][px & 3] + 0.5) / 16;
            double l = s[k]->lum;
            if (s[k]->id > 0) l = 0.08 + 1.15 * pow(l, 0.85);       /* la forme se lit dans l'ombre */
            if (l <= th) continue;
            bits |= DOT[k]; n++;
            k1.r += s[k]->col.r; k1.g += s[k]->col.g; k1.b += s[k]->col.b;
        }
        if (!n) return;
        cch[y][x] = 0x2800 + bits;
        /* les points couvrent peu : leur couleur est ravivée */
        k1 = scale(k1, 1.0 / n);
        ccol[y][x] = scale(k1, fmin(1.45, 1 / fmax(peak(k1), 0.05)));
        return;
    }
    case ASCII: {
        if (lum < 0.05 && top <= 0) return;
        uint32_t e = top > 0 && ntop < 8 ? edge_char(s, top) : 0;
        cch[y][x] = e ? e : PICK(G_ASCII, lum);
        break;
    }
    default:
        if (lum < 0.06 && top <= 0) return;
        if (top > 0) lum *= 0.35 + 0.65 * cnt / 8;      /* bords plus légers */
        cch[y][x] = style == BARRES ? PICK(G_BARRES, lum * 1.12)
                  : style == POINTS ? PICK(G_POINTS, lum * 1.35) : PICK(G_TRAMES, lum * 1.1);
    }
    ccol[y][x] = scale(c, fmin(1.3, 1 / fmax(peak(c), 0.05)));
}

/* Halo : la lumière des sous-pixels, floutée, teinte le fond des cases. */
static void bloom(double force) {
    static float a[HMAX][WMAX][3], b[HMAX][WMAX][3];
    if (!pal_known) return;
    for (int y = 0; y < H; y++)
        for (int x = 0; x < W; x++) {
            float v[3] = { 0 };
            for (int k = 0; k < 8; k++) {
                const sample *s = &sub[y * 4 + (k >> 1)][x * 2 + (k & 1)];
                if (!s->id) continue;
                v[0] += s->lum * s->col.r; v[1] += s->lum * s->col.g; v[2] += s->lum * s->col.b;
            }
            for (int i = 0; i < 3; i++) a[y][x][i] = v[i] / 8;
        }
    for (int pass = 0; pass < 2; pass++) {
        for (int y = 0; y < H; y++)
            for (int x = 0; x < W; x++)
                for (int i = 0; i < 3; i++) {
                    float v = 0;
                    for (int d = -4; d <= 4; d++) if (x + d >= 0 && x + d < W) v += a[y][x + d][i] * (5 - abs(d));
                    b[y][x][i] = v / 25;
                }
        for (int y = 0; y < H; y++)
            for (int x = 0; x < W; x++)
                for (int i = 0; i < 3; i++) {
                    float v = 0;
                    for (int d = -2; d <= 2; d++) if (y + d >= 0 && y + d < H) v += b[y + d][x][i] * (3 - abs(d));
                    a[y][x][i] = v / 9;
                }
    }
    for (int y = 0; y < H; y++)
        for (int x = 0; x < W; x++) {
            double u = fabs((x + 0.5) * 2 / W - 1), v = fabs((y + 0.5) * 2 / H - 1);
            double k = force * (1 - smooth(0.72, 1.0, fmax(u, v)));
            if (k * (a[y][x][0] + a[y][x][1] + a[y][x][2]) < 0.012) continue;
            cback[y][x] = (rgb){ pal_bg.r + k * a[y][x][0], pal_bg.g + k * a[y][x][1], pal_bg.b + k * a[y][x][2] };
        }
}

static void clear(void) {
    memset(sub, 0, sizeof sub);
    for (int y = 0; y < H; y++)
        for (int x = 0; x < W; x++) { cch[y][x] = ' '; cback[y][x] = (rgb){ -1, -1, -1 }; }
}

/* Remplit l'image d'après une fonction qui dit ce que l'on voit en un point
 * (u, v de -1 à 1, v vers le haut). */
static void shade(sample (*view)(double u, double v)) {
    for (int y = 0; y < H * 4; y++)
        for (int x = 0; x < W * 2; x++)
            sub[y][x] = view((x + 0.5) / W - 1, 1 - (y + 0.5) / (H * 2));
}

/* Pose une petite sphère éclairée (ou un simple point si rad est nul). */
static void disc(double u, double v, double rad, rgb c, double lum, int over) {
    double cx = (u + 1) * W, cy = (1 - v) * H * 2, r = fmax(rad * W, 0.5);
    for (int y = (int)floor(cy - r); y <= (int)(cy + r); y++)
        for (int x = (int)floor(cx - r); x <= (int)(cx + r); x++) {
            if (x < 0 || y < 0 || x >= W * 2 || y >= H * 4 || (!over && sub[y][x].id)) continue;
            double dx = (x + 0.5 - cx) / r, dy = (y + 0.5 - cy) / r, d = dx * dx + dy * dy;
            if (r > 0.8 && d > 1) continue;
            double l = r > 1.6 ? clamp01(0.3 - 0.6 * dx - 0.5 * dy + 0.5 * sqrt(fmax(0, 1 - d))) : 1;
            sub[y][x] = (sample){ -1, (float)(lum * l), mix(pal_bg, c, 0.25 + 0.75 * l * lum) };
        }
}

/* Couleur d'une matière sous une lumière l : l'ombre rejoint le fond du
 * terminal, au-delà de 1 la couleur sature vers le blanc. */
static rgb lit(rgb c, double l) {
    if (l > 1) return mix(c, RGB(255, 252, 244), fmin(l - 1, 0.8));
    return mix(pal_bg, c, 0.16 + 0.84 * fmax(l, 0));
}

/* Pose les étoiles dans les cases restées vides. Leur couleur suit leur
 * température : les orangées sont froides, les bleues brûlantes. */
static rgb star_color(uint32_t h) {
    static const unsigned char K[5][3] = {
        { 255, 190, 130 }, { 255, 226, 180 }, { 250, 246, 255 }, { 196, 214, 255 }, { 156, 186, 255 } };
    const unsigned char *k = K[h % 5];
    return RGB(k[0], k[1], k[2]);
}
static void star(double u, double v, uint32_t h, double t) {
    static const uint32_t G[2][3] = { { 0xB7, '+', 0x2726 }, { '.', '+', '*' } };
    int x = (int)floor((u + 1) * H), y = (int)floor((1 - v) * H / 2);
    if (x < 0 || y < 0 || x >= W || y >= H || cch[y][x] != ' ') return;
    double tw = 0.5 + 0.5 * sin(t * (0.8 + (h >> 24) / 160.0) + (h >> 16 & 63));
    int big = (h >> 8) % 6 == 0;
    cch[y][x] = G[style_fixed == ASCII][big ? (tw > 0.7 ? 2 : 1) : tw > 0.93];
    ccol[y][x] = mix(pal_bg, star_color(h >> 4), ((big ? 0.45 : 0.22) + 0.42 * tw) * smooth(0, 1.5, t));
}
static void stars(int n, uint32_t seed, double t) {
    for (int i = 0; i < n * W / WMAX; i++) {
        uint32_t h = hash32(i * 7919u + seed), g = hash32(h);
        star((g & 0xffff) / 32768.0 - 1, (g >> 16) / 32768.0 - 1, h, t);
    }
}

/* De temps en temps une étoile filante passe derrière la scène. */
static void meteor(double t) {
    double p = fmod(t + 3, 7);
    uint32_t h = hash32((uint32_t)((t + 3) / 7) * 131 + 5);
    if (still || t < 3 || p > 1.1) return;
    double u0 = (h & 1023) / 1023.0 * 1.6 - 0.4, a = 3.5 + (h >> 10 & 255) / 400.0;
    for (int i = 0; i < 60; i++) {
        double s = p * 1.9 - i * 0.009;
        if (s < 0) break;
        double f = (1 - i / 60.0) * (1 - smooth(0.6, 1.1, p));
        disc(u0 + s * cos(a), 1.02 + s * sin(a), 0, mix(RGB(90, 130, 255), RGB(255, 255, 255), f), f, 0);
    }
}

static void put_utf8(char **o, uint32_t c) {
    if (c < 0x80) *(*o)++ = (char)c;
    else if (c < 0x800) { *(*o)++ = (char)(0xC0 | c >> 6); *(*o)++ = (char)(0x80 | (c & 63)); }
    else {
        *(*o)++ = (char)(0xE0 | c >> 12);
        *(*o)++ = (char)(0x80 | (c >> 6 & 63));
        *(*o)++ = (char)(0x80 | (c & 63));
    }
}

static int pack(rgb c) { return (to8(c.r) << 16) | (to8(c.g) << 8) | to8(c.b); }
/* Une différence invisible ne vaut pas un code de couleur de plus. */
static int near(int a, int b) {
    return a >= 0 && b >= 0 && abs((a >> 16) - (b >> 16)) < 4 &&
           abs((a >> 8 & 255) - (b >> 8 & 255)) < 4 && abs((a & 255) - (b & 255)) < 4;
}

/* Écrit cch/ccol/cback dans rows_buf (couleurs SGR), puis les infos. */
static void emit(double t) {
    for (int y = 0; y < H; y++) {
        char *o = rows_buf[y];
        int fg = -1, bg = -1;
        o += sprintf(o, ESC "0m");
        for (int x = 0; x < W; x++) {
            int nb = cback[y][x].r < 0 ? -1 : pack(cback[y][x]);
            if (nb != bg && !near(nb, bg)) {
                if (nb < 0) o += sprintf(o, ESC "49m");
                else o += sprintf(o, ESC "48;2;%d;%d;%dm", nb >> 16, (nb >> 8) & 255, nb & 255);
                bg = nb;
            }
            uint32_t ch = cch[y][x];
            if (ch == ' ') { *o++ = ' '; continue; }
            int nc = pack(ccol[y][x]);
            if (nc != fg && !near(nc, fg)) {
                o += sprintf(o, ESC "38;2;%d;%d;%dm", nc >> 16, (nc >> 8) & 255, nc & 255);
                fg = nc;
            }
            put_utf8(&o, ch);
        }
        o += sprintf(o, ESC "0m");
        *o = 0;
    }
    render_info(t);
}

/* Logo Arch : le tracé officiel (Simple Icons, CC0), aplati en polygone. */
static const double ARCH[] = {
    -0.0508, 0.9496,
    -0.0906, 0.8513,
    -0.1270, 0.7611,
    -0.1620, 0.6753,
    -0.1979, 0.5900,
    -0.2366, 0.5014,
    -0.2804, 0.4057,
    -0.2503, 0.3742,
    -0.2172, 0.3412,
    -0.1801, 0.3065,
    -0.1383, 0.2702,
    -0.0908, 0.2323,
    -0.0368, 0.1928,
    -0.0955, 0.2183,
    -0.1481, 0.2438,
    -0.1951, 0.2695,
    -0.2371, 0.2954,
    -0.2745, 0.3215,
    -0.3078, 0.3478,
    -0.3743, 0.2122,
    -0.4557, 0.0527,
    -0.5555, -0.1371,
    -0.6771, -0.3633,
    -0.8241, -0.6320,
    -1.0000, -0.9496,
    -0.8549, -0.8683,
    -0.7196, -0.7980,
    -0.5928, -0.7389,
    -0.4729, -0.6908,
    -0.3585, -0.6538,
    -0.2482, -0.6278,
    -0.2625, -0.4988,
    -0.2622, -0.4893,
    -0.2522, -0.3970,
    -0.2285, -0.3154,
    -0.1930, -0.2476,
    -0.1481, -0.1966,
    -0.0958, -0.1658,
    -0.0383, -0.1582,
    0.0185, -0.1755,
    0.0691, -0.2150,
    0.1112, -0.2733,
    0.1431, -0.3469,
    0.1627, -0.4321,
    0.1682, -0.5256,
    0.1560, -0.6292,
    0.2651, -0.6556,
    0.3782, -0.6928,
    0.4967, -0.7408,
    0.6221, -0.7996,
    0.7557, -0.8692,
    0.8988, -0.9495,
    0.8701, -0.8965,
    0.8423, -0.8451,
    0.8152, -0.7951,
    0.7889, -0.7463,
    0.7633, -0.6987,
    0.7381, -0.6520,
    0.6981, -0.6201,
    0.6554, -0.5854,
    0.6075, -0.5484,
    0.5522, -0.5092,
    0.4872, -0.4683,
    0.4103, -0.4259,
    0.4652, -0.4412,
    0.5150, -0.4573,
    0.5601, -0.4741,
    0.6010, -0.4916,
    0.6381, -0.5098,
    0.6718, -0.5287,
    0.4541, -0.1196,
    0.2975, 0.1836,
    0.1854, 0.4115,
    0.1011, 0.5947,
    0.0279, 0.7639,
    -0.0507, 0.9496
};
#define NARCH ((int)(sizeof ARCH / sizeof ARCH[0] / 2))
static double sd_poly(double px, double py, const double *q, int n) {
    double d = 1e9, sg = 1;
    for (int i = 0, j = n - 1; i < n; j = i, i++) {
        double ex = q[2 * j] - q[2 * i], ey = q[2 * j + 1] - q[2 * i + 1];
        double wx = px - q[2 * i], wy = py - q[2 * i + 1];
        double h = (wx * ex + wy * ey) / (ex * ex + ey * ey);
        h = h < 0 ? 0 : h > 1 ? 1 : h;
        double bx_ = wx - ex * h, by = wy - ey * h;
        d = fmin(d, bx_ * bx_ + by * by);
        int c1 = py >= q[2 * i + 1], c2 = py < q[2 * j + 1], c3 = ex * wy > ey * wx;
        if ((c1 && c2 && c3) || (!c1 && !c2 && !c3)) sg = -sg;
    }
    return sg * sqrt(d);
}

static double noise2(double x, double y) {
    double fx = floor(x), fy = floor(y);
    uint32_t ix = (uint32_t)(int)fx, iy = (uint32_t)(int)fy;
    double a = x - fx, b = y - fy, n[4];
    for (uint32_t k = 0; k < 4; k++)
        n[k] = (hash32((ix + (k & 1)) * 0x9E3779B1u ^ (iy + (k >> 1)) * 0x85EBCA77u) & 0xffff) / 65535.0;
    a = a * a * (3 - 2 * a); b = b * b * (3 - 2 * b);
    return (n[0] + (n[1] - n[0]) * a) * (1 - b) + (n[2] + (n[3] - n[2]) * a) * b;
}

/* ---- objets en volume ----------------------------------------------------
 * Un rayon par sous-pixel avance vers l'objet par bonds, chacun de la
 * distance qui l'en sépare. La caméra est en z = CAM ; le plan z = 0 garde
 * les coordonnées u, v de l'écran. */
#define CAM 3.6

/* Reflet d'un studio imaginaire : deux longs néons et un ciel dégradé. */
static double studio(vec r) {
    return 0.75 * smooth(0.72, 0.86, r.x * 0.45 + r.y * 0.85) +
           0.45 * smooth(0.10, 0.02, fabs(r.y + 0.25 - 0.3 * r.x)) + 0.18 * (r.y + 1);
}
static vec mirror(vec d, vec n) {
    double k = 2 * dot3(d, n);
    return (vec){ d.x - k * n.x, d.y - k * n.y, d.z - k * n.z };
}
/* Irisation : la teinte tourne avec x, comme sur une bulle de savon. */
static rgb iris(double x) {
    return (rgb){ 0.55 + 0.45 * cos(2 * M_PI * x), 0.55 + 0.45 * cos(2 * M_PI * (x - 0.36)),
                  0.62 + 0.38 * cos(2 * M_PI * (x - 0.62)) };
}

/* Métal liquide : n la normale, d le regard, hue la teinte de départ. */
static sample metal(vec n, vec d, double hue, double glow) {
    static const vec L = { -0.50, 0.62, 0.60 };
    vec r = mirror(d, n);
    double dif = fmax(0, dot3(n, L)), spec = pow(fmax(0, dot3(r, L)), 22);
    double fres = pow(1 - fmin(1, fabs(dot3(n, d))), 2);
    rgb c = iris(hue + 0.55 * fres + 0.22 * n.y + 0.16 * n.x);
    double l = 0.10 + 0.46 * dif + 0.32 * studio(r) + 0.42 * fres + 0.8 * spec + glow;
    c = mix(c, RGB(255, 255, 255), clamp01(spec + 0.6 * glow));
    return (sample){ 1, (float)clamp01(l), lit(c, l * 1.15) };
}

/* ---- logo Arch -----------------------------------------------------------
 * Le logo en métal liquide : sa surface ondule, des gouttes s'y fondent et,
 * toutes les 12 s, il se ramasse en une boule puis se reforme. On passe de
 * l'un à l'autre en mélangeant leurs distances. Celle au tracé est en table. */
#define AT 200
#define AT_R 1.12
static float arch_tab[AT + 1][AT + 1];
static struct { double t, ca, sa, cb, sb, size, melt; vec c[3]; int ready; } arch;

static double arch2(double x, double y) {
    double fx = clamp01((x / AT_R + 1) / 2) * (AT - 0.01), fy = clamp01((y / AT_R + 1) / 2) * (AT - 0.01);
    int i = (int)fx, j = (int)fy;
    double a = fx - i, b = fy - j;
    return (arch_tab[j][i] * (1 - a) + arch_tab[j][i + 1] * a) * (1 - b) +
           (arch_tab[j + 1][i] * (1 - a) + arch_tab[j + 1][i + 1] * a) * b;
}
#define ARCH_Z 0.17                 /* demi-épaisseur */
static double arch3(vec p) {
    const double r = 0.10;
    double a = arch2(p.x, p.y) + r * 0.8, b = fabs(p.z) - ARCH_Z + r;
    double s = fmin(fmax(a, b), 0) + sqrt(sq(fmax(a, 0)) + sq(fmax(b, 0))) - r;
    if (arch.melt > 0) {
        double ball = sqrt(sq(p.x) + sq(p.y + 0.12) + sq(p.z)) - 0.50
                    - 0.05 * sin(p.x * 5 + arch.t * 2.1) * sin(p.y * 5 - arch.t * 1.7);
        s += (ball - s) * arch.melt;
    }
    for (int i = 0; i < 3; i++) {
        vec q = { p.x - arch.c[i].x, p.y - arch.c[i].y, p.z - arch.c[i].z };
        double g = sqrt(dot3(q, q)) - 0.085, h = fmax(0.20 - fabs(s - g), 0) / 0.20;
        s = fmin(s, g) - h * h * 0.05;
    }
    return s - 0.016 * sin(p.y * 7 - arch.t * 1.9 + 1.5 * sin(p.x * 4 + arch.t * 0.8));
}
/* écran -> repère du logo, et retour */
static vec arch_in(vec p) {
    double y = p.y * arch.cb + p.z * arch.sb, z = p.z * arch.cb - p.y * arch.sb;
    return (vec){ p.x * arch.ca - z * arch.sa, y, p.x * arch.sa + z * arch.ca };
}
static vec arch_out(vec p) {
    double x = p.x * arch.ca + p.z * arch.sa, z = p.z * arch.ca - p.x * arch.sa;
    return (vec){ x, p.y * arch.cb - z * arch.sb, z * arch.cb + p.y * arch.sb };
}
static sample view_arch(double u, double v) {
    vec dw = unit((vec){ u, v, -CAM }), d = arch_in(dw), o = arch_in((vec){ 0, 0, CAM });
    double k = 1 / arch.size;
    o = (vec){ o.x * k, o.y * k, o.z * k };
    /* entrée et sortie de la boîte qui contient le logo */
    const double box[3] = { 1.05, 1.05, 0.62 };
    const double oo[3] = { o.x, o.y, o.z }, dd[3] = { d.x, d.y, d.z };
    double t0 = 0, t1 = 1e9;
    for (int i = 0; i < 3; i++) {
        double q = 1 / (fabs(dd[i]) < 1e-9 ? 1e-9 : dd[i]);
        double a = (-box[i] - oo[i]) * q, b = (box[i] - oo[i]) * q;
        t0 = fmax(t0, fmin(a, b)); t1 = fmin(t1, fmax(a, b));
    }
    for (int i = 0; i < 56 && t0 < t1; i++) {
        vec p = { o.x + d.x * t0, o.y + d.y * t0, o.z + d.z * t0 };
        double s = arch3(p);
        if (s > 0.006) { t0 += s * 0.85; continue; }
        const double e = 0.012;
        vec n = unit((vec){ arch3((vec){ p.x + e, p.y, p.z }) - arch3((vec){ p.x - e, p.y, p.z }),
                            arch3((vec){ p.x, p.y + e, p.z }) - arch3((vec){ p.x, p.y - e, p.z }),
                            arch3((vec){ p.x, p.y, p.z + e }) - arch3((vec){ p.x, p.y, p.z - e }) });
        return metal(arch_out(n), dw, 0.52 + 0.16 * p.y + 0.08 * sin(p.y * 5 + arch.t) + arch.t * 0.035, 0.12);
    }
    return (sample){0};
}
static void render_arch(double t) {
    if (!arch.ready) {
        for (int j = 0; j <= AT; j++)
            for (int i = 0; i <= AT; i++)
                arch_tab[j][i] = (float)sd_poly((i * 2.0 / AT - 1) * AT_R, (j * 2.0 / AT - 1) * AT_R, ARCH, NARCH);
        arch.ready = 1;
    }
    double a = (1 - smooth(0, 1.9, t)) * -2.4 + 0.42 * sin((t - 1.6) * 0.6) * smooth(1.2, 3, t);
    double b = 0.12 * sin(t * 0.43);
    arch.t = t;
    arch.ca = cos(a); arch.sa = sin(a); arch.cb = cos(b); arch.sb = sin(b);
    arch.size = 0.81 * (0.15 + 0.85 * smooth(0, 1.5, t));
    /* il naît d'une boule, y retourne toutes les 12 s ; jamais sur l'image fixe */
    double k = fmod(t, 12);
    arch.melt = still ? 0 : t < 6 ? 1 - smooth(0.7, 2.4, t) : smooth(7.5, 9, k) * (1 - smooth(9.8, 11.6, k));
    for (int i = 0; i < 3; i++) {
        double f = i * 2.1, w = 0.5 + 0.13 * i;
        arch.c[i] = (vec){ 0.62 * sin(t * w + f), 0.75 * cos(t * w * 0.7 + f * 1.6), 0.34 * sin(t * w * 1.3 + f) };
    }
    shade(view_arch);
    meteor(t);
    bloom(0.30);
}

/* ---- orbe ----------------------------------------------------------------
 * Des gouttes de métal liquide qui se fondent les unes dans les autres. */
#define NB 6
static struct { double t; vec c[NB]; double r[NB]; float from[HMAX][WMAX]; } orb;

static double orb_d(vec p) {
    double d = 1e9;
    for (int i = 0; i < NB; i++) {
        vec q = { p.x - orb.c[i].x, p.y - orb.c[i].y, p.z - orb.c[i].z };
        double s = sqrt(dot3(q, q)) - orb.r[i], h = fmax(0.34 - fabs(d - s), 0) / 0.34;
        d = fmin(d, s) - h * h * 0.085;
    }
    return d;
}
static sample view_orb(double u, double v) {
    vec d = unit((vec){ u, v, -CAM });
    double B = CAM * d.z, D = B * B - (CAM * CAM - 1.4);
    if (D <= 0) return (sample){0};
    double s = orb.from[(int)((1 - v) * H / 2)][(int)((u + 1) * H)], end = -B + sqrt(D);
    if (s < 0) return (sample){0};
    for (int i = 0; i < 40 && s < end; i++) {
        vec p = { d.x * s, d.y * s, CAM + d.z * s };
        double q = orb_d(p);
        if (q > 0.006) { s += q; continue; }
        const double e = 0.01;
        vec n = unit((vec){ orb_d((vec){ p.x + e, p.y, p.z }) - q, orb_d((vec){ p.x, p.y + e, p.z }) - q,
                            orb_d((vec){ p.x, p.y, p.z + e }) - q });
        return metal(n, d, 0.62 + 0.10 * sin(p.y * 5 + orb.t) + orb.t * 0.035, 0);
    }
    return (sample){0};
}
/* Un seul rayon par case fait le gros du chemin : il s'arrête dès que l'objet
 * peut toucher la case (from < 0 : jamais), les sous-pixels partent de là. */
static void orb_approach(void) {
    const double rad = 3.4 / W;
    for (int y = 0; y < H; y++)
        for (int x = 0; x < W; x++) {
            vec d = unit((vec){ (x + 0.5) / H - 1, 1 - (y + 0.5) * 2 / H, -CAM });
            double s = CAM - 1.4, q = 1;
            for (int i = 0; i < 40 && s < CAM + 1.4; i++) {
                q = orb_d((vec){ d.x * s, d.y * s, CAM + d.z * s });
                if (q < rad * 1.2) break;
                s += q - rad;
            }
            orb.from[y][x] = s < CAM + 1.4 ? (float)s : -1;
        }
}
static void render_orb(double t) {
    double open = smooth(0.2, 2.6, t);
    orb.t = t;
    orb.c[0] = (vec){ 0, 0, 0 };
    orb.r[0] = 0.40 * (0.3 + 0.7 * smooth(0, 1.2, t)) + 0.03 * sin(t * 1.3);
    for (int i = 1; i < NB; i++) {
        double w = 0.42 + 0.11 * i, f = i * 2.4;
        double k = open * (0.47 + 0.10 * sin(t * 0.5 + f));
        orb.c[i] = (vec){ k * sin(t * w + f), k * cos(t * w * 0.83 + f * 1.7), k * 0.8 * sin(t * w * 0.61 + f * 2.3) };
        orb.r[i] = open * (0.17 + 0.05 * sin(i * 2.1 + t * 0.7));
    }
    orb_approach();
    shade(view_orb);
    bloom(0.34);
}

/* ---- noeud ---------------------------------------------------------------
 * Un noeud torique (2, 3). La surface du tube est un nuage de points calculé
 * une fois pour toutes, gonflé par des vagues qui coulent le long du tube,
 * tourné puis projeté avec un tampon de profondeur. */
#define KN 1500
#define KM 110
static struct { float x, y, z, nx, ny, nz; } knot[KN][KM];
static vec knot_t[KN];              /* direction du tube */

static vec knot_at(double s) {
    double r = 0.52 + 0.235 * cos(3 * s);
    return (vec){ r * cos(2 * s), r * sin(2 * s), 0.30 * sin(3 * s) };
}
static void render_knot(double t) {
    static float zbuf[SYMAX][SXMAX];
    static int ready;
    if (!ready) {
        for (int i = 0; i < KN; i++) {
            double s = 2 * M_PI * i / KN, e = 1e-3;
            vec c = knot_at(s), a = knot_at(s + e);
            vec T = unit((vec){ a.x - c.x, a.y - c.y, a.z - c.z });
            knot_t[i] = T;
            /* repère du tube : l'axe du tore donne une normale qui se referme */
            vec q = { c.x - 0.52 * cos(2 * s), c.y - 0.52 * sin(2 * s), c.z };
            double k = dot3(q, T);
            vec N = unit((vec){ q.x - k * T.x, q.y - k * T.y, q.z - k * T.z });
            vec B = { T.y * N.z - T.z * N.y, T.z * N.x - T.x * N.z, T.x * N.y - T.y * N.x };
            for (int j = 0; j < KM; j++) {
                double f = 2 * M_PI * j / KM, cf = cos(f), sf = sin(f), rad = 0.135;
                vec n = { N.x * cf + B.x * sf, N.y * cf + B.y * sf, N.z * cf + B.z * sf };
                knot[i][j].x = (float)(c.x + rad * n.x); knot[i][j].nx = (float)n.x;
                knot[i][j].y = (float)(c.y + rad * n.y); knot[i][j].ny = (float)n.y;
                knot[i][j].z = (float)(c.z + rad * n.z); knot[i][j].nz = (float)n.z;
            }
        }
        ready = 1;
    }
    memset(zbuf, 0, sizeof zbuf);
    double a = t * 0.55 + 2.5 * (1 - smooth(0, 2, t)), b = 0.75 * sin(t * 0.37) + 0.35, g = t * 0.21;
    double ca = cos(a), sa = sin(a), cb = cos(b), sb = sin(b), cg = cos(g), sg = sin(g);
    /* rotation : z (g), puis y (a), puis x (b) */
    float m[3][3] = {
        { (float)(ca * cg), (float)(-ca * sg), (float)sa },
        { (float)(cb * sg + sb * sa * cg), (float)(cb * cg - sb * sa * sg), (float)(-sb * ca) },
        { (float)(sb * sg - cb * sa * cg), (float)(sb * cg + cb * sa * sg), (float)(cb * ca) } };
    float size = (float)(1.0 * (0.25 + 0.75 * smooth(0, 1.6, t)));
    double drawn = smooth(0, 2.4, t) * 1.02;            /* le noeud se trace */
    for (int i = 0; i < KN * fmin(drawn, 1); i++) {
        double s = (double)i / KN;
        /* trois impulsions de lumière courent le long du tube */
        double p = s * 3 - t * 0.45, f = p - floor(p), pulse = pow(f, 7) * smooth(1, 0.93, f);
        if (drawn < 1) pulse = fmax(pulse, smooth(drawn - 0.05, drawn, s));
        double a1 = 2 * M_PI * (s * 7) - t * 1.6, a2 = 2 * M_PI * (s * 4) + t * 1.1;
        /* le renflement, et sa pente qui incline la normale */
        float swell = (float)(0.032 * sin(a1) + 0.026 * sin(a2) - 0.012);
        float slope = (float)((0.032 * 7 * cos(a1) + 0.026 * 4 * cos(a2)) / 1.25);
        vec T = knot_t[i];
        for (int j = 0; j < KM; j++) {
            float nx = knot[i][j].nx, ny = knot[i][j].ny, nz = knot[i][j].nz;
            float x = (knot[i][j].x + swell * nx) * size, y = (knot[i][j].y + swell * ny) * size;
            float z = (knot[i][j].z + swell * nz) * size, il = 1 / sqrtf(1 + slope * slope);
            nx = (nx - slope * (float)T.x) * il; ny = (ny - slope * (float)T.y) * il; nz = (nz - slope * (float)T.z) * il;
            float wz = m[2][0] * nx + m[2][1] * ny + m[2][2] * nz;
            if (wz < -0.05f) continue;
            float X = m[0][0] * x + m[0][1] * y + m[0][2] * z, Y = m[1][0] * x + m[1][1] * y + m[1][2] * z;
            float Z = m[2][0] * x + m[2][1] * y + m[2][2] * z;
            float iz = 1 / ((float)CAM - Z), k = (float)CAM * iz;
            int px = (int)((X * k + 1) * W), py = (int)((1 - Y * k) * H * 2);
            if (px < 0 || py < 0 || px >= W * 2 || py >= H * 4 || iz <= zbuf[py][px]) continue;
            zbuf[py][px] = iz;
            vec w = { m[0][0] * nx + m[0][1] * ny + m[0][2] * nz, m[1][0] * nx + m[1][1] * ny + m[1][2] * nz, wz };
            sample m1 = metal(w, unit((vec){ X, Y, Z - CAM }), s * 2 - t * 0.06 + 0.55, 0.45 * pulse);
            double depth = 0.80 + 0.5 * (Z + 0.2);
            m1.lum = (float)clamp01(m1.lum * depth);
            m1.col = mix(pal_bg, m1.col, fmin(1, depth));
            sub[py][px] = m1;
        }
    }
    /* un liseré sombre détache le brin de devant de celui de derrière */
    for (int y = 1; y < H * 4 - 1; y++)
        for (int x = 1; x < W * 2 - 1; x++) {
            if (!sub[y][x].id) continue;
            float n = fmaxf(fmaxf(zbuf[y][x - 1], zbuf[y][x + 1]), fmaxf(zbuf[y - 1][x], zbuf[y + 1][x]));
            if (n - zbuf[y][x] > 0.010f) {
                sub[y][x].lum *= 0.15f;
                sub[y][x].col = mix(pal_bg, sub[y][x].col, 0.3);
            }
        }
    bloom(0.34);
}

/* ---- galaxie -------------------------------------------------------------
 * Des milliers d'étoiles : un bulbe, un disque diffus dont chaque étoile a sa
 * vitesse, et deux bras en spirale logarithmique. Les bras tournent d'un bloc,
 * comme les vraies ondes de densité : ils ne s'enroulent donc jamais. */
#define GN 15000
static void render_galaxy(double t) {
    static float acc[SYMAX][SXMAX][3];
    static struct { float r, a, w, z, c[3]; } g[GN];
    static int ready;
    if (!ready) {
        for (uint32_t i = 0; i < GN; i++) {
            uint32_t h = hash32(i * 2654435761u + 9), k = hash32(h);
            double q = (h & 0xffff) / 65536.0, e = (k & 0xffff) / 65536.0, a = (h >> 16) / 65536.0 * 2 * M_PI;
            int kind = i % 8;                           /* 0 : bulbe, 1 et 2 : disque, sinon bras */
            double r = kind == 0 ? 0.26 * q * sqrt(q) : 0.10 + 0.88 * pow(q, 0.8);
            if (kind > 2) {
                /* écart au bras : resserré au milieu, plus lâche vers le bout */
                double s = 0;
                for (uint32_t n = 1; n < 5; n++) s += (hash32(k + n) & 0xffff) / 65536.0 - 0.5;
                a = (i & 1) * M_PI - 2.7 * log(r) + s * (0.55 + 0.30 * r);
                if (i % 32 > 28) a += 0.9;              /* éperons entre les bras */
            }
            rgb c = mix(RGB(255, 206, 138), RGB(108, 148, 255), smooth(0.08, 0.62, r));
            double lum = 0.30 + 0.5 * e * e;
            if (kind > 2 && r > 0.25 && k >> 16 < 2200) { c = RGB(255, 84, 150); lum = 1.5; }     /* nébuleuses */
            if (k >> 16 > 64800) { c = RGB(236, 244, 255); lum = 2.6; }               /* géantes */
            lum *= 1.05 - 0.6 * r;
            g[i].r = (float)r; g[i].a = (float)a;
            g[i].w = (float)(kind > 2 ? 0.22 : 0.16 / (r + 0.2));
            g[i].z = (float)((e - 0.5) * (0.05 + 0.24 * exp(-sq(r / 0.15)) * smooth(0, 0.09, r)));
            g[i].c[0] = (float)(c.r * lum); g[i].c[1] = (float)(c.g * lum); g[i].c[2] = (float)(c.b * lum);
        }
        ready = 1;
    }
    memset(acc, 0, sizeof acc);
    double tilt = 0.82 + 0.17 * sin(t * 0.23) - 0.7 * (1 - smooth(0, 2.4, t)), roll = -0.35 + 0.10 * sin(t * 0.17);
    float ct = (float)cos(tilt), st = (float)sin(tilt), cr = (float)cos(roll), sr = (float)sin(roll);
    float grow = (float)(0.98 * smooth(-0.3, 2.2, t));
    float gain = (float)(0.40 * sq(W / 68.0));
    for (int i = 0; i < GN; i++) {
        float r = g[i].r, a = g[i].a + g[i].w * (float)t;
        float x = r * cosf(a) * grow, y = r * sinf(a) * grow, z = g[i].z * grow;
        float Y = y * ct + z * st, X = x;
        float u = X * cr - Y * sr, v = X * sr + Y * cr;
        int px = (int)((u + 1) * W), py = (int)((1 - v) * H * 2);
        if (px < 0 || py < 0 || px >= W * 2 || py >= H * 4) continue;
        for (int k = 0; k < 3; k++) acc[py][px][k] += g[i].c[k] * gain;
    }
    double core = 0.9 + 0.1 * sin(t * 1.1);
    for (int y = 0; y < H * 4; y++)
        for (int x = 0; x < W * 2; x++) {
            double u = (x + 0.5) / W - 1, v = 1 - (y + 0.5) / (H * 2);
            double X = u * cr + v * sr, Y = (v * cr - u * sr) / (0.35 + 0.65 * ct);
            double k = 1.5 * core * exp(-sqrt(X * X + Y * Y) / 0.085) * smooth(0, 1.5, t);
            double R = acc[y][x][0] + k, G = acc[y][x][1] + k * 0.86, B = acc[y][x][2] + k * 0.62;
            double m = fmax(R, fmax(G, B));
            if (m < 0.03) continue;
            double l = 1 - exp(-1.5 * m);
            rgb c = { R / m, G / m, B / m };
            if (m > 1) c = mix(c, RGB(255, 250, 238), clamp01((m - 1) * 0.5));
            sub[y][x] = (sample){ -1, (float)l, mix(pal_bg, c, 0.25 + 0.75 * l) };
        }
    meteor(t);
    bloom(0.55);
}

/* ---- Saturne ------------------------------------------------------------
 * Un globe fluide et des anneaux de poussière : des milliers de grains, chacun
 * à sa vitesse de Kepler, qu'une vague soulève. Le tout en trois dimensions,
 * éclairés par un même soleil : le globe jette son ombre sur les anneaux,
 * les anneaux la leur sur le globe. Rayons réels, en rayons de Saturne :
 * anneau C, anneau B, division de Cassini, anneau A. */
static struct { double t, cr, sr, cb, sb, size; vec sun; } sat;

static double ring_density(double r) {
    if (r < 1.24 || r > 2.27) return 0;
    if (r < 1.50) return 0.22 + 0.12 * (r - 1.24) / 0.26;
    if (r < 1.93) return 0.86 + 0.14 * sin(r * 43);
    if (r < 2.05) return 0;
    return 0.62 + 0.08 * sin(r * 70);
}

static sample view_saturn(double u, double v) {
    const double flat = 1 / 0.902;
    double a = (u * sat.cr + v * sat.sr) / sat.size, b = (v * sat.cr - u * sat.sr) / sat.size;
    /* une goutte en apesanteur : son contour ondule */
    double th = atan2(b, a), wave = 1 + 0.022 * sin(3 * th + sat.t * 1.3) + 0.016 * sin(5 * th - sat.t * 1.7);
    a /= wave; b /= wave;
    /* repère de Saturne : y est l'axe des pôles, le regard suit d */
    vec p = { a, b * sat.cb, -b * sat.sb }, d = { 0, sat.sb, sat.cb };
    vec q = { p.x, p.y * flat, p.z }, e = { 0, d.y * flat, d.z };
    double A = dot3(e, e), B = dot3(q, e), D = B * B - A * (dot3(q, q) - 1);
    double wg = D > 0 ? (-B + sqrt(D)) / A : -1e9;      /* profondeur du globe */
    if (D <= 0) return (sample){0};

    vec g = { p.x, p.y + wg * d.y, p.z + wg * d.z };
    vec n = unit((vec){ g.x, g.y * flat * flat, g.z });
    double light = fmax(0, dot3(n, sat.sun));
    double reach = -g.y / sat.sun.y;                    /* ombre des anneaux */
    if (reach > 0)
        light *= 1 - 0.78 * ring_density(hypot(g.x + reach * sat.sun.x, g.z + reach * sat.sun.z));
    double lat = g.y * flat, lon = atan2(g.x, g.z) - sat.t * 0.5;
    /* les bandes se tordent et s'enroulent comme de l'encre */
    double wob = 0.050 * sin(3 * lon + 5 * lat + sat.t * 0.6) + 0.030 * sin(7 * lon - 9 * lat - sat.t * 0.9);
    double band = 0.5 + 0.32 * sin((lat + wob) * 19) + 0.18 * sin((lat - wob) * 41 + 1);
    rgb c = mix(RGB(206, 44, 104), RGB(255, 190, 96), band);
    c = mix(c, RGB(130, 110, 255), 0.8 * smooth(0.72, 0.95, fabs(lat)));  /* pôle violet */
    double dl = remainder(lon - 0.4, 2 * M_PI);         /* grande tache blanche */
    double storm = exp(-sq(dl / 0.26) - sq((lat - 0.42) / 0.07));
    c = mix(c, RGB(255, 250, 236), storm);
    double l = light * (0.74 + 0.30 * band + 0.3 * storm);
    /* l'atmosphère : un liseré doré sur le limbe éclairé */
    double limb = pow(1 - fmin(1, fabs(dot3(n, d))), 3) * smooth(0.02, 0.4, light);
    c = mix(c, RGB(255, 236, 190), 0.6 * limb);
    l += 0.35 * limb;
    return (sample){ 1, (float)clamp01(l), lit(c, 1.08 * l) };
}

#define RN 7000
static void saturn_rings(double t) {
    static float acc[SYMAX][SXMAX][3];
    static struct { float r, a, w, c[3]; } g[RN];
    static int ready;
    if (!ready) {
        uint32_t h = 77;
        for (int i = 0; i < RN;) {
            h = hash32(h + 0x9E3779B9u);
            double r = sqrt(1.24 * 1.24 + (2.27 * 2.27 - 1.24 * 1.24) * (h & 0xffff) / 65536.0);
            if ((h >> 16) / 65536.0 > ring_density(r)) continue;
            uint32_t k = hash32(h);
            double e = (k & 0xffff) / 65536.0, lum = 0.16 + 1.1 * e * e * e;
            rgb c = r < 1.50 ? RGB(255, 150, 96) : r < 1.93 ? RGB(255, 222, 164) : RGB(136, 160, 255);
            if (k >> 16 > 64000) { c = RGB(240, 246, 255); lum = 2.4; }      /* éclats de glace */
            g[i].r = (float)r; g[i].a = (float)(hash32(k) / 4294967296.0 * 2 * M_PI);
            g[i].w = (float)(0.9 / (r * sqrt(r)));
            g[i].c[0] = (float)(c.r * lum); g[i].c[1] = (float)(c.g * lum); g[i++].c[2] = (float)(c.b * lum);
        }
        ready = 1;
    }
    memset(acc, 0, sizeof acc);
    float gain = (float)(0.62 * sq(W / 68.0) * smooth(0.2, 1.8, t));
    vec s = { sat.sun.x, sat.sun.y / 0.902, sat.sun.z };
    double sa = dot3(s, s);
    for (int i = 0; i < RN; i++) {
        double r = g[i].r, a = g[i].a + g[i].w * t, x = r * cos(a), z = r * sin(a);
        double y = 0.055 * (r - 1.1) * sin(2 * a - t * 1.1 + r * 3);        /* la vague */
        double u = x * sat.size, v = (y * sat.cb - z * sat.sb) * sat.size;
        int px = (int)((u * sat.cr - v * sat.sr + 1) * W), py = (int)((1 - u * sat.sr - v * sat.cr) * H * 2);
        if (px < 0 || py < 0 || px >= W * 2 || py >= H * 4) continue;
        if (z < 0 && sub[py][px].id > 0) continue;      /* derrière le globe */
        /* ombre du globe : le rayon vers le soleil le traverse-t-il ? */
        double sb = x * s.x + z * s.z, k = gain;
        if (sb < 0 && sb * sb > sa * (r * r - 1)) k *= 0.12;
        for (int j = 0; j < 3; j++) acc[py][px][j] += (float)(g[i].c[j] * k);
    }
    for (int y = 0; y < H * 4; y++)
        for (int x = 0; x < W * 2; x++) {
            const float *a = acc[y][x];
            double m = fmax(a[0], fmax(a[1], a[2]));
            if (m < 0.03) continue;
            double l = 1 - exp(-1.7 * m);
            rgb c = { a[0] / m, a[1] / m, a[2] / m };
            sub[y][x] = (sample){ -1, (float)l, mix(pal_bg, c, 0.25 + 0.75 * l) };
        }
}

static void render_saturn(double t) {
    double in = smooth(0, 1.8, t);                      /* les anneaux s'ouvrent */
    double tilt = 0.03 + in * (0.40 + 0.09 * sin(t * 0.33));
    double roll = -0.24 + (1 - in) * 0.9 + 0.05 * sin(t * 0.27);
    sat.t = t;
    sat.cr = cos(roll); sat.sr = sin(roll);
    sat.cb = cos(tilt); sat.sb = sin(tilt);
    sat.size = 0.425 * (0.2 + 0.8 * smooth(0, 1.5, t));
    /* soleil fixe pour l'observateur, en haut à gauche */
    vec s = unit((vec){ -0.72, 0.50, 0.62 });
    double b = s.y * sat.cr - s.x * sat.sr;
    sat.sun = (vec){ s.x * sat.cr + s.y * sat.sr, b * sat.cb + s.z * sat.sb, -b * sat.sb + s.z * sat.cb };
    shade(view_saturn);
    saturn_rings(t);

    /* Titan, orangé par sa brume, et Encelade, de glace */
    for (int i = 0; i < 2; i++) {
        double o = i ? 0.95 * t + 2 : 0.42 * t + 3.6, r = (i ? 2.42 : 2.75) * sat.size;
        double x = r * cos(o) * (i ? 1 : 0.84), y = -r * sin(o) * sat.sb;
        double u = x * sat.cr - y * sat.sr, v = x * sat.sr + y * sat.cr;
        int front = sin(o) > 0;
        disc(u, v, i ? 0.026 : 0.042, i ? RGB(214, 236, 250) : RGB(255, 176, 74), smooth(0, 1.5, t), front);
    }
    meteor(t);
    bloom(0.45);
}

/* ---- Trou noir ----------------------------------------------------------
 * Un trou noir de Schwarzschild et son disque, d'après la méthode de Luminet
 * (1979). Les rayons lumineux sont vraiment courbés : on voit par-dessus
 * l'ombre l'arrière du disque, et au ras de l'ombre l'anneau de photons.
 * Un rayon reste dans un plan et ne dépend que de sa distance de visée b :
 * une table de u = M/r(b, angle) suffit pour toutes les inclinaisons.
 * La matière qui vient vers nous (à gauche) est plus vive et bleuit, celle
 * qui s'éloigne s'assombrit et rougit. Longueurs en masses du trou noir. */
#define BH_B 480
#define BH_A 360
#define BH_VIEW 14.6                /* demi-largeur de l'image */
#define DISK_IN 6.0                 /* dernière orbite stable */
#define DISK_OUT 14.2
#define SHADOW 5.196                /* rayon apparent de l'ombre : 3 racine de 3 */
static float bh_path[BH_B + 1][BH_A + 1];
static struct {
    double t, ci, si, cr, sr, front, flare;
    int ready;
} bh;

static void bh_trace(void) {
    const int sub = 4;
    const double h = 3 * M_PI / BH_A / sub;
    for (int i = 0; i <= BH_B; i++) {
        double b = fmax(0.02, i * 1.5 * BH_VIEW / BH_B), u = 0, w = 1 / b;
        int end = 0;                /* 1 : avalé, -1 : reparti à l'infini */
        for (int k = 0; k <= BH_A; k++) {
            bh_path[i][k] = end > 0 ? 1 : end < 0 ? 0 : (float)u;
            for (int s = 0; s < sub && !end; s++) {     /* u'' = 3u² - u */
                w += 0.5 * h * (3 * u * u - u);
                u += h * w;
                w += 0.5 * h * (3 * u * u - u);
                if (u > 0.5) end = 1;
                else if (u <= 0) end = -1;
            }
        }
    }
    bh.ready = 1;
}

static rgb heat(double x) {         /* couleur d'un corps chauffé */
    static const unsigned char K[6][3] = {
        { 96, 18, 14 }, { 196, 48, 20 }, { 255, 122, 34 }, { 255, 202, 110 }, { 255, 246, 226 }, { 196, 220, 255 } };
    x = clamp01(x) * 4.999;
    int i = (int)x;
    return mix(RGB(K[i][0], K[i][1], K[i][2]), RGB(K[i + 1][0], K[i + 1][1], K[i + 1][2]), x - i);
}

/* Filaments du disque : chaque rayon tourne à sa vitesse de Kepler ; deux
 * couches qui se relaient évitent l'enroulement sans fin. */
static double disk_gas(double r, double phi) {
    double omega = 14 / (r * sqrt(r)), sum = 0;
    for (int k = 0; k < 2; k++) {
        double age = fmod(bh.t / 9 + k * 0.5, 1), a = (phi + omega * (age - 0.5) * 9) / (2 * M_PI);
        a = (a - floor(a)) * 12;
        double f = smooth(10.5, 12, a), y = r * 1.9 + k * 31;       /* raccord du tour */
        double n = noise2(a, y) * (1 - f) + noise2(a - 12, y) * f;
        sum += n * (1 - fabs(2 * age - 1));
    }
    return sum;
}

/* Le disque est fait de grains : des couronnes étroites, chacune tournant
 * d'un bloc à sa vitesse, coupées en cases plus ou moins brillantes. */
static double disk_grain(double r, double phi) {
    int ring = (int)(r * 3.4);
    double rc = (ring + 0.5) / 3.4, n = floor(rc * 17), a = phi / (2 * M_PI);
    a += 7 / (rc * sqrt(rc)) * bh.t / (2 * M_PI) + (hash32((uint32_t)ring) & 1023) / 1023.0;
    a -= floor(a);
    double e = (hash32((uint32_t)ring * 4099u + (uint32_t)(a * n)) & 0xffff) / 65535.0;
    return 0.30 + 2.6 * e * e * e * e;
}

/* Deux lobes tournent autour de l'ombre. Le décalage de phase avec
 * la distance enroule les crêtes de l'onde en spirale. */
static double bh_distortion(double b, double angle) {
    double offset = b - SHADOW;
    double phase = 2 * angle - 2.4 * bh.t + 0.65 * offset;
    return 1.15 * sin(phase) * exp(-sq(offset / 4.5)) * smooth(0, 3, b);
}

static sample view_black_hole(double u, double v) {
    double x = (u * bh.cr + v * bh.sr) * BH_VIEW, y = (v * bh.cr - u * bh.sr) * BH_VIEW;
    double b = hypot(x, y) + 1e-6;
    double angle = atan2(y, x);
    double twist = 0.48 * exp(-sq((b - SHADOW) / 3.8));
    b += bh_distortion(b, angle);
    x = b * cos(angle + twist);
    y = b * sin(angle + twist);
    double fb = fmin(b / (1.5 * BH_VIEW), 0.9999) * BH_B;
    int ib = (int)fb;
    double tb = fb - ib;
    double psi = atan2(-bh.ci, y / b * bh.si);          /* où le rayon coupe le disque */
    if (psi < 0) psi += M_PI;
    double flux = 0, warmth = 0, pass = 1;
    for (int k = 0; k < 3; k++, psi += M_PI) {
        double fa = psi / (3 * M_PI) * BH_A;
        int ia = (int)fa;
        if (ia >= BH_A) break;
        double ta = fa - ia;
        double w = (bh_path[ib][ia] * (1 - ta) + bh_path[ib][ia + 1] * ta) * (1 - tb)
                 + (bh_path[ib + 1][ia] * (1 - ta) + bh_path[ib + 1][ia + 1] * ta) * tb;
        if (w <= 0.01) break;
        double r = 1 / w;
        if (r < DISK_IN || r > DISK_OUT) continue;
        double z = 6 / r, f = z * z * z * (1 - sqrt(z)) / 0.0567;
        double g = sqrt(1 - 3 / r) / (1 + x * bh.si / (r * sqrt(r)));       /* décalage Doppler */
        double phi = atan2(cos(psi) * bh.si - sin(psi) * y / b * bh.ci, sin(psi) * x / b);
        double gas = (0.30 + 1.25 * disk_gas(r, phi)) * disk_grain(r, phi);
        gas *= 0.78 + 0.32 * cos(4 * r - 3 * phi - 1.7 * bh.t);
        double edge = smooth(DISK_OUT, DISK_OUT - 3.5, r) * smooth(bh.front, bh.front + 2, r);
        double e = 1.15 * pow(f * g * g * g, 0.38) * gas * edge;
        flux += pass * e;
        warmth += pass * e * pow(f, 0.25) * g;
        pass *= 1 - 0.80 * edge;
    }
    /* l'anneau de photons : la lumière qui a fait le tour du trou noir */
    double lamp = (1.0 - 0.45 * x / b) * smooth(DISK_OUT, DISK_IN, bh.front) + 2.2 * bh.flare;
    double edge = b - SHADOW;
    double ring = lamp * (1.45 * exp(-sq((edge - 0.22) / 0.34))
                          + 0.32 * pass * exp(-sq((edge - 0.85) / 0.22)));
    flux += ring;
    warmth += ring * (1.12 - 0.19 * x / b + 0.3 * bh.flare);
    if (flux < 0.035) return (sample){0};
    double l = 1 - exp(-1.45 * flux);
    return (sample){ -1, (float)clamp01(l * 1.08), mix(pal_bg, heat((warmth / flux - 0.38) / 0.92), 0.22 + 0.78 * clamp01(l * 1.5)) };
}

/* Projette un point du disque (rayon, angle) ; derrière le trou noir, la
 * lumière déviée le soulève au-dessus de l'ombre. */
static void bh_plot(double r, double phi, double rad, rgb c, double lum) {
    double x = r * cos(phi), y = -r * sin(phi) * bh.ci;
    if (sin(phi) < 0) {
        double d = hypot(x, y) + 1e-6, k = 0.5 + 0.5 * sqrt(1 + 4 * sq(5.6 / d) * -sin(phi));
        x *= k; y *= k;
    }
    disc((x * bh.cr - y * bh.sr) / BH_VIEW, (x * bh.sr + y * bh.cr) / BH_VIEW, rad, c, lum, 1);
}

/* Étoile i du fond : elles défilent, déviées autour de l'ombre. Rend la
 * distance au centre qu'elle aurait sans le trou noir. */
#define BH_STARS (80 * W / WMAX)
static double bh_star(int i, double t, double *x, double *y, uint32_t *h) {
    *h = hash32(599u * i + 71);
    uint32_t g = hash32(*h);
    double a = fmod((g & 0xffff) / 65536.0 * 2.4 + t * 0.02, 2.4) - 1.2, b = (g >> 16) / 32768.0 - 1;
    double r = hypot(a, b) + 1e-6, k = 0.5 + 0.5 * sqrt(1 + 4 * sq(0.44 / r));
    *x = a * k; *y = b * k;
    return r;
}
static void stars_black_hole(double t) {
    for (int i = 0; i < BH_STARS; i++) {
        uint32_t h;
        double x, y;
        bh_star(i, t, &x, &y, &h);
        star(x, y, h, t);
    }
}

static void render_black_hole(double t) {
    if (!bh.ready) bh_trace();
    double inc = 1.40 + 0.06 * sin(t * 0.31), roll = 0.17 + 0.05 * sin(t * 0.23);
    bh.t = t;
    bh.ci = cos(inc); bh.si = sin(inc);
    bh.cr = cos(roll); bh.sr = sin(roll);
    bh.front = DISK_OUT - (DISK_OUT + 2 - DISK_IN + 2) * smooth(0, 2.2, t);  /* le gaz tombe en spirale */
    /* toutes les 12 s une étoile s'approche, s'étire, disparaît : un éclair */
    double fall = fmod(t + 7, 12) / 5;                  /* 0 à 1 : la chute */
    bh.flare = still || t < 3 ? 0 : smooth(0.94, 1.0, fall) * exp(-fmax(0, fall - 1) * 6);
    shade(view_black_hole);

    /* tout près de l'ombre, l'image des étoiles du fond s'étire en arc */
    for (int i = 0; i < BH_STARS; i++) {
        uint32_t h;
        double x, y, r = bh_star(i, t, &x, &y, &h);
        if (r > 0.54) continue;
        double stretch = 1 - smooth(0, 0.54, r);
        double angle = atan2(y, x), d = hypot(x, y);
        for (int j = -24; j <= 24; j++) {
            double a = angle + j * 0.025 * stretch;
            double f = stretch * (1 - abs(j) / 25.0);
            disc(d * cos(a), d * sin(a), 0, star_color(h >> 4), 0.7 * f, 0);
        }
    }

    if (fall < 1.25 && t > 3 && !still)
        for (int i = 44; i >= 0; i--) {                 /* de la queue à la tête */
            double s = fall - i * 0.0065 * (0.3 + 1.3 * fall);
            if (s < 0 || s > 1) continue;
            double r = 2.2 + 12.6 * pow(1 - s, 0.62), phi = 2.3 - 9.5 * pow(s, 1.7);
            if (r < SHADOW && sin(phi) < 0) continue;   /* passé derrière l'ombre */
            double f = 1 - i / 45.0;
            bh_plot(r, phi, i == 0 ? 0.034 : 0.016 * f, mix(RGB(90, 120, 220), RGB(232, 244, 255), f), i == 0 ? 1 : f);
        }

    /* le fond : noir absolu dans l'ombre, halo du disque autour, puis le
     * fond du terminal retrouvé avant les bords du dessin */
    if (!pal_known) return;
    double on = smooth(0.2, 2.0, t), cw = 1.0 / H;
    for (int y = 0; y < H; y++)
        for (int x = 0; x < W; x++) {
            double u = (x + 0.5) * cw - 1, v = 1 - (y + 0.5) * 2 * cw;
            double b = hypot(u, v) * BH_VIEW;
            double out = b + bh_distortion(b, atan2(v, u) - roll) - SHADOW;
            double dark = on * (1 - smooth(0.5, 0.96, b / BH_VIEW));
            rgb c = mix(pal_bg, RGB(0, 0, 0), dark);
            if (out > -0.2) {
                double halo = dark * exp(-fmax(0, out) / 2.4) * (0.24 - 0.10 * u / (b / BH_VIEW) + 0.20 * bh.flare);
                c = mix(c, u < 0 ? RGB(255, 170, 90) : RGB(255, 110, 50), halo);
            }
            cback[y][x] = dark < 0.01 ? (rgb){ -1, -1, -1 } : c;
        }
}

/* Quasar : les filaments du disque tournent autour du noyau tandis que
 * des paquets de plasma remontent les deux jets en sens opposés. */
static struct { double t, cr, sr, tilt, pulse; } quasar;

static sample view_quasar(double u, double v) {
    double x = u * quasar.cr + v * quasar.sr;
    double y = v * quasar.cr - u * quasar.sr;
    double r = hypot(x, y);
    double disk = 0, jet = 0;

    double z = y / quasar.tilt;
    double radius = hypot(x, z);
    if (radius < 0.96) {
        double angle = atan2(z, x);
        double spiral = 2 * angle + 21 * radius - 3.2 * quasar.t;
        double bands = 0.5 + 0.5 * cos(spiral);
        double gas = noise2(12 * radius, 3 * sin(angle - quasar.t) + 10);
        double rim = exp(-sq((radius - 0.77) / 0.025));
        disk = (0.25 + 0.84 * sq(bands) + 0.55 * gas + 0.44 * rim)
             * smooth(0.96, 0.42, radius) * (1 - 0.48 * x);
    }

    double h = fabs(y);
    if (fabs(x) < 0.38 && h < 1.04) {
        double phase = 19 * h - 8 * quasar.t;
        double axis = x - y * 0.065 * sin(phase * 0.5);
        double width = 0.026 + 0.071 * h;
        double knot = sq(sq(0.5 + 0.5 * cos(phase)));
        double spine = exp(-sq(axis / width));
        double sheath = exp(-sq((fabs(axis) - 1.65 * width) / (0.65 * width)));
        jet = (spine * (0.85 + 1.35 * knot) + sheath * (0.22 + 0.32 * knot))
            * smooth(1.04, 0.68, h);
    }

    double core = quasar.pulse * (1.8 * exp(-sq(r / 0.13)) + 0.38 * exp(-sq(r / 0.29)));
    double light = disk + jet + core;
    if (light < 0.055) return (sample){0};
    rgb gold = mix(RGB(238, 62, 46), RGB(255, 215, 121), clamp01(disk));
    rgb blue = mix(RGB(101, 69, 245), RGB(63, 225, 255), clamp01(jet));
    rgb color = mix(gold, blue, jet / light);
    color = mix(color, RGB(249, 253, 255), smooth(1.05, 2.1, light));
    return (sample){ -1, clamp01(light), mix(pal_bg, color, clamp01(1.5 * light)) };
}

static void render_quasar(double t) {
    double roll = 0.47 + 0.15 * sin(0.63 * t);
    quasar.t = t;
    quasar.cr = cos(roll);
    quasar.sr = sin(roll);
    quasar.tilt = 0.31 + 0.07 * cos(0.63 * t);
    quasar.pulse = 1 + 0.24 * sin(8 * t);
    shade(view_quasar);
}

/* Supernova : effondrement, onde de choc puis expansion des gaz.
 * Le bruit suit la matière pour garder les mêmes filaments pendant la dilatation. */
static struct {
    double age, star, flash, shock, expansion, cloud, cold;
} nova;

static sample view_supernova(double u, double v) {
    double r = hypot(u, v);
    double core = exp(-sq(r / nova.star));
    double light = 2.4 * core + 0.42 * exp(-sq(r / (2.1 * nova.star)));
    rgb color = mix(RGB(255, 118, 45), RGB(123, 199, 255), nova.cold);
    if (nova.flash > 0) {
        double rays = exp(-sq(u / 0.024)) + exp(-sq(v / 0.024));
        light += nova.flash * (2.5 * exp(-sq(r / 0.38)) + rays * smooth(0.99, 0.1, r));
    }
    if (nova.age > 0 && nova.age < 2) {
        double front = r - nova.shock;
        light += smooth(2, 0.45, nova.age) * exp(-sq(front / 0.035));
    }

    if (nova.cloud > 0 && r < 1.15 * nova.expansion) {
        double x = (0.86 * u + 0.51 * v) / nova.expansion;
        double y = (0.86 * v - 0.51 * u) / nova.expansion;
        double drift = nova.age * 0.09;
        double billow = noise2(3 * x + drift, 3 * y + 9) - 0.5;
        double curl = noise2(7 * x + 2 * billow, 7 * y - drift) - 0.5;
        double dust = noise2(19 * x + 3 * curl, 19 * y + 3 * billow);
        double radius = hypot(x, 1.32 * y) + 0.32 * billow + 0.17 * curl + 0.07 * (dust - 0.5);
        double outer = exp(-sq((radius - 0.76) / 0.055));
        double inner = exp(-sq((radius - 0.49 - 0.21 * curl) / 0.088));
        double mist = exp(-sq((radius - 0.58) / 0.3));
        double gas = (0.78 * outer + 0.61 * inner + 0.38 * mist)
                   * (0.32 + 1.25 * dust) * nova.cloud * smooth(1.12, 0.94, r / nova.expansion);
        rgb shell = mix(RGB(65, 225, 255), RGB(137, 71, 255), smooth(0.32, 0.66, radius));
        shell = mix(shell, RGB(255, 78, 145), smooth(0.6, 0.78, radius + 0.22 * curl));
        shell = mix(RGB(255, 174, 76), shell, nova.cold);
        color = mix(color, shell, gas / (light + gas + 1e-8));
        light += gas;
    }
    if (light < 0.055) return (sample){0};
    color = mix(color, RGB(255, 249, 236), smooth(0.85, 1.85, light));
    return (sample){ -1, clamp01(light), mix(pal_bg, color, clamp01(1.55 * light)) };
}

static void render_supernova(double t) {
    double phase = still ? 9 : fmod(t, 16);
    nova.age = phase - 2;
    double elapsed = fmax(0, nova.age);
    double collapse = smooth(0.85, 1.98, phase) * smooth(16, 13, phase);
    nova.star = (0.17 + 0.014 * sin(M_PI * phase * 2)) * (1 - collapse) + 0.042;
    nova.flash = smooth(1.9, 2.06, phase) * exp(-3.8 * elapsed);
    nova.shock = 0.09 + 0.82 * elapsed;
    nova.expansion = 0.08 + 0.77 * (1 - exp(-0.88 * elapsed)) + 0.014 * elapsed;
    nova.cloud = smooth(0, 0.6, elapsed) * smooth(15.95, 12.5, phase);
    nova.cold = smooth(0, 3, elapsed) * smooth(16, 13, phase);
    shade(view_supernova);

    /* Éclats de vitesses différentes, avec une traînée qui se dissipe. */
    if (elapsed > 0 && elapsed < 4) {
        for (int i = 0; i < 95; i++) {
            uint32_t h = hash32(i + 317);
            double angle = (h & 65535) * (2 * M_PI / 65536);
            double speed = 0.24 + 0.66 * (h >> 16) / 65535.0;
            double x = cos(angle), y = sin(angle);
            double distance = elapsed * speed;
            double glow = smooth(1.04, 0.65, distance) * smooth(4, 1.6, elapsed);
            if (glow <= 0) continue;
            for (int j = 0; j < 9; j++) {
                double d = distance - j * 0.012 * speed;
                if (d < nova.star) break;
                disc(x * d, y * d, 0, RGB(255, 222, 154), glow * (1 - j / 9.0), 0);
            }
        }
    }
    bloom(0.55);
}

/* Forêt de nuit : une même rafale traverse les trois versants.
 * Les racines restent fixes, la flèche et les branches souples se courbent. */
static double forest_time;

static sample view_night(double x, double y) {
    double ground = -0.94 + 0.15 * fabs(x) + 0.035 * sin(7 * x + 1);
    if (y < ground) {
        double grass = noise2(38 * x, 26 * y);
        return (sample){ -1, 0.12 + 0.38 * grass, RGB(30, 71, 93) };
    }
    double r = hypot(x - 0.18, y - 0.56);
    double haze = exp(-sq(r / 0.37));
    double light = 0.24 * haze;
    rgb color = mix(pal_bg, RGB(110, 142, 236), haze * 0.62);
    if (r < 0.205) {
        double craters = noise2(18 * x, 18 * y);
        light = 0.82 + 0.18 * craters;
        color = mix(RGB(160, 197, 250), RGB(255, 247, 215), craters);
    }
    if (y > -0.22 && y < 0.82) {
        double drift = 2.4 * x - forest_time * 0.39;
        double mist = noise2(drift, 11 * y) + 0.36 * noise2(2 * drift, 30 * y);
        double veil = smooth(0.82, 1.21, mist) * smooth(0.82, 0.3, y) * smooth(-0.22, 0, y);
        light = light * (1 - 0.69 * veil) + 0.33 * veil;
        color = mix(color, RGB(118, 144, 206), veil);
    }
    if (light < 0.045) return (sample){0};
    return (sample){ -1, light, color };
}

static void forest_pine(double root, double base, double height, int layer, uint32_t seed) {
    double phase = forest_time * 2.1 - root * 4.2;
    double gust = smooth(0.16, 0.84, noise2(0.8 * root - forest_time * 0.52, 4));
    double bend = 0.035 + 0.12 * gust + 0.049 * sin(phase) + 0.018 * sin(phase * 2.3 + seed % 9);
    double tiers = 5 + seed % 4;
    rgb shadow = layer == 0 ? RGB(50, 59, 117) : layer == 1 ? RGB(34, 81, 122) : RGB(15, 56, 76);
    rgb rim = layer == 0 ? RGB(105, 121, 186) : RGB(94, 195, 199);
    for (int row = 0; row < H * 4; row++) {
        double y = 1 - (row + 0.5) / (2 * H);
        double h = (y - base) / height;
        if (h < 0 || h > 1) continue;
        double center = root + height * h * h * bend;
        double tier = (1 - h) * tiers;
        double branch = tier - floor(tier);
        double spread = height * (0.016 + 0.17 * (1 - h)) * (0.30 + 0.85 * branch);
        if (h < 0.13) spread = 0.012 * height;
        double flutter = 0.08 * sin(phase * 2 - 9 * h);
        double left = spread * (1 - flutter - bend);
        double right = spread * (1 + flutter + bend);
        int start = fmax(0, floor((1 + center - left) * W));
        int end = fmin(2 * W - 1, floor((1 + center + right) * W));
        for (int col = start; col <= end; col++) {
            double dx = (col + 0.5) / W - 1 - center;
            double edge = fabs(dx) / (dx < 0 ? left : right);
            double needles = noise2(55 * dx + seed % 73, 70 * h);
            if (edge > 0.82 + 0.35 * needles && fabs(dx) > 0.52 / W) continue;
            double moonlight = dx * (0.18 - center) > 0 ? 1 : 0.28;
            double shine = moonlight * smooth(0.38, 1, edge) * (0.4 + 0.6 * h);
            double lum = 0.045 + 0.065 * layer + 0.16 * needles + 0.37 * shine + 0.24 * branch;
            sub[row][col] = (sample){ layer + 1, lum, mix(shadow, rim, shine) };
        }
    }
}

static void render_forest(double t) {
    forest_time = t;
    shade(view_night);
    for (int layer = 0; layer < 3; layer++) {
        int count = 26 - 10 * layer;
        for (int i = 0; i < count; i++) {
            uint32_t seed = hash32(71 + i + 100 * layer);
            double x = 2 * (i + 0.2 + 0.6 * (seed & 255) / 255.0) / count - 1;
            double base = -0.72 - 0.14 * layer + 0.14 * fabs(x);
            double height = 0.32 + 0.25 * layer + 0.31 * (seed >> 16) / 65535.0;
            height += (0.22 + 0.21 * layer) * fabs(x - 0.14);
            forest_pine(x, base, height, layer, seed);
        }
    }
    bloom(0.36);
}

static void forest_lights(double t) {
    for (int i = 0; i < 38 * W / WMAX; i++) {
        uint32_t h = hash32(913 + i);
        star((h & 65535) / 32768.0 - 1, 0.04 + 0.94 * (h >> 16) / 65536.0, h, t);
    }
    /* Les lucioles dérivent entre les troncs du premier plan. */
    for (int i = 0; i < 14; i++) {
        uint32_t h = hash32(i + 215);
        double phase = t * (1.1 + (h & 255) / 255.0) + i * 7;
        double light = smooth(0.1, 1, sin(phase)) * smooth(0, 1, t);
        if (light < 0.1) continue;
        int x = W * (0.08 + 0.84 * (h >> 16) / 65536.0 + 0.05 * sin(phase * 0.45));
        int y = H * (0.64 + 0.28 * ((h >> 8) & 255) / 255.0 + 0.04 * cos(phase));
        cch[y][x] = style_fixed == ASCII ? '.' : 0x2022;
        ccol[y][x] = mix(pal_bg, RGB(226, 255, 139), light);
    }
}

static void stars_few(double t) { stars(26, 89, t); }
static void stars_many(double t) { stars(48, 1234, t); }

/* Les scènes, chacune avec le style qui lui va. */
static const struct {
    const char *name;
    void (*draw)(double);
    void (*sky)(double);            /* étoiles, dans les cases vides */
    int style;
} scenes[] = {
    { "arch", render_arch, stars_few, BRAILLE },
    { "saturne", render_saturn, stars_few, BRAILLE },
    { "trou-noir", render_black_hole, stars_black_hole, BRAILLE },
    { "orbe", render_orb, NULL, BRAILLE },
    { "noeud", render_knot, NULL, BRAILLE },
    { "galaxie", render_galaxy, stars_many, BRAILLE },
    { "quasar", render_quasar, stars_many, BRAILLE },
    { "supernova", render_supernova, stars_many, BRAILLE },
    { "foret", render_forest, forest_lights, BRAILLE },
};

static void render(double t) {
    clear();
    scenes[scene].draw(t);
    int style = style_fixed >= 0 ? style_fixed : scenes[scene].style;
    for (int y = 0; y < H; y++)
        for (int x = 0; x < W; x++)
            cell(x, y, style, t);
    if (scenes[scene].sky) scenes[scene].sky(t);
    emit(t);
}

/* Le verrou sérialise les tirages quand plusieurs terminaux s'ouvrent ensemble. */
static size_t next_scene(uint32_t random_value, size_t count) {
    const char *runtime = getenv("XDG_RUNTIME_DIR");
    char path[PATH_MAX];
    if (!runtime || !*runtime ||
        snprintf(path, sizeof path, "%s/fastfetch-scenes", runtime) >= (int)sizeof path)
        return random_value % count;

    int fd = open(path, O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0600);
    if (fd < 0) return random_value % count;
    if (flock(fd, LOCK_EX) < 0) {
        close(fd);
        return random_value % count;
    }

    struct { uint32_t remaining, last; } state;
    uint32_t all = (1u << count) - 1;
    /* Bazzite, Fedora atomique : pas de logo Arch (scène 0) au hasard */
    if (access("/run/ostree-booted", F_OK) == 0) all &= ~1u;
    if (pread(fd, &state, sizeof state, 0) != sizeof state ||
        state.remaining > all || state.last >= count) {
        state.remaining = all;
        state.last = 0;
    }
    uint32_t choices = state.remaining & all;
    if (!choices) {
        state.remaining = all;
        choices = all & ~(1u << state.last);
    }
    unsigned rank = random_value % __builtin_popcount(choices);
    while (rank > 0) {
        choices &= choices - 1;
        rank--;
    }
    state.last = __builtin_ctz(choices);
    state.remaining &= ~(1u << state.last);
    if (pwrite(fd, &state, sizeof state, 0) != sizeof state) ftruncate(fd, 0);
    close(fd);
    return state.last;
}

static void pick_scene(int preview) {
    size_t count = sizeof scenes / sizeof *scenes;
    struct timespec ts;
    clock_gettime(CLOCK_REALTIME, &ts);
    uint32_t h = hash32((uint32_t)ts.tv_nsec ^ (uint32_t)getpid() * 2654435761u);
    const char *name = getenv("ANIM_SCENE"), *style = getenv("ANIM_STYLE");
    if (name && (!strcmp(name, "pulsar") || !strcmp(name, "quazar"))) name = "quasar";
    for (scene = 0; scene < count; scene++)
        if (name && strcmp(name, scenes[scene].name) == 0) break;
    if (scene == count) scene = preview ? h % count : next_scene(h, count);
    for (int i = 0; style && i < NSTYLES; i++)
        if (strcmp(style, STYLE_NAMES[i]) == 0) style_fixed = i;
}

/* ---- le texte des infos, animé -------------------------------------------
 * Les lignes affichées (infos à côté ou sous le dessin) sont découpées en
 * cases, chacune avec ses octets UTF-8, sa colonne et sa couleur d'origine
 * (la suite de codes SGR en vigueur). À chaque image elles sont réécrites :
 *   - au démarrage, le texte s'écrit ligne après ligne, en cascade ;
 *   - ensuite un reflet clair traverse le texte toutes les 6 s ;
 *   - les points de couleur ● ondulent (● • ·).
 * Les cases de la tour ne sont jamais touchées. */

#define ILMAX 64                        /* lignes */
#define ICMAX 256                       /* cases par ligne */
typedef struct { short col, sgr; unsigned char n; char b[4]; } icell;
static icell icells[ILMAX][ICMAX];
static int incell[ILMAX], inl, irow0;   /* irow0 : ligne écran de la 1re */
static char isgr[512][96];              /* couleurs d'origine */
static int nsgr;
static char info_buf[ILMAX * ICMAX * 40];

static void parse_info(const char *out) {
    char cur[96] = ESC "0m";
    int last = -1;
    inl = nsgr = 0;
    for (const char *l = out; *l && inl < ILMAX; inl++) {
        const char *e = strchr(l, '\n');
        if (!e) e = l + strlen(l);
        int col = 0, n = 0, seen = 0;
        for (const char *q = l; q < e;) {
            if (q[0] == 0x1b && q[1] == '[') {
                const char *r = q + 2;
                while (r < e && !((*r >= 'A' && *r <= 'Z') || (*r >= 'a' && *r <= 'z'))) r++;
                if (r >= e) break;
                if (*r == 'G') col = atoi(q + 2) - 1;
                else if (*r == 'm') {
                    size_t len = r + 1 - q, cl = strlen(cur);
                    if (r == q + 2 || (r == q + 3 && q[2] == '0')) strcpy(cur, ESC "0m");
                    else if (cl + len < sizeof cur) { memcpy(cur + cl, q, len); cur[cl + len] = 0; }
                    last = -1;
                }
                q = r + 1;
                continue;
            }
            int bl = (*q & 0xE0) == 0xC0 ? 2 : (*q & 0xF0) == 0xE0 ? 3 : (*q & 0xF8) == 0xF0 ? 4 : 1;
            if (*q != ' ') seen = 1;
            if (seen && n < ICMAX) {
                if (last < 0) {
                    if (nsgr < 512) strcpy(isgr[nsgr++], cur);
                    last = nsgr - 1;
                }
                icell *c = &icells[inl][n++];
                c->col = col; c->sgr = last; c->n = bl;
                memcpy(c->b, q, bl);
            }
            q += bl;
            col++;
        }
        incell[inl] = n;
        l = *e ? e + 1 : e;
    }
}

/* Remplit info_buf avec le texte à l'instant t. */
static void render_info(double t) {
    if (still) t = T_REST;
    char *o = info_buf;
    int first = -1;
    for (int i = 0; i < inl; i++) if (incell[i]) { if (first < 0) first = i; }
    double sweep = t < 2.5 || still ? -1e9 : fmod(t - 2.5, 6.0) * 70 - 20;   /* reflet */
    for (int i = 0; i < inl; i++) {
        if (!incell[i]) continue;
        int k = i - first;                      /* rang de la ligne */
        int shown = (int)((t - 0.25 - 0.06 * k) * 110);   /* cascade */
        int cur = -2, dot = 0;
        o += sprintf(o, ESC "%d;%dH", irow0 + i, icells[i][0].col + 1);
        int col = icells[i][0].col;
        for (int j = 0; j < incell[i]; j++) {
            icell *c = &icells[i][j];
            if (c->col != col) o += sprintf(o, ESC "%dG", c->col + 1);
            col = c->col + 1;
            if (j >= shown) {                   /* pas encore écrit */
                if (cur != -1) { o += sprintf(o, ESC "0m"); cur = -1; }
                *o++ = ' ';
                continue;
            }
            /* le caractère qui vient d'apparaître est en clair */
            double g = c->n == 1 && c->b[0] == ' ' ? 0 : exp(-pow((c->col - sweep - 0.7 * k) / 2.2, 2));
            if (j >= shown - 2) g = 1;
            if (g > 0.25) {
                rgb w = mix(pal_wb, (rgb){ 1, 1, 1 }, 0.5);
                o += sprintf(o, ESC "0;1;38;2;%d;%d;%dm", to8(w.r), to8(w.g), to8(w.b));
                cur = -3;
            } else if (cur != c->sgr) {
                o += sprintf(o, "%s", isgr[c->sgr]);
                cur = c->sgr;
            }
            if (c->n == 3 && memcmp(c->b, "\xe2\x97\x8f", 3) == 0 && t > 1.5 && !still) {
                /* points de couleur : une vague qui les fait respirer */
                double v = sin(t * 3.0 - dot++ * 0.8);
                o += sprintf(o, "%s", v > 0.3 ? "\xe2\x97\x8f" : v > -0.4 ? "\xe2\x80\xa2" : "\xc2\xb7");
            } else {
                memcpy(o, c->b, c->n);
                o += c->n;
            }
        }
        o += sprintf(o, ESC "0m");
    }
    *o = 0;
}

/* Écrit l'image en position absolue (ligne top, 1-based), curseur sauvegardé
 * puis restauré : ne dérange pas la ligne que l'on est en train de taper.
 * Un seul write() : le noyau ne l'entrelace pas avec les écritures de fish. */
static char screen_buf[HMAX * (WMAX * 48 + 32) + sizeof info_buf + 64];
static size_t screen_text(int top) {
    size_t len = 0;
    for (int y = 0; y < H; y++)
        len += sprintf(screen_buf + len, ESC "%d;%dH%s", top + y, PAD_LEFT + 1, rows_buf[y]);
    len += sprintf(screen_buf + len, "%s", info_buf);
    return len;
}
static int write_all(int fd, const char *b, size_t len) {
    while (len) {
        ssize_t r = write(fd, b, len);
        if (r <= 0) return 0;
        b += r; len -= (size_t)r;
    }
    return 1;
}
static int draw_at(int fd, int top) {
    static char buf[sizeof screen_buf + 8];
    size_t len = screen_text(top);
    memcpy(buf, "\0337", 2);
    memcpy(buf + 2, screen_buf, len);
    memcpy(buf + 2 + len, "\0338", 2);
    return write_all(fd, buf, len + 4);
}

/* Position du curseur (ligne, 1-based) via la requête ESC[6n. */
static int cursor_row(int tty) {
    struct termios old;
    sigset_t mask;
    if (!raw_on(tty, &old, &mask)) return -1;
    int row = -1;
    if (!typed(tty) && write(tty, ESC "6n", 4) == 4) {
        char buf[64]; size_t n = 0;
        struct pollfd pfd = { .fd = tty, .events = POLLIN };
        double end = now() + 0.4;
        while (n < sizeof buf - 1 && now() < end) {
            if (poll(&pfd, 1, 50) <= 0) continue;
            ssize_t r = read(tty, buf + n, 1);
            if (r == 1 && buf[n++] == 'R') break;
        }
        buf[n] = 0;
        char *p = strstr(buf, "\033[");
        int col;
        if (p && sscanf(p, "\033[%d;%dR", &row, &col) != 2) row = -1;
    }
    raw_off(tty, &old, &mask);
    return row;
}

/* Place les infos à côté du logo (side) ou en dessous : le logo occupe
 * les lignes PAD_TOP .. PAD_TOP + H - 1, les infos sont centrées en hauteur
 * à sa droite (décalées d'autant de colonnes, y compris dans les sauts de
 * colonne ESC[nG de fastfetch), ou bien commencent sous lui. */
static char *compose(const char *info, int in, int side) {
    int logo_rows = PAD_TOP + H + 1;
    int total = side ? (logo_rows > in ? logo_rows : in) : logo_rows + in;
    int first = side ? (total - in + 1) / 2 : logo_rows;     /* ligne des infos */
    int off = side ? PAD_LEFT + W + PAD_RIGHT : 0;
    size_t cap = strlen(info) * 2 + (size_t)total * (off + 2) + 64;
    char *o = malloc(cap), *p = o;
    if (!o) return NULL;
    const char *l = info;
    for (int r = 0; r < total; r++) {
        if (r >= first && *l) {
            const char *e = strchr(l, '\n');
            if (!e) e = l + strlen(l);
            p += sprintf(p, "%*s", off, "");
            for (const char *q = l; q < e;) {
                /* ESC [ n G : colonne absolue, à décaler */
                int n, len;
                if (q[0] == 0x1b && q[1] == '[' && sscanf(q + 2, "%d%n", &n, &len) == 1 && q[2 + len] == 'G') {
                    p += sprintf(p, "\033[%dG", n + off);
                    q += 3 + len;
                } else {
                    *p++ = *q++;
                }
            }
            l = *e ? e + 1 : e;
        }
        *p++ = '\n';
    }
    *p = 0;
    return o;
}

/* ---- mise en page --------------------------------------------------------
 * Tout dépend de la taille du terminal : le plus grand dessin qui tienne, les
 * infos à côté ou dessous, et ce qui n'entre pas est laissé de côté plutôt
 * que replié. Au redimensionnement le terminal replie les lignes, et l'invite
 * appartient à fish : l'animation prépare donc l'écran complet dans un
 * fichier, réveille fish par SIGWINCH, et fish (__ff_anim_resize) l'affiche
 * puis replace son invite en dessous. Il vide le fichier pour dire que c'est
 * fait. */
#define INVITE 3                    /* lignes gardées pour l'invite */

typedef struct { int w, side, info; } plan;

/* iw, in : largeur et hauteur des infos */
static plan make_plan(int cols, int rows, int iw, int in) {
    int avail = rows - INVITE, side = 0, under = 0, alone = 0;
    for (int w = WMIN; w <= WMAX; w += 2) {
        int hl = w / 2 + PAD_TOP + 1;
        if (PAD_LEFT + w > cols || hl > avail) break;
        alone = w;
        if (PAD_LEFT + w + PAD_RIGHT + iw <= cols && in <= avail) side = w;
        if (iw <= cols && hl + in <= avail) under = w;
    }
    if (side && (side >= 40 || side >= under)) return (plan){ side, 1, 1 };
    if (under) return (plan){ under, 0, 1 };
    if (iw <= cols && in <= avail) return (plan){ 0, 0, 1 };
    return (plan){ alone, 0, 0 };
}

/* Applique un plan ; rend le texte à afficher, sans le dessin. */
static char *apply_plan(plan p, const char *info, int in) {
    set_size(p.w);
    if (!p.w) return strdup(p.info ? info : "");
    return compose(p.info ? info : "", p.info ? in : 0, p.side);
}

static void render_all(double t) {
    if (W) render(t);
    else render_info(t);
}

static int same_size(const struct winsize *a, const struct winsize *b) {
    return a->ws_col == b->ws_col && a->ws_row == b->ws_row;
}

/* Prépare l'écran complet pour fish, curseur sous le dessin. */
static int hand_over(const char *path, int top, int row, pid_t fish) {
    char tmp[PATH_MAX + 32];
    snprintf(tmp, sizeof tmp, "%s.tmp", path);
    int fd = open(tmp, O_WRONLY | O_CREAT | O_TRUNC, 0600);
    if (fd < 0) return 0;
    size_t len = screen_text(top);
    char end[32];
    int n = snprintf(end, sizeof end, ESC "0m" ESC "%d;1H", row);
    int ok = write_all(fd, ESC "0m" ESC "H" ESC "2J", 11) && write_all(fd, screen_buf, len) &&
             write_all(fd, end, (size_t)n);
    close(fd);
    if (!ok || rename(tmp, path) != 0) { unlink(tmp); return 0; }
    return kill(fish, SIGWINCH) == 0;
}

/* ---- main --------------------------------------------------------------- */

int main(int argc, char **argv) {
    if ((argc == 3 || argc == 4) && strcmp(argv[1], "--frame") == 0) {
        int t = open("/dev/tty", O_RDWR | O_NOCTTY);
        query_palette(t);
        pick_scene(1);
        int width = argc == 4 ? atoi(argv[3]) : WMAX;
        set_size(width < WMIN || width > WMAX ? WMAX : width & ~1);
        double moment = strtod(argv[2], NULL);
        render(0 <= moment && moment < INT_MAX ? moment : 0);
        for (int y = 0; y < H; y++) printf("%s\n", rows_buf[y]);
        return 0;
    }

    int tty = open("/dev/tty", O_RDWR | O_NOCTTY);
    struct winsize ws = {0};
    int ok = tty >= 0 && isatty(STDOUT_FILENO) &&
             ioctl(tty, TIOCGWINSZ, &ws) == 0 && ws.ws_col > 0;
    if (!ok) {
        fflush(stdout);
        execlp("fastfetch", "fastfetch", (char *)NULL);
        return 1;
    }

    /* les infos seules : fish les envoie sur l'entrée (lancé par fish,
     * fastfetch reconnaît bien le shell et le terminal) ; sinon on lance
     * fastfetch nous-mêmes */
    char *info = !isatty(STDIN_FILENO) ? read_all(stdin)
               : run("fastfetch --pipe false --logo-type none");
    if (!info) return 1;
    int iw, in;
    measure(info, &iw, &in);

    /* la console texte n'a ni ces caractères ni ces couleurs */
    const char *term = getenv("TERM");
    if (!term || strcmp(term, "linux") == 0 || strcmp(term, "dumb") == 0) {
        fputs(info, stdout);
        return 0;
    }
    pick_scene(0);
    query_palette(tty);
    /* l'écran n'est à nous que si rien ne le précède : sinon, pas question de
     * l'effacer pour refaire la mise en page */
    int fresh = cursor_row(tty) == 1;
    ioctl(tty, TIOCGWINSZ, &ws);
    char *out = apply_plan(make_plan(ws.ws_col, ws.ws_row, iw, in), info, in);
    if (!out) {
        fputs(info, stdout);
        return 0;
    }
    int w, n;
    measure(out, &w, &n);
    if (PAD_LEFT + W > w) w = PAD_LEFT + W;
    fputs(out, stdout);
    fflush(stdout);

    /* ligne absolue du haut du logo ; il faut que l'invite tienne en dessous
     * sans faire défiler l'écran */
    int row = cursor_row(tty);
    int top = row - (n - PAD_TOP);
    const char *rt = getenv("XDG_RUNTIME_DIR");
    struct winsize cur = ws;
    ioctl(tty, TIOCGWINSZ, &cur);
    /* Hyprland retaille souvent la fenêtre juste après son ouverture */
    int moved = !same_size(&cur, &ws);
    /* sans dossier privé, fish ne saurait pas qui arrêter : pas d'animation */
    if (!rt || !*rt || (!(fresh && moved) && (row < 1 || top < 1 || row + 2 > ws.ws_row))) {
        still = 1;
        render_all(T_REST);         /* pas d'animation : l'image finale */
        if (W) draw_at(tty, top < 1 ? 1 : top);
        return 0;
    }
    parse_info(out);                /* le texte, pour l'animer */
    free(out);
    irow0 = top - PAD_TOP;
    render_all(0);
    if (!moved) draw_at(tty, top);

    /* la suite en tâche de fond : fish affiche son invite tout de suite */
    pid_t fish = getppid();
    pid_t fish_pg = getpgid(fish);
    pid_t child = fork();
    if (child < 0) {
        still = 1;
        render_all(T_REST);
        if (!moved) draw_at(tty, top);
    }
    if (child != 0) return 0;

    signal(SIGTTOU, SIG_IGN);           /* écrire depuis l'arrière-plan */
    signal(SIGINT, SIG_IGN);
    struct sigaction sa = {0};
    sa.sa_handler = on_signal;
    sigaction(SIGTERM, &sa, NULL);
    sigaction(SIGHUP, &sa, NULL);
    int devnull = open("/dev/null", O_RDWR);
    dup2(devnull, 0); dup2(devnull, 1); dup2(devnull, 2);

    char pidfile[PATH_MAX], page[PATH_MAX + 8];
    snprintf(pidfile, sizeof pidfile, "%s/fastfetch-anim.%d", rt, (int)fish);
    snprintf(page, sizeof page, "%s.ecran", pidfile);
    unlink(page);
    FILE *pf = fopen(pidfile, "w");
    if (pf) { fprintf(pf, "%d\n", (int)getpid()); fclose(pf); }
    else stop_flag = 1;                 /* introuvable pour fish : image finale */

    const char *max = getenv("ANIM_DUREE");
    char *rest;
    double limit = max ? strtod(max, &rest) : DUREE;
    if (max && (rest == max || *rest)) limit = DUREE;
    double start = now(), since = 0, asked = 0;
    int armed = 0;      /* fish a repris la main (fin du greeting) */
    int away = 0;       /* images de suite avec un autre programme devant */
    int valid = !moved; /* l'écran correspond à la mise en page */
    struct winsize seen = ws;           /* dernière taille vue */
    while (!stop_flag) {
        /* fish fermé ou un programme au premier plan */
        if (kill(fish, 0) != 0) break;
        if (ioctl(tty, TIOCGWINSZ, &cur) != 0) { valid = 0; break; }
        if (tcgetpgrp(tty) == fish_pg) { armed = 1; away = 0; }
        else if (armed && ++away > 3) { valid = 0; break; }

        if (!same_size(&cur, &seen)) { seen = cur; since = now(); }
        if (!same_size(&cur, &ws) || !valid) {
            if (!fresh) {
                /* on ne peut pas refaire l'écran : on continue tant que les
                 * lignes ne se replient pas et que rien n'a défilé */
                if (cur.ws_col < w || row + 2 > cur.ws_row) { valid = 0; break; }
                ws = cur;
                continue;
            }
            valid = 0;
            struct stat st;
            if (asked > 0) {
                if (stat(page, &st) == 0 && st.st_size == 0) {      /* fish l'a affiché */
                    unlink(page);
                    asked = 0;
                    valid = same_size(&cur, &ws);
                    continue;
                }
                if (now() - asked > 2) break;       /* fish ne répond pas */
            } else if (armed && now() - since > 0.12) {     /* la taille s'est posée */
                ws = cur;
                out = apply_plan(make_plan(ws.ws_col, ws.ws_row, iw, in), info, in);
                if (!out) break;
                measure(out, &w, &n);
                parse_info(out);
                free(out);
                irow0 = 1; top = 1 + PAD_TOP; row = n + 1;
                render_all(now() - start);
                if (!hand_over(page, top, row, fish)) break;
                asked = now();
            }
            usleep(15000);
            continue;
        }

        if (!still && limit > 0 && now() - start > limit) {
            still = 1;                              /* figée, mais toujours là */
            render_all(now() - start);
            if (!draw_at(tty, top)) break;
        }
        if (still) {
            if (!fresh) break;                      /* plus rien à adapter */
            usleep(100000);
            continue;
        }
        render_all(now() - start);
        /* la fenêtre a pu changer pendant le calcul */
        if (ioctl(tty, TIOCGWINSZ, &cur) != 0) break;
        if (same_size(&cur, &ws) && !draw_at(tty, top)) break;
        usleep(1000000 / FPS);
    }
    /* image finale, sauf si l'écran a pu changer sous nos pieds */
    if (stop_flag && valid && !still && kill(fish, 0) == 0 &&
        ioctl(tty, TIOCGWINSZ, &cur) == 0 && same_size(&cur, &ws)) {
        still = 1;
        render_all(fmax(T_REST, now() - start));
        draw_at(tty, top);
    }
    unlink(page);
    unlink(pidfile);
    return 0;
}

// XSP: sending and receiving.  See xsp.h.

#include "xsp.h"
#include <math.h>
#include <string.h>

const xsp_timing_t xsp_profiles[2] = {
    { 128.0f, 48.0f, 68.0f },     // 0, safe: the step proven on hardware
    {  96.0f, 32.0f, 40.0f },     // 1, fast: a target until bring-up
};

uint16_t xsp_crc16(uint16_t crc, const uint8_t *p, int n) {
    while (n--) {
        crc ^= (uint16_t)(*p++) << 8;
        for (int i = 0; i < 8; i++)
            crc = (crc & 0x8000) ? (uint16_t)((crc << 1) ^ 0x1021) : (uint16_t)(crc << 1);
    }
    return crc;
}

uint8_t xsp_hdr_check(const uint8_t *h) {
    return (uint8_t)(h[0] + h[1] + h[2] + h[3] + h[4] + XSP_HDR_KEY);
}

// ---- sending ---------------------------------------------------------------

static void send_byte(const xsp_timing_t *t, uint8_t b, xsp_emit_fn emit, void *ctx) {
    for (int i = 0; i < 4; i++) {
        int k = (b >> (6 - 2 * i)) & 3;
        emit(ctx, t->B + (i == 0 ? t->E : 0.0f) + (float)k * t->D);
    }
}

void xsp_send(const xsp_timing_t *t, uint8_t type, uint8_t seq,
              const uint8_t *payload, int len, int pre, int train,
              xsp_emit_fn emit, void *ctx) {
    uint8_t hdr[XSP_HDR_LEN];
    hdr[0] = XSP_MAGIC;
    hdr[1] = type;
    hdr[2] = seq;
    hdr[3] = (uint8_t)(len & 0xFF);
    hdr[4] = (uint8_t)(len >> 8);
    hdr[5] = xsp_hdr_check(hdr);
    uint16_t crc = xsp_crc16(0xFFFF, hdr, XSP_HDR_LEN);
    crc = xsp_crc16(crc, payload, len);

    for (int i = 0; i < pre; i++) emit(ctx, XSP_P);
    emit(ctx, XSP_SYNC);
    emit(ctx, XSP_P);                                   // guard
    if (train) {
        for (int i = 0; i < XSP_TRAIN; i++) emit(ctx, t->B);
        for (int i = 0; i < XSP_TRAIN; i++) emit(ctx, t->B + 3.0f * t->D);
    }
    for (int i = 0; i < XSP_HDR_LEN; i++) send_byte(t, hdr[i], emit, ctx);
    for (int i = 0; i < XSP_GAP; i++) emit(ctx, XSP_P);
    for (int i = 0; i < len; i++) send_byte(t, payload[i], emit, ctx);
    send_byte(t, (uint8_t)(crc >> 8), emit, ctx);
    send_byte(t, (uint8_t)(crc & 0xFF), emit, ctx);
    for (int i = 0; i < XSP_TAIL; i++) emit(ctx, XSP_P);
}

// ---- receiving -------------------------------------------------------------

// A preamble half from an unknown console: P at 1.66-1.79 MHz is 112-120 us.
#define PRE_MIN_NS  85000.0f
#define PRE_MAX_NS 150000.0f

void xsp_rx_init(xsp_rx_t *r, int trained, const xsp_timing_t *t,
                 float cpu_hz, xsp_stats_t *st) {
    memset(r, 0, sizeof *r);
    r->trained = trained;
    if (t) r->t = *t;
    r->cpu_hz = cpu_hz;
    r->st = st;
    r->payload = r->buf + XSP_HDR_LEN;
    xsp_rx_reset(r);
}

void xsp_rx_reset(xsp_rx_t *r) {
    r->state = XR_HUNT;
    r->pre_n = 0;
    r->pre_sum_ns = 0.0f;
    r->pre_avg_ns = 0.0f;
}

static int pre_ok(const xsp_rx_t *r, float ns) {
    if (r->trained) return ns >= PRE_MIN_NS && ns <= PRE_MAX_NS;
    float p = XSP_P * 1e9f / r->cpu_hz;
    return ns >= 0.85f * p && ns <= 1.15f * p;
}

static void pre_start(xsp_rx_t *r, float ns) {
    r->pre_n = 0;
    r->pre_sum_ns = 0.0f;
    if (pre_ok(r, ns)) {
        r->pre_n = 1;
        r->pre_sum_ns = ns;
        r->pre_avg_ns = ns;
    }
}

static void lost(xsp_rx_t *r, uint32_t *counter) {
    if (counter) (*counter)++;
    xsp_rx_reset(r);
}

int xsp_rx_feed(xsp_rx_t *r, uint32_t half_ns) {
    float ns = (float)half_ns;
    if (r->st) r->st->halves++;

    if (r->state == XR_HUNT) {
        if (r->pre_n > 0 && pre_ok(r, ns) &&
            fabsf(ns - r->pre_avg_ns) <= 0.15f * r->pre_avg_ns) {
            r->pre_n++;
            r->pre_sum_ns += ns;
            r->pre_avg_ns = r->pre_sum_ns / (float)r->pre_n;
            if (r->pre_n == XSP_PRE_NEED && r->st) r->st->preambles++;
            return 0;
        }
        if (r->pre_n >= XSP_PRE_NEED && ns >= 2.2f * r->pre_avg_ns &&
            ns <= 3.8f * r->pre_avg_ns) {
            if (r->trained) r->cpu_hz = XSP_P / (r->pre_avg_ns * 1e-9f);
            if (r->st) r->st->syncs++;
            r->state = XR_GUARD;
            return 0;
        }
        pre_start(r, ns);
        return 0;
    }

    float cyc = ns * r->cpu_hz * 1e-9f;

    switch (r->state) {
    case XR_GUARD:
        if (cyc < 0.5f * XSP_P || cyc > 1.6f * XSP_P) {
            lost(r, r->st ? &r->st->guard_bad : 0);
            pre_start(r, ns);
            return 0;
        }
        r->tr_n = 0;
        r->half_i = 0;
        r->nbytes = 0;
        r->need = XSP_HDR_LEN;
        r->cur = 0;
        r->state = r->trained ? XR_TRAIN : XR_HDR;
        return 0;

    case XR_TRAIN: {
        r->tr[r->tr_n++] = cyc;
        if (r->tr_n < 2 * XSP_TRAIN) return 0;
        float b = 0.0f, b3 = 0.0f;
        for (int i = 0; i < XSP_TRAIN; i++) {
            b += r->tr[i];
            b3 += r->tr[XSP_TRAIN + i];
        }
        b /= XSP_TRAIN;
        b3 /= XSP_TRAIN;
        float d = (b3 - b) / 3.0f;
        int bad = !(b >= 16.0f && d >= 8.0f);
        for (int i = 0; i < XSP_TRAIN && !bad; i++)
            if (fabsf(r->tr[i] - b) > d / 3.0f || fabsf(r->tr[XSP_TRAIN + i] - b3) > d / 3.0f)
                bad = 1;
        if (bad) {
            lost(r, r->st ? &r->st->train_bad : 0);
            return 0;
        }
        r->t.B = b;
        r->t.D = d;
        r->t.E = 0.0f;                 // the console's sender needs no E
        r->state = XR_HDR;
        return 0;
    }

    case XR_GAP:
        if (cyc < 0.5f * XSP_P || cyc > 1.6f * XSP_P) {
            lost(r, r->st ? &r->st->gap_bad : 0);
            return 0;
        }
        if (++r->gap_n == XSP_GAP) {
            r->state = XR_BODY;
            r->half_i = 0;
            r->cur = 0;
            r->need = XSP_HDR_LEN + r->len + 2;
        }
        return 0;

    case XR_HDR:
    case XR_BODY: {
        float base = r->t.B + (r->half_i == 0 ? r->t.E : 0.0f);
        float x = (cyc - base) / r->t.D;
        long k = lroundf(x);
        if (k < 0 || k > 3 || fabsf(x - (float)k) > 0.4f) {
            lost(r, r->st ? &r->st->lost : 0);
            pre_start(r, ns);
            return 0;
        }
        r->cur = (uint8_t)(r->cur << 2 | (uint8_t)k);
        if (++r->half_i < 4) return 0;
        r->half_i = 0;
        r->buf[r->nbytes++] = r->cur;
        r->cur = 0;
        if (r->nbytes < r->need) return 0;

        if (r->state == XR_HDR) {
            const uint8_t *h = r->buf;
            int len = h[3] | h[4] << 8;
            if (h[0] != XSP_MAGIC || (h[1] != XSP_T_REQUEST && h[1] != XSP_T_REPLY) ||
                len > XSP_MAX_PAYLOAD || h[5] != xsp_hdr_check(h)) {
                lost(r, r->st ? &r->st->hdr_bad : 0);
                return 0;
            }
            r->type = h[1];
            r->seq = h[2];
            r->len = len;
            r->gap_n = 0;
            r->state = XR_GAP;
            return 0;
        }

        // the whole packet
        int n = XSP_HDR_LEN + r->len;
        uint16_t crc = xsp_crc16(0xFFFF, r->buf, n);
        uint16_t got = (uint16_t)(r->buf[n] << 8 | r->buf[n + 1]);
        xsp_rx_reset(r);
        if (crc != got) {
            if (r->st) r->st->crc_bad++;
            return 0;
        }
        if (r->st) r->st->ok++;
        return 1;
    }
    }
    return 0;
}

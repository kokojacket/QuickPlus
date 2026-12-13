#include "Engine.h"
#include "mpv/render.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>

static const char *keys[] = {
    "dwidth", "dheight", "time-pos", "duration", "eof-reached", "audio-params/samplerate"
};
enum { KEY_COUNT = sizeof(keys) / sizeof(keys[0]), TITLE = 20, ARTIST, LOAD, SEEK, TRACKS };
typedef struct {
    int id, subtitle, selected;
    char title[160], lang[32];
} TrackInfo;
typedef struct {
    mpv_handle *m;
    mpv_render_context *r;
    double values[KEY_COUNT];
    int started, audioOnly, error;
    char title[512], artist[512];
    int trackCount;
    TrackInfo tracks[64];
} Player;

void playerClose(void *state) {
    Player *p = state;
    if (!p) return;
    if (p->r) mpv_render_context_free(p->r);
    if (p->m) mpv_terminate_destroy(p->m);
    free(p);
}

static void *create(int silent, int startPaused, int audioOnly) {
    Player *p = calloc(1, sizeof(Player));
    if (!p) return NULL;
    p->audioOnly = audioOnly;
    mpv_handle *m = p->m = mpv_create();
    if (!m) goto error;
    mpv_set_option_string(m, "vo", "libmpv");
    mpv_set_option_string(m, "keep-open", "yes");
    mpv_set_option_string(m, "config", "no");
    mpv_set_option_string(m, "load-scripts", "no");
    mpv_set_option_string(m, "ytdl", "no");
    mpv_set_option_string(m, "sub-auto", "no");
    mpv_set_option_string(m, "audio-file-auto", "no");
    mpv_set_option_string(m, "access-references", "no");
    mpv_set_option_string(m, "demuxer-lavf-o", "protocol_whitelist=[file,pipe]");
    if (startPaused && mpv_set_option_string(m, "pause", "yes") < 0) goto error;
    if (silent == 2 || audioOnly) {
        mpv_set_option_string(m, "sub", "no");
        mpv_set_option_string(m, "demuxer", "lavf");
        mpv_set_option_string(m, "demuxer-lavf-o", "protocol_whitelist=[file]");
    }
    if (silent == 2) {
        mpv_set_option_string(m, "audio", "no");
        mpv_set_option_string(m, "vd-lavc-threads", "2");
    }
    if (audioOnly && mpv_set_option_string(m, "vid", "no") < 0) goto error;
    if (silent && mpv_set_option_string(m, "ao", "null") < 0) goto error;
    if (mpv_initialize(m) < 0) goto error;
    if (!audioOnly) {
        mpv_render_param options[] = {{MPV_RENDER_PARAM_API_TYPE, MPV_RENDER_API_TYPE_SW}, {0}};
        if (mpv_render_context_create(&p->r, m, options) < 0) goto error;
    } else {
        mpv_observe_property(m, TITLE, "media-title", MPV_FORMAT_STRING);
        mpv_observe_property(m, ARTIST, "metadata/by-key/artist", MPV_FORMAT_STRING);
    }
    if (silent != 2) mpv_observe_property(m, TRACKS, "track-list", MPV_FORMAT_NODE);
    // Synchronous property queries on the render thread can stall until mpv's
    // video output times out waiting for that same thread to render a frame.
    for (int i = 0; i < KEY_COUNT; i++) {
        if (mpv_observe_property(m, i + 1, keys[i], i == 4 ? MPV_FORMAT_FLAG : MPV_FORMAT_DOUBLE) < 0)
            goto error;
    }
    return p;
error:
    playerClose(p);
    return NULL;
}

void *playerCreate(int silent, int startPaused) { return create(silent, startPaused, 0); }
void *playerCreateAudio(int silent) { return create(silent, 1, 1); }

int playFile(void *state, const char *path) {
    Player *p = state;
    const char *args[] = {"loadfile", path, "replace", NULL};
    return mpv_command_async(p->m, LOAD, args);
}

// Copy the fields needed by the menu before the next mpv event invalidates
// the property. Do not read mpv synchronously while the UI is tracking a menu.
static void updateTracks(Player *p, mpv_event_property *prop) {
    p->trackCount = 0;
    if (prop->format != MPV_FORMAT_NODE) return;
    mpv_node *root = prop->data;
    if (root->format != MPV_FORMAT_NODE_ARRAY) return;
    mpv_node_list *array = root->u.list;
    for (int n = 0; n < array->num && p->trackCount < 64; n++) {
        if (array->values[n].format != MPV_FORMAT_NODE_MAP) continue;
        mpv_node_list *map = array->values[n].u.list;
        TrackInfo track = {0};
        const char *type = "";
        for (int i = 0; i < map->num; i++) {
            mpv_node v = map->values[i];
            const char *key = map->keys[i];
            if (!strcmp(key, "id") && v.format == MPV_FORMAT_INT64 && v.u.int64 <= INT32_MAX)
                track.id = (int)v.u.int64;
            if (!strcmp(key, "selected") && v.format == MPV_FORMAT_FLAG) track.selected = v.u.flag;
            if (v.format != MPV_FORMAT_STRING) continue;
            if (!strcmp(key, "type")) type = v.u.string;
            if (!strcmp(key, "title")) strlcpy(track.title, v.u.string, sizeof(track.title));
            if (!strcmp(key, "lang")) strlcpy(track.lang, v.u.string, sizeof(track.lang));
        }
        track.subtitle = !strcmp(type, "sub");
        if (track.id > 0 && (track.subtitle ? !p->audioOnly : !strcmp(type, "audio")))
            p->tracks[p->trackCount++] = track;
    }
}

int playerTrack(void *state, int index, int *subtitle, int *selected,
                const char **title, const char **lang) {
    Player *p = state;
    if (index < 0 || index >= p->trackCount) return 0;
    TrackInfo *t = &p->tracks[index];
    *subtitle = t->subtitle;
    *selected = t->selected;
    *title = t->title;
    *lang = t->lang;
    return t->id;
}

int selectTrack(void *state, int subtitle, int id) {
    mpv_handle *m = ((Player *)state)->m;
    if (subtitle && id == 0) {
        char *no = "no";
        return mpv_set_property_async(m, 0, "sid", MPV_FORMAT_STRING, &no);
    }
    int64_t value = id;
    return mpv_set_property_async(m, 0, subtitle ? "sid" : "aid", MPV_FORMAT_INT64, &value);
}

// Only file failures are fatal. A failed async property write or unavailable
// seek must not tear down a working player (e.g. a non-seekable stream).
int failed(void *state) {
    Player *p = state;
    for (;;) {
        mpv_event *e = mpv_wait_event(p->m, 0);
        if (!e->event_id) return p->error;
        if (e->event_id == MPV_EVENT_PROPERTY_CHANGE) {
            mpv_event_property *prop = e->data;
            if (e->reply_userdata >= 1 && e->reply_userdata <= KEY_COUNT) {
                double v = 0;
                if (prop->format == MPV_FORMAT_DOUBLE) v = *(double *)prop->data;
                if (prop->format == MPV_FORMAT_FLAG) v = *(int *)prop->data;
                p->values[e->reply_userdata - 1] = isfinite(v) ? v : 0;
            } else if (e->reply_userdata == TRACKS) {
                updateTracks(p, prop);
            } else if (e->reply_userdata == TITLE || e->reply_userdata == ARTIST) {
                const char *s = prop->format == MPV_FORMAT_STRING ? *(char **)prop->data : "";
                strlcpy(e->reply_userdata == TITLE ? p->title : p->artist, s ? s : "", sizeof(p->title));
            }
        }
        if (e->event_id == MPV_EVENT_PLAYBACK_RESTART) p->started = 1;
        if (e->event_id == MPV_EVENT_COMMAND_REPLY && e->reply_userdata == LOAD && e->error < 0)
            p->error = e->error;
        if (e->event_id == MPV_EVENT_END_FILE) {
            mpv_event_end_file *end = e->data;
            if (end->reason == MPV_END_FILE_REASON_ERROR)
                p->error = end->error < 0 ? end->error : MPV_ERROR_LOADING_FAILED;
        }
    }
}

const char *playerErrorString(int code) { return mpv_error_string(code); }
const char *audioTitle(void *state) { return ((Player *)state)->title; }
const char *audioArtist(void *state) { return ((Player *)state)->artist; }
int audioReady(void *state) {
    Player *p = state;
    return p->audioOnly && p->started && number(p, "audio-params/samplerate") > 0;
}

double number(void *state, const char *key) {
    for (int i = 0; i < KEY_COUNT; i++)
        if (!strcmp(keys[i], key)) return ((Player *)state)->values[i];
    return 0;
}

void change(void *state, const char *key, double v) {
    mpv_set_property_async(((Player *)state)->m, 0, key, MPV_FORMAT_DOUBLE, &v);
}

int seekTo(void *state, double position, int exact) {
    if (!isfinite(position) || position < 0) return MPV_ERROR_INVALID_PARAMETER;
    mpv_node args[] = {
        {.format = MPV_FORMAT_STRING, .u.string = "seek"},
        {.format = MPV_FORMAT_DOUBLE, .u.double_ = position},
        {.format = MPV_FORMAT_STRING, .u.string = exact ? "absolute+exact" : "absolute+keyframes"}
    };
    mpv_node_list list = {.num = 3, .values = args};
    mpv_node command = {.format = MPV_FORMAT_NODE_ARRAY, .u.list = &list};
    return mpv_command_node_async(((Player *)state)->m, SEEK, &command);
}

int frame(void *state, int w, int h, void *pixels, int force) {
    Player *p = state;
    if (!p->r || (!(mpv_render_context_update(p->r) & MPV_RENDER_UPDATE_FRAME) && !force)) return 0;
    int size[] = {w, h};
    size_t stride = ((w + 15) / 16) * 64;
    mpv_render_param params[] = {
        {MPV_RENDER_PARAM_SW_SIZE, size}, {MPV_RENDER_PARAM_SW_FORMAT, "rgb0"},
        {MPV_RENDER_PARAM_SW_STRIDE, &stride}, {MPV_RENDER_PARAM_SW_POINTER, pixels}, {0}
    };
    return mpv_render_context_render(p->r, params) >= 0;
}

int setPaused(void *state, int value) {
    return mpv_set_property_async(((Player *)state)->m, 0, "pause", MPV_FORMAT_FLAG, &value);
}

int ready(void *state, int force) {
    Player *p = state;
    return p->r && ((mpv_render_context_update(p->r) & MPV_RENDER_UPDATE_FRAME) || force);
}

void clearLoop(void *state) {
    mpv_handle *m = ((Player *)state)->m;
    char *no = "no";
    mpv_set_property_async(m, 0, "ab-loop-a", MPV_FORMAT_STRING, &no);
    mpv_set_property_async(m, 0, "ab-loop-b", MPV_FORMAT_STRING, &no);
}

// Acknowledge pending frames while waiting for the video geometry or
// displaying the animated opening snapshot. Keep the most recent frame.
void drainFrame(void *state) {
    Player *p = state;
    if (!p->r || !(mpv_render_context_update(p->r) & MPV_RENDER_UPDATE_FRAME)) return;
    int skip = 1;
    mpv_render_param params[] = {{MPV_RENDER_PARAM_SKIP_RENDERING, &skip}, {0}};
    mpv_render_context_render(p->r, params);
}

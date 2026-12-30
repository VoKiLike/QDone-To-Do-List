/* Host-only smoke tool: feed raw mono float32 little-endian 16kHz speech into
 * the actual pinned TinyASR streaming API. Never built into QDone's APK. */
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include "tinyasr.h"

static int emit(const char *json, int *saw_words) {
    if (!json) {
        fputs("null native event payload\n", stderr);
        return 0;
    }
    puts(json);
    if (strstr(json, "\"type\":\"commit\"") && strstr(json, "\"text\":"))
        *saw_words = 1;
    return 1;
}

int main(int argc, char **argv) {
    if (argc != 4) {
        fprintf(stderr, "usage: %s <model.tzf> <vad.onnx> <speech.f32>\n", argv[0]);
        return 2;
    }
    char err[512] = {0};
    tinyasr_models *m = tinyasr_load_file(argv[1], argv[2], err, sizeof err);
    if (!m) {
        fprintf(stderr, "load failed: %s\n", err);
        return 3;
    }
    if (tinyasr_version() != 10) {
        fputs("unexpected C API version\n", stderr);
        tinyasr_free(m);
        return 4;
    }
    tinyasr_set_threads(m, 1);
    tinyasr_session *s = tinyasr_session_new(m, "ru", NULL, 4, 0, err, sizeof err);
    if (!s) {
        fprintf(stderr, "session failed: %s\n", err);
        tinyasr_free(m);
        return 5;
    }
    FILE *f = fopen(argv[3], "rb");
    if (!f) {
        perror("speech file");
        tinyasr_session_free(s);
        tinyasr_free(m);
        return 6;
    }
    float pcm[1600]; /* 100 ms */
    size_t n, total = 0;
    int saw_words = 0, ok = 1;
    while ((n = fread(pcm, sizeof(float), 1600, f)) != 0) {
        total += n;
        if (!emit(tinyasr_session_push(s, pcm, n), &saw_words)) {
            ok = 0;
            break;
        }
    }
    if (ferror(f)) ok = 0;
    if (ok) ok = emit(tinyasr_session_finish(s), &saw_words);
    fclose(f);
    tinyasr_session_free(s);
    tinyasr_free(m);
    fprintf(stderr, "samples=%zu, finalized words=%d\n", total, saw_words);
    return ok && total && saw_words ? 0 : 7;
}

/*
 * SpeechHost.exe - x64 helper that owns Prism (speech) and miniaudio (audio cues) for the
 * 32-bit game (START_HERE 8.3, 13.7).
 *
 * Usage: SpeechHost.exe --pipe \\.\pipe\IsaacAccess-<pid> --pid <gamePid>
 *        SpeechHost.exe --test "text"     (speaks once and exits; for smoke tests)
 *
 * Reads newline-delimited UTF-8 commands from the pipe:
 *   say <0|1> <text>                      speak (1 = interrupt; the mod sends 0 by default)
 *   stop                                  stop speech
 *   cue <name> <pan> <pitch> <gain> <muffled>
 *                                         one-shot cue from cues/<name>.wav
 *                                         pan -1..1, pitch multiplier, gain 0..1, muffled 0|1
 *   loop <slot> <name> <pan> <pitch> <gain> <muffled>
 *                                         start or update a looping voice in slot 0..15
 *   unloop <slot>                         fade out and stop a looping voice
 *   volume <0..1>                         master cue volume
 *   silence                               stop every cue voice
 *   quit
 *
 * Exits when the pipe closes or the game process ends. Logs to speechhost.log next to the exe.
 * One thread (the main thread) owns the Prism backend; miniaudio owns its callback thread.
 */

#define WIN32_LEAN_AND_MEAN
#define _CRT_SECURE_NO_WARNINGS
#include <windows.h>
#include <shellapi.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdarg.h>
#include <stdbool.h>
#include <stdint.h>

#include "prism.h"

#define MINIAUDIO_IMPLEMENTATION
#define MA_NO_ENCODING
#define MA_NO_GENERATION
#include "miniaudio.h"

#define MAX_CUES 128
#define VOICES_PER_CUE 6
#define LOOP_SLOTS 16
#define MUFFLE_CUTOFF_HZ 900.0

static FILE *g_log = NULL;
static WCHAR g_exeDir[MAX_PATH];

static void logf_(const char *fmt, ...) {
    if (!g_log) return;
    SYSTEMTIME t;
    GetLocalTime(&t);
    fprintf(g_log, "%02d:%02d:%02d.%03d ", t.wHour, t.wMinute, t.wSecond, t.wMilliseconds);
    va_list ap;
    va_start(ap, fmt);
    vfprintf(g_log, fmt, ap);
    va_end(ap);
    fputc('\n', g_log);
    fflush(g_log);
}

/* ---------------------------------------------------------------- speech */

static PrismContext *g_prism = NULL;
static PrismBackend *g_backend = NULL;
static uint64_t g_features = 0;
static ULONGLONG g_lastRecreate = 0;

static void speech_create_backend(void) {
    if (!g_prism) return;
    if (g_backend) { prism_backend_free(g_backend); g_backend = NULL; }
    g_backend = prism_registry_create_best(g_prism);
    if (g_backend) {
        g_features = prism_backend_get_features(g_backend);
        logf_("speech backend: %s (features 0x%llx)", prism_backend_name(g_backend), (unsigned long long)g_features);
    } else {
        logf_("speech: no backend available");
    }
}

static void speech_init(void) {
    g_prism = prism_init(NULL);
    if (!g_prism) { logf_("prism_init failed"); return; }
    speech_create_backend();
}

static void speech_say(const char *text, bool interrupt) {
    if (!text || !*text) return;
    if (!g_backend) {
        ULONGLONG now = GetTickCount64();
        if (now - g_lastRecreate > 2000) { g_lastRecreate = now; speech_create_backend(); }
        if (!g_backend) return;
    }
    PrismError err;
    if (g_features & PRISM_BACKEND_SUPPORTS_OUTPUT) err = prism_backend_output(g_backend, text, interrupt);
    else err = prism_backend_speak(g_backend, text, interrupt);
    if (err != PRISM_OK) {
        logf_("speak failed: %s", prism_error_string(err));
        /* The screen reader may have been restarted after the game: recreate, rate-limited, retry once. */
        ULONGLONG now = GetTickCount64();
        if (now - g_lastRecreate > 2000) {
            g_lastRecreate = now;
            speech_create_backend();
            if (g_backend) {
                if (g_features & PRISM_BACKEND_SUPPORTS_OUTPUT) prism_backend_output(g_backend, text, interrupt);
                else prism_backend_speak(g_backend, text, interrupt);
            }
        }
    }
}

static void speech_stop(void) {
    if (g_backend && (g_features & PRISM_BACKEND_SUPPORTS_STOP)) {
        PrismError err = prism_backend_stop(g_backend);
        (void)err;
    }
}

static void speech_shutdown(void) {
    if (g_backend) { prism_backend_free(g_backend); g_backend = NULL; }
    if (g_prism) { prism_shutdown(g_prism); g_prism = NULL; }
}

/* ---------------------------------------------------------------- audio */

typedef struct {
    char name[64];
    bool ok;
    ma_sound voices[VOICES_PER_CUE];
    int next;
} Cue;

typedef struct {
    bool active;
    int cue;  /* index into g_cues */
    ma_sound sound;
} LoopSlot;

static ma_engine g_engine;
static bool g_audioOk = false;
static ma_lpf_node g_muffle;
static bool g_muffleOk = false;
static Cue g_cues[MAX_CUES];
static int g_cueCount = 0;
static LoopSlot g_loops[LOOP_SLOTS];

static ma_node *route_target(bool muffled) {
    if (muffled && g_muffleOk) return (ma_node *)&g_muffle;
    return ma_engine_get_endpoint(&g_engine);
}

static void audio_init(void) {
    ma_engine_config cfg = ma_engine_config_init();
    cfg.periodSizeInMilliseconds = 10;
    if (ma_engine_init(&cfg, &g_engine) != MA_SUCCESS) {
        logf_("audio: ma_engine_init failed");
        return;
    }
    g_audioOk = true;
    ma_uint32 channels = ma_engine_get_channels(&g_engine);
    ma_uint32 rate = ma_engine_get_sample_rate(&g_engine);
    ma_lpf_node_config lc = ma_lpf_node_config_init(channels, rate, MUFFLE_CUTOFF_HZ, 2);
    if (ma_lpf_node_init(ma_engine_get_node_graph(&g_engine), &lc, NULL, &g_muffle) == MA_SUCCESS) {
        ma_node_attach_output_bus(&g_muffle, 0, ma_engine_get_endpoint(&g_engine), 0);
        g_muffleOk = true;
    }
    logf_("audio: engine ready, %u ch, %u Hz, muffle %s", channels, rate, g_muffleOk ? "ok" : "unavailable");
}

static int cue_find_or_load(const char *name) {
    for (int i = 0; i < g_cueCount; i++)
        if (strcmp(g_cues[i].name, name) == 0) return g_cues[i].ok ? i : -1;
    if (!g_audioOk || g_cueCount >= MAX_CUES) return -1;
    for (const char *p = name; *p; p++)  /* names are plain identifiers, never paths */
        if (!((*p >= 'a' && *p <= 'z') || (*p >= '0' && *p <= '9') || *p == '_')) return -1;

    Cue *c = &g_cues[g_cueCount];
    memset(c, 0, sizeof *c);
    strncpy_s(c->name, sizeof c->name, name, _TRUNCATE);
    WCHAR path[MAX_PATH * 2];
    _snwprintf_s(path, sizeof path / sizeof path[0], _TRUNCATE, L"%s\\cues\\%hs.wav", g_exeDir, name);
    ma_uint32 flags = MA_SOUND_FLAG_DECODE | MA_SOUND_FLAG_NO_SPATIALIZATION;
    c->ok = true;
    for (int v = 0; v < VOICES_PER_CUE; v++) {
        if (ma_sound_init_from_file_w(&g_engine, path, flags, NULL, NULL, &c->voices[v]) != MA_SUCCESS) {
            for (int k = 0; k < v; k++) ma_sound_uninit(&c->voices[k]);
            c->ok = false;
            logf_("audio: cannot load cue '%s'", name);
            break;
        }
        ma_sound_set_pan_mode(&c->voices[v], ma_pan_mode_pan);
    }
    g_cueCount++;
    return c->ok ? g_cueCount - 1 : -1;
}

static float clampf(float v, float lo, float hi) { return v < lo ? lo : (v > hi ? hi : v); }

static void cue_play(const char *name, float pan, float pitch, float gain, bool muffled) {
    int i = cue_find_or_load(name);
    if (i < 0) return;
    Cue *c = &g_cues[i];
    /* Prefer an idle voice; otherwise steal the next one in round-robin order. */
    int pick = -1;
    for (int k = 0; k < VOICES_PER_CUE; k++) {
        int v = (c->next + k) % VOICES_PER_CUE;
        if (!ma_sound_is_playing(&c->voices[v])) { pick = v; break; }
    }
    if (pick < 0) pick = c->next;
    c->next = (pick + 1) % VOICES_PER_CUE;
    ma_sound *s = &c->voices[pick];
    ma_sound_stop(s);
    ma_sound_seek_to_pcm_frame(s, 0);
    ma_sound_set_pan(s, clampf(pan, -1.f, 1.f));
    ma_sound_set_pitch(s, clampf(pitch, 0.25f, 4.f));
    ma_sound_set_volume(s, clampf(gain, 0.f, 1.f));
    ma_node_attach_output_bus(s, 0, route_target(muffled), 0);
    ma_sound_start(s);
}

static void loop_set(int slot, const char *name, float pan, float pitch, float gain, bool muffled) {
    if (slot < 0 || slot >= LOOP_SLOTS || !g_audioOk) return;
    int i = cue_find_or_load(name);
    if (i < 0) return;
    LoopSlot *L = &g_loops[slot];
    if (L->active && L->cue != i) { ma_sound_stop(&L->sound); ma_sound_uninit(&L->sound); L->active = false; }
    if (!L->active) {
        if (ma_sound_init_copy(&g_engine, &g_cues[i].voices[0], MA_SOUND_FLAG_NO_SPATIALIZATION, NULL, &L->sound) != MA_SUCCESS)
            return;
        ma_sound_set_pan_mode(&L->sound, ma_pan_mode_pan);
        ma_sound_set_looping(&L->sound, MA_TRUE);
        ma_sound_set_volume(&L->sound, 0.f);
        L->cue = i;
        L->active = true;
        ma_node_attach_output_bus(&L->sound, 0, route_target(muffled), 0);
        ma_sound_start(&L->sound);
    } else {
        ma_node_attach_output_bus(&L->sound, 0, route_target(muffled), 0);
        if (!ma_sound_is_playing(&L->sound)) {  /* restarted after unloop */
            ma_sound_set_volume(&L->sound, 0.f);
            ma_sound_start(&L->sound);
        }
    }
    ma_sound_set_pan(&L->sound, clampf(pan, -1.f, 1.f));
    ma_sound_set_pitch(&L->sound, clampf(pitch, 0.25f, 4.f));
    /* Ramp gain so per-frame updates do not click (START_HERE 13.7, smoothing). */
    ma_sound_set_fade_in_milliseconds(&L->sound, -1.f, clampf(gain, 0.f, 1.f), 25);
}

static void loop_stop(int slot) {
    if (slot < 0 || slot >= LOOP_SLOTS) return;
    LoopSlot *L = &g_loops[slot];
    if (!L->active) return;
    ma_sound_stop_with_fade_in_milliseconds(&L->sound, 30);
    /* The slot is reused (and uninitialized) on the next loop_set with a different cue. */
}

static void audio_silence(void) {
    for (int i = 0; i < g_cueCount; i++)
        if (g_cues[i].ok)
            for (int v = 0; v < VOICES_PER_CUE; v++) ma_sound_stop(&g_cues[i].voices[v]);
    for (int s = 0; s < LOOP_SLOTS; s++) loop_stop(s);
}

static void audio_shutdown(void) {
    if (!g_audioOk) return;
    for (int s = 0; s < LOOP_SLOTS; s++)
        if (g_loops[s].active) { ma_sound_uninit(&g_loops[s].sound); g_loops[s].active = false; }
    for (int i = 0; i < g_cueCount; i++)
        if (g_cues[i].ok)
            for (int v = 0; v < VOICES_PER_CUE; v++) ma_sound_uninit(&g_cues[i].voices[v]);
    if (g_muffleOk) ma_lpf_node_uninit(&g_muffle, NULL);
    ma_engine_uninit(&g_engine);
    g_audioOk = false;
}

/* ---------------------------------------------------------------- commands */

static char *next_token(char **p) {
    while (**p == ' ') (*p)++;
    if (!**p) return NULL;
    char *start = *p;
    while (**p && **p != ' ') (*p)++;
    if (**p) { **p = 0; (*p)++; }
    return start;
}

/* Returns false on "quit". */
static bool handle_line(char *line) {
    char *p = line;
    char *cmd = next_token(&p);
    if (!cmd) return true;
    if (strcmp(cmd, "say") == 0) {
        char *intr = next_token(&p);
        while (*p == ' ') p++;
        logf_("say: %s", p);
        speech_say(p, intr && intr[0] == '1');
    } else if (strcmp(cmd, "stop") == 0) {
        speech_stop();
    } else if (strcmp(cmd, "cue") == 0) {
        char *name = next_token(&p), *pan = next_token(&p), *pitch = next_token(&p),
             *gain = next_token(&p), *muf = next_token(&p);
        if (name)
            cue_play(name, pan ? (float)atof(pan) : 0.f, pitch ? (float)atof(pitch) : 1.f,
                     gain ? (float)atof(gain) : 1.f, muf && muf[0] == '1');
    } else if (strcmp(cmd, "loop") == 0) {
        char *slot = next_token(&p), *name = next_token(&p), *pan = next_token(&p),
             *pitch = next_token(&p), *gain = next_token(&p), *muf = next_token(&p);
        if (slot && name)
            loop_set(atoi(slot), name, pan ? (float)atof(pan) : 0.f, pitch ? (float)atof(pitch) : 1.f,
                     gain ? (float)atof(gain) : 1.f, muf && muf[0] == '1');
    } else if (strcmp(cmd, "unloop") == 0) {
        char *slot = next_token(&p);
        if (slot) loop_stop(atoi(slot));
    } else if (strcmp(cmd, "volume") == 0) {
        char *v = next_token(&p);
        if (v && g_audioOk) ma_engine_set_volume(&g_engine, clampf((float)atof(v), 0.f, 1.f));
    } else if (strcmp(cmd, "silence") == 0) {
        audio_silence();
    } else if (strcmp(cmd, "quit") == 0) {
        return false;
    } else {
        logf_("unknown command: %s", cmd);
    }
    return true;
}

/* ---------------------------------------------------------------- main */

static DWORD WINAPI game_watch(LPVOID h) {
    WaitForSingleObject((HANDLE)h, INFINITE);
    logf_("game process ended, exiting");
    if (g_log) fflush(g_log);
    ExitProcess(0);
    return 0;
}

int WINAPI wWinMain(HINSTANCE hi, HINSTANCE hp, LPWSTR cmdLine, int show) {
    (void)hi; (void)hp; (void)cmdLine; (void)show;
    GetModuleFileNameW(NULL, g_exeDir, MAX_PATH);
    WCHAR *slash = wcsrchr(g_exeDir, L'\\');
    if (slash) *slash = 0;
    WCHAR logPath[MAX_PATH * 2];
    _snwprintf_s(logPath, sizeof logPath / sizeof logPath[0], _TRUNCATE, L"%s\\speechhost.log", g_exeDir);
    g_log = _wfopen(logPath, L"w");

    int argc = 0;
    LPWSTR *argv = CommandLineToArgvW(GetCommandLineW(), &argc);
    const WCHAR *pipeName = NULL, *testText = NULL;
    DWORD gamePid = 0;
    for (int i = 1; argv && i < argc; i++) {
        if (wcscmp(argv[i], L"--pipe") == 0 && i + 1 < argc) pipeName = argv[++i];
        else if (wcscmp(argv[i], L"--pid") == 0 && i + 1 < argc) gamePid = (DWORD)_wtoi(argv[++i]);
        else if (wcscmp(argv[i], L"--test") == 0 && i + 1 < argc) testText = argv[++i];
    }

    logf_("SpeechHost starting, prism %s", PRISM_VERSION_STRING);
    /* Order matters: audio BEFORE speech. miniaudio joins this thread to COM's multithreaded apartment;
     * when that happened after Prism had created its NVDA backend, every speak call still returned
     * PRISM_OK but NVDA said nothing (verified 2026-12-06 with NVDA 2026.3, Prism 0.18.4). */
    audio_init();
    speech_init();

    if (testText) {
        char utf8[1024];
        WideCharToMultiByte(CP_UTF8, 0, testText, -1, utf8, sizeof utf8, NULL, NULL);
        speech_say(utf8, false);
        cue_play("ui_tick", 0.f, 1.f, 0.8f, false);
        Sleep(2500);
        audio_shutdown();
        speech_shutdown();
        return 0;
    }
    if (!pipeName) { logf_("no --pipe given"); return 1; }

    if (gamePid) {
        HANDLE game = OpenProcess(SYNCHRONIZE, FALSE, gamePid);
        if (game) CreateThread(NULL, 0, game_watch, game, 0, NULL);
        else logf_("cannot open game process %lu", (unsigned long)gamePid);
    }

    HANDLE pipe = CreateNamedPipeW(pipeName, PIPE_ACCESS_INBOUND, PIPE_TYPE_BYTE | PIPE_READMODE_BYTE | PIPE_WAIT,
                                   1, 0, 64 * 1024, 0, NULL);
    if (pipe == INVALID_HANDLE_VALUE) { logf_("CreateNamedPipe failed %lu", GetLastError()); return 1; }
    logf_("waiting for the game on the pipe");
    if (!ConnectNamedPipe(pipe, NULL) && GetLastError() != ERROR_PIPE_CONNECTED) {
        logf_("ConnectNamedPipe failed %lu", GetLastError());
        return 1;
    }
    logf_("game connected");

    static char buf[64 * 1024];
    size_t used = 0;
    bool running = true;
    while (running) {
        DWORD got = 0;
        if (!ReadFile(pipe, buf + used, (DWORD)(sizeof buf - 1 - used), &got, NULL) || got == 0) {
            logf_("pipe closed (%lu)", GetLastError());
            break;
        }
        used += got;
        size_t start = 0;
        for (size_t i = 0; i < used && running; i++) {
            if (buf[i] == '\n') {
                buf[i] = 0;
                running = handle_line(buf + start);
                start = i + 1;
            }
        }
        memmove(buf, buf + start, used - start);
        used -= start;
        if (used >= sizeof buf - 1) used = 0;  /* a line longer than the buffer: drop it */
    }
    CloseHandle(pipe);
    audio_shutdown();
    speech_shutdown();
    logf_("exit");
    return 0;
}

/*
 * isaacaccess_bridge.c - 32-bit Lua (5.3 or 5.4) C module loaded by the IsaacAccess Lua mod.
 *
 * Isaac (isaac-ng.exe) is a 32-bit process and Prism ships x64 binaries only, so speech and
 * audio cues live in SpeechHost.exe (x64). This module starts that host and forwards
 * newline-delimited UTF-8 command lines to it over a named pipe from a background thread, so a
 * slow or dead host can never stall the game's main thread (START_HERE 8.3).
 *
 * Lua API (module table returned by luaopen_isaacaccess_bridge):
 *   start(hostExePath)  -> true | false, message   spawn the host and the writer thread
 *   send(line)          -> true                     queue one command line (newlines stripped)
 *   status()            -> "connected" | "connecting" | "stopped", lastError
 *   isforeground()      -> bool                     is the game window the foreground window
 *   shutdown()                                      send "quit" and stop the writer thread
 *   actionbuttons(action, controller) -> b1, b2 | false, why
 *                       the buttons the game binds to a ButtonAction on a controller (keyboard 0),
 *                       -1 for an empty slot; calls the game's InputManager::GetActionButtons
 *   version             -> string
 *
 * Build: native/build.cmd (MSVC, x86, /MT).
 */

#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <psapi.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/*
 * Lua C API, resolved at load time. REPENTOGON updates itself and has already swapped the
 * game's Lua (5.3.3 -> 5.4.6) while keeping the DLL name Lua5.3.3r.dll, so this module links
 * against no Lua library: luaopen_* finds whichever loaded module exports the Lua API and takes
 * the seven functions below from it. Their C signatures are identical in Lua 5.3 and 5.4.
 */
typedef struct lua_State lua_State;
typedef int (*lua_CFunction)(lua_State *L);
typedef struct luaL_Reg { const char *name; lua_CFunction func; } luaL_Reg;

static const char *(*p_luaL_checklstring)(lua_State *L, int arg, size_t *l);
static void (*p_lua_pushboolean)(lua_State *L, int b);
static const char *(*p_lua_pushstring)(lua_State *L, const char *s);
static void (*p_lua_createtable)(lua_State *L, int narr, int nrec);
static void (*p_luaL_setfuncs)(lua_State *L, const luaL_Reg *l, int nup);
static void (*p_lua_setfield)(lua_State *L, int idx, const char *k);
static double (*p_luaL_checknumber)(lua_State *L, int arg);
static void (*p_lua_pushnumber)(lua_State *L, double n);
static const char *(*p_lua_pushfstring)(lua_State *L, const char *fmt, ...);

#define luaL_checklstring p_luaL_checklstring
#define lua_pushboolean p_lua_pushboolean
#define lua_pushstring p_lua_pushstring

static HMODULE find_lua_module(void) {
    HMODULE mods[512];
    DWORD needed = 0;
    if (!EnumProcessModules(GetCurrentProcess(), mods, sizeof mods, &needed)) return NULL;
    DWORD n = needed / sizeof(HMODULE);
    if (n > 512) n = 512;
    for (DWORD i = 0; i < n; i++)
        if (GetProcAddress(mods[i], "luaL_setfuncs") && GetProcAddress(mods[i], "lua_pushstring")) return mods[i];
    return NULL;
}

static int resolve_lua(void) {
    HMODULE m = find_lua_module();
    if (!m) return 0;
    p_luaL_checklstring = (void *)GetProcAddress(m, "luaL_checklstring");
    p_lua_pushboolean = (void *)GetProcAddress(m, "lua_pushboolean");
    p_lua_pushstring = (void *)GetProcAddress(m, "lua_pushstring");
    p_lua_createtable = (void *)GetProcAddress(m, "lua_createtable");
    p_luaL_setfuncs = (void *)GetProcAddress(m, "luaL_setfuncs");
    p_lua_setfield = (void *)GetProcAddress(m, "lua_setfield");
    p_lua_pushfstring = (void *)GetProcAddress(m, "lua_pushfstring");
    /* lua_Number is double in the game's Lua 5.3 and 5.4 builds (default luaconf). */
    p_luaL_checknumber = (void *)GetProcAddress(m, "luaL_checknumber");
    p_lua_pushnumber = (void *)GetProcAddress(m, "lua_pushnumber");
    return p_luaL_checklstring && p_lua_pushboolean && p_lua_pushstring && p_lua_createtable &&
           p_luaL_setfuncs && p_lua_setfield && p_luaL_checknumber && p_lua_pushnumber;
}

#define BRIDGE_VERSION "0.3.0"
#define QUEUE_CAP 512
#define RESTART_MIN_INTERVAL_MS 3000
#define RESTART_MAX 5

typedef struct Msg {
    char *data;
    size_t len;
    struct Msg *next;
} Msg;

static CRITICAL_SECTION g_lock;
static int g_lockInit = 0;
static Msg *g_head = NULL, *g_tail = NULL;
static int g_count = 0;
static HANDLE g_wake = NULL;
static HANDLE g_thread = NULL;
static volatile LONG g_running = 0;
static volatile LONG g_connected = 0;
static WCHAR g_hostPath[MAX_PATH * 2];
static WCHAR g_hostDir[MAX_PATH * 2];
static WCHAR g_pipeName[128];
static char g_lastError[256] = "";
static HANDLE g_hostProcess = NULL;
static ULONGLONG g_lastSpawn = 0;
static int g_spawnCount = 0;

static void set_error(const char *fmt, DWORD code) {
    EnterCriticalSection(&g_lock);
    _snprintf_s(g_lastError, sizeof g_lastError, _TRUNCATE, fmt, (unsigned long)code);
    LeaveCriticalSection(&g_lock);
}

static void queue_push(const char *s, size_t len) {
    Msg *m = (Msg *)malloc(sizeof(Msg));
    if (!m) return;
    m->data = (char *)malloc(len + 1);
    if (!m->data) { free(m); return; }
    for (size_t i = 0; i < len; i++) {
        char c = s[i];
        m->data[i] = (c == '\n' || c == '\r') ? ' ' : c;
    }
    m->data[len] = '\n';
    m->len = len + 1;
    m->next = NULL;

    EnterCriticalSection(&g_lock);
    if (g_count >= QUEUE_CAP && g_head) {  /* drop the oldest rather than grow without bound */
        Msg *old = g_head;
        g_head = old->next;
        if (!g_head) g_tail = NULL;
        free(old->data);
        free(old);
        g_count--;
    }
    if (g_tail) g_tail->next = m; else g_head = m;
    g_tail = m;
    g_count++;
    LeaveCriticalSection(&g_lock);
    if (g_wake) SetEvent(g_wake);
}

static Msg *queue_take_all(void) {
    EnterCriticalSection(&g_lock);
    Msg *all = g_head;
    g_head = g_tail = NULL;
    g_count = 0;
    LeaveCriticalSection(&g_lock);
    return all;
}

static int host_alive(void) {
    if (!g_hostProcess) return 0;
    return WaitForSingleObject(g_hostProcess, 0) == WAIT_TIMEOUT;
}

static void spawn_host(void) {
    ULONGLONG now = GetTickCount64();
    if (g_spawnCount >= RESTART_MAX) return;
    if (g_spawnCount > 0 && now - g_lastSpawn < RESTART_MIN_INTERVAL_MS) return;
    g_lastSpawn = now;
    g_spawnCount++;

    if (g_hostProcess) { CloseHandle(g_hostProcess); g_hostProcess = NULL; }

    WCHAR cmd[MAX_PATH * 3];
    _snwprintf_s(cmd, sizeof cmd / sizeof cmd[0], _TRUNCATE, L"\"%s\" --pipe \"%s\" --pid %lu",
                 g_hostPath, g_pipeName, (unsigned long)GetCurrentProcessId());
    STARTUPINFOW si;
    PROCESS_INFORMATION pi;
    ZeroMemory(&si, sizeof si);
    si.cb = sizeof si;
    ZeroMemory(&pi, sizeof pi);
    if (!CreateProcessW(g_hostPath, cmd, NULL, NULL, FALSE, CREATE_NO_WINDOW, NULL, g_hostDir, &si, &pi)) {
        set_error("CreateProcess SpeechHost failed, error %lu", GetLastError());
        return;
    }
    CloseHandle(pi.hThread);
    g_hostProcess = pi.hProcess;
}

static DWORD WINAPI writer_thread(LPVOID unused) {
    (void)unused;
    HANDLE pipe = INVALID_HANDLE_VALUE;
    while (InterlockedCompareExchange(&g_running, 1, 1)) {
        if (pipe == INVALID_HANDLE_VALUE) {
            InterlockedExchange(&g_connected, 0);
            if (!host_alive()) spawn_host();
            pipe = CreateFileW(g_pipeName, GENERIC_WRITE, 0, NULL, OPEN_EXISTING, 0, NULL);
            if (pipe == INVALID_HANDLE_VALUE) {
                Sleep(50);
                continue;
            }
            InterlockedExchange(&g_connected, 1);
        }

        WaitForSingleObject(g_wake, 100);
        Msg *m = queue_take_all();
        int broken = 0;
        while (m) {
            Msg *next = m->next;
            if (!broken) {
                DWORD written = 0;
                if (!WriteFile(pipe, m->data, (DWORD)m->len, &written, NULL) || written != m->len) {
                    set_error("pipe write failed, error %lu", GetLastError());
                    broken = 1;
                }
            }
            free(m->data);
            free(m);
            m = next;
        }
        if (broken) {
            CloseHandle(pipe);
            pipe = INVALID_HANDLE_VALUE;
        }
    }
    if (pipe != INVALID_HANDLE_VALUE) {
        /* Best effort: flush whatever is left (the final "quit"). */
        Msg *m = queue_take_all();
        while (m) {
            Msg *next = m->next;
            DWORD written = 0;
            WriteFile(pipe, m->data, (DWORD)m->len, &written, NULL);
            free(m->data);
            free(m);
            m = next;
        }
        CloseHandle(pipe);
    }
    InterlockedExchange(&g_connected, 0);
    return 0;
}

static int l_start(lua_State *L) {
    size_t len = 0;
    const char *path = luaL_checklstring(L, 1, &len);
    if (InterlockedCompareExchange(&g_running, 1, 1)) {
        lua_pushboolean(L, 1);
        lua_pushstring(L, "already running");
        return 2;
    }
    if (!MultiByteToWideChar(CP_UTF8, 0, path, -1, g_hostPath, (int)(sizeof g_hostPath / sizeof g_hostPath[0]))) {
        lua_pushboolean(L, 0);
        lua_pushstring(L, "host path conversion failed");
        return 2;
    }
    for (WCHAR *p = g_hostPath; *p; p++) if (*p == L'/') *p = L'\\';
    if (GetFileAttributesW(g_hostPath) == INVALID_FILE_ATTRIBUTES) {
        lua_pushboolean(L, 0);
        lua_pushstring(L, "SpeechHost.exe not found");
        return 2;
    }
    wcscpy_s(g_hostDir, sizeof g_hostDir / sizeof g_hostDir[0], g_hostPath);
    WCHAR *slash = wcsrchr(g_hostDir, L'\\');
    if (slash) *slash = 0;
    _snwprintf_s(g_pipeName, sizeof g_pipeName / sizeof g_pipeName[0], _TRUNCATE,
                 L"\\\\.\\pipe\\IsaacAccess-%lu", (unsigned long)GetCurrentProcessId());

    if (!g_wake) g_wake = CreateEventW(NULL, FALSE, FALSE, NULL);
    InterlockedExchange(&g_running, 1);
    g_spawnCount = 0;
    g_thread = CreateThread(NULL, 0, writer_thread, NULL, 0, NULL);
    if (!g_thread) {
        InterlockedExchange(&g_running, 0);
        lua_pushboolean(L, 0);
        lua_pushstring(L, "CreateThread failed");
        return 2;
    }
    lua_pushboolean(L, 1);
    lua_pushstring(L, "started");
    return 2;
}

static int l_send(lua_State *L) {
    size_t len = 0;
    const char *s = luaL_checklstring(L, 1, &len);
    queue_push(s, len);
    lua_pushboolean(L, 1);
    return 1;
}

static int l_status(lua_State *L) {
    const char *state = !InterlockedCompareExchange(&g_running, 1, 1) ? "stopped"
                      : InterlockedCompareExchange(&g_connected, 1, 1) ? "connected" : "connecting";
    lua_pushstring(L, state);
    EnterCriticalSection(&g_lock);
    lua_pushstring(L, g_lastError);
    LeaveCriticalSection(&g_lock);
    return 2;
}

static int l_isforeground(lua_State *L) {
    HWND fg = GetForegroundWindow();
    DWORD pid = 0;
    if (fg) GetWindowThreadProcessId(fg, &pid);
    lua_pushboolean(L, pid == GetCurrentProcessId());
    return 1;
}

static int l_shutdown(lua_State *L) {
    (void)L;
    if (!InterlockedCompareExchange(&g_running, 1, 1)) return 0;
    queue_push("quit", 4);
    Sleep(30);
    InterlockedExchange(&g_running, 0);
    SetEvent(g_wake);
    if (g_thread) {
        WaitForSingleObject(g_thread, 500);
        CloseHandle(g_thread);
        g_thread = NULL;
    }
    return 0;
}

/*
 * Game input queries. The game has no Lua call that says which buttons an action is bound to
 * (REPENTOGON added Input.GetActionButtons after 1.1.3a), so this module calls the game's own
 * InputManager::GetActionButtons(action, controller, int out[2]) (__thiscall on the global
 * InputManager). Both are found with REPENTOGON's signatures (libzhl/functions/Input.zhl); each
 * must match exactly once in the game's code or nothing is called. Checked against
 * Repentogon/isaac-ng.exe (v1.9.7.12): GetActionButtons at 0x9EE850, InputManager 0xBCE438.
 */
static const char SIG_GET_ACTION_BUTTONS[] =
    "558becff75??e8????????85c074??ff75??8b108bc8ff75??ff92????????5dc20c00??????????????????????????558becff75";
static const char SIG_INPUT_MANAGER[] = "b9????????32ffe8";   /* mov ecx, &InputManager; xor bh, bh; call */

typedef void(__fastcall *GetActionButtonsFn)(void *self, void *edx, int action, int controller, int *out);
static GetActionButtonsFn g_getActionButtons = NULL;
static void *g_inputManager = NULL;
static int g_inputState = 0;           /* 0 not tried, 1 ready, -1 not found */
static char g_inputWhy[96] = "";

static int hexval(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

/* Finds a "55 8b ?? .." style signature; returns the first match and the number of matches. */
static unsigned char *find_sig(unsigned char *start, size_t len, const char *sig, int *count) {
    unsigned char bytes[128], mask[128];
    size_t n = 0;
    for (const char *p = sig; p[0] && p[1] && n < sizeof bytes; p += 2) {
        if (p[0] == '?') { bytes[n] = 0; mask[n] = 0; }
        else { bytes[n] = (unsigned char)(hexval(p[0]) * 16 + hexval(p[1])); mask[n] = 1; }
        n++;
    }
    unsigned char *first = NULL;
    *count = 0;
    if (n == 0 || len < n) return NULL;
    for (size_t i = 0; i + n <= len; i++) {
        size_t j = 0;
        while (j < n && (!mask[j] || start[i + j] == bytes[j])) j++;
        if (j == n) {
            if (!first) first = start + i;
            (*count)++;
        }
    }
    return first;
}

static void resolve_input(void) {
    unsigned char *base = (unsigned char *)GetModuleHandleA(NULL);
    IMAGE_DOS_HEADER *dos = (IMAGE_DOS_HEADER *)base;
    IMAGE_NT_HEADERS *nt = (IMAGE_NT_HEADERS *)(base + dos->e_lfanew);
    IMAGE_SECTION_HEADER *sec = IMAGE_FIRST_SECTION(nt);
    int nFn = 0, nMgr = 0;
    unsigned char *fn = NULL, *mgr = NULL;
    g_inputState = -1;
    for (WORD i = 0; i < nt->FileHeader.NumberOfSections; i++, sec++) {
        if (!(sec->Characteristics & IMAGE_SCN_CNT_CODE)) continue;
        int c1 = 0, c2 = 0;
        unsigned char *f = find_sig(base + sec->VirtualAddress, sec->Misc.VirtualSize, SIG_GET_ACTION_BUTTONS, &c1);
        unsigned char *m = find_sig(base + sec->VirtualAddress, sec->Misc.VirtualSize, SIG_INPUT_MANAGER, &c2);
        if (f && !fn) fn = f;
        if (m && !mgr) mgr = m;
        nFn += c1;
        nMgr += c2;
    }
    if (nFn != 1 || nMgr != 1) {
        _snprintf(g_inputWhy, sizeof g_inputWhy - 1, "signatures matched %d and %d times", nFn, nMgr);
        return;
    }
    g_getActionButtons = (GetActionButtonsFn)fn;
    g_inputManager = *(void **)(mgr + 1);
    g_inputState = 1;
}

static int l_actionbuttons(lua_State *L) {
    int action = (int)p_luaL_checknumber(L, 1);
    int controller = (int)p_luaL_checknumber(L, 2);
    if (g_inputState == 0) resolve_input();
    if (g_inputState != 1) {
        lua_pushboolean(L, 0);
        lua_pushstring(L, g_inputWhy);
        return 2;
    }
    int out[2] = { -1, -1 };
    __try {
        g_getActionButtons(g_inputManager, NULL, action, controller, out);
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        g_inputState = -1;
        strcpy(g_inputWhy, "GetActionButtons raised an exception");
        lua_pushboolean(L, 0);
        lua_pushstring(L, g_inputWhy);
        return 2;
    }
    p_lua_pushnumber(L, out[0]);
    p_lua_pushnumber(L, out[1]);
    return 2;
}

static const luaL_Reg funcs[] = {
    {"actionbuttons", l_actionbuttons},
    {"start", l_start},
    {"send", l_send},
    {"status", l_status},
    {"isforeground", l_isforeground},
    {"shutdown", l_shutdown},
    {NULL, NULL},
};

__declspec(dllexport) int luaopen_isaacaccess_bridge(lua_State *L) {
    if (!resolve_lua()) {
        /* Nothing safe can be pushed without the API; the Lua side reports the failed open. */
        return 0;
    }
    if (!g_lockInit) {
        InitializeCriticalSection(&g_lock);
        g_lockInit = 1;
    }
    p_lua_createtable(L, 0, 8);
    p_luaL_setfuncs(L, funcs, 0);
    lua_pushstring(L, BRIDGE_VERSION);
    p_lua_setfield(L, -2, "version");
    return 1;
}

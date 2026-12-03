#define _POSIX_C_SOURCE 200809L
#include <ctype.h>
#include <errno.h>
#include <glob.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

/* Fixed commands only: no user text is passed to the shell. */
static int command(const char *cmd, char *out, size_t size) {
    FILE *p = popen(cmd, "r");
    if (!p) return 0;
    size_t n = fread(out, 1, size - 1, p);
    out[n] = '\0';
    int c;
    while ((c = fgetc(p)) != EOF) {}
    int rc = pclose(p);
    return rc >= 0 && WIFEXITED(rc) && WEXITSTATUS(rc) == 0;
}
static char *trim(char *s) {
    while (isspace((unsigned char)*s)) ++s;
    size_t n = strlen(s);
    while (n && isspace((unsigned char)s[n - 1])) s[--n] = '\0';
    return s;
}
static int radio(const char *cmd) {
    char buf[1024];
    if (!command(cmd, buf, sizeof buf)) return -1;
    char *s = trim(buf);
    return strcmp(s, "enabled") == 0 ? 1 : strcmp(s, "disabled") == 0 ? 0 : -1;
}
static int bluetooth(void) {
    char buf[8192], *save = NULL;
    if (!command("timeout -k 1 7 bluetoothctl show 2>/dev/null", buf, sizeof buf)) return -1;
    for (char *line = strtok_r(buf, "\n", &save); line; line = strtok_r(NULL, "\n", &save)) {
        char *s = trim(line);
        if (strncmp(s, "Powered:", 8) == 0) {
            s = trim(s + 8);
            return strcmp(s, "yes") == 0 ? 1 : strcmp(s, "no") == 0 ? 0 : -1;
        }
    }
    return -1;
}
static const char *boolean(int value) { return value < 0 ? "null" : value ? "true" : "false"; }
static void json_string(const char *s) {
    putchar('"');
    for (const unsigned char *p = (const unsigned char *)s; *p; ++p) {
        if (*p == '"' || *p == '\\') printf("\\%c", *p);
        else if (*p < 32) printf("\\u%04x", (unsigned)*p);
        else putchar(*p);
    }
    putchar('"');
}
static int exists(const char *p) { struct stat st; return stat(p, &st) == 0; }
static int has_airplane(void) {
    const char *state = getenv("XDG_STATE_HOME"), *home = getenv("HOME");
    char path[PATH_MAX];
    int n;
    if (state && *state) n = snprintf(path, sizeof path, "%s/tqq-niri-rice/airplane-previous.json", state);
    else if (home && *home) n = snprintf(path, sizeof path, "%s/.local/state/tqq-niri-rice/airplane-previous.json", home);
    else return 0;
    return n >= 0 && (size_t)n < sizeof path && exists(path);
}
static int read_field(const char *base, const char *field, char *out, size_t size) {
    char path[PATH_MAX];
    int n = snprintf(path, sizeof path, "%s/%s", base, field);
    if (n < 0 || (size_t)n >= sizeof path) return 0;
    FILE *f = fopen(path, "r");
    if (!f) return 0;
    int ok = fgets(out, (int)size, f) != NULL;
    fclose(f);
    if (ok) { char *s = trim(out); memmove(out, s, strlen(s) + 1); }
    return ok;
}
static void batteries(void) {
    glob_t paths = {0};
    int comma = 0;
    putchar('[');
    if (glob("/sys/class/power_supply/*", 0, NULL, &paths) == 0) {
        for (size_t i = 0; i < paths.gl_pathc; ++i) {
            char type[64], present[32], capacity[32], status[128];
            const char *p = paths.gl_pathv[i];
            if (!read_field(p, "type", type, sizeof type) || strcmp(type, "Battery")) continue;
            if (read_field(p, "present", present, sizeof present) && !strcmp(present, "0")) continue;
            if (!read_field(p, "capacity", capacity, sizeof capacity) || !read_field(p, "status", status, sizeof status)) continue;
            char *end;
            errno = 0;
            long percent = strtol(capacity, &end, 10);
            if (errno || end == capacity || *end || percent < 0 || percent > 100) continue;
            printf("%s{\"percent\":%ld,\"status\":", comma ? "," : "", percent);
            json_string(status);
            putchar('}'); comma = 1;
        }
    }
    globfree(&paths);
    putchar(']');
}
int main(void) {
    setenv("LC_ALL", "C", 1);
    setenv("LANG", "C", 1);
    int wifi = radio("timeout -k 1 7 nmcli --wait 4 radio wifi 2>/dev/null");
    int bt = bluetooth();
    int wwan = radio("timeout -k 1 7 nmcli --wait 4 radio wwan 2>/dev/null");
    int air = has_airplane();
    char profile[128] = "", list[4096] = "", ignored[32];
    const char *names[] = {"power-saver", "balanced", "performance"};
    int installed = command("command -v powerprofilesctl 2>/dev/null", ignored, sizeof ignored);
    int active = -1, available[3] = {0};
    if (installed && command("timeout -k 1 7 powerprofilesctl get 2>/dev/null", profile, sizeof profile)) {
        char *p = trim(profile);
        for (int i = 0; i < 3; ++i) if (!strcmp(p, names[i])) active = i;
        if (*p && command("timeout -k 1 7 powerprofilesctl list 2>/dev/null", list, sizeof list)) {
            char *save = NULL;
            for (char *line = strtok_r(list, "\n", &save); line; line = strtok_r(NULL, "\n", &save)) {
                char *s = trim(line);
                if (*s == '*') s = trim(s + 1);
                for (int i = 0; i < 3; ++i) {
                    size_t n = strlen(names[i]);
                    if (!strncmp(s, names[i], n) && s[n] == ':' && !*trim(s + n + 1)) available[i] = 1;
                }
            }
        }
    }
    printf("{\"radios\":{\"wifi\":%s,\"bluetooth\":%s,\"wwan\":%s},\"airplane\":%s,\"airplaneComplete\":%s,\"profile\":", boolean(wifi), boolean(bt), boolean(wwan), boolean(air), boolean(air && wifi != 1 && bt != 1 && wwan != 1));
    json_string(active < 0 ? "" : names[active]);
    printf(",\"profiles\":[");
    int comma = 0;
    for (int i = 0; i < 3; ++i) if (available[i]) {
        if (comma) putchar(',');
        json_string(names[i]); comma = 1;
    }
    if (active >= 0 && !available[active]) { if (comma) putchar(','); json_string(names[active]); }
    printf("],\"battery\":"); batteries();
    printf(",\"profileInstalled\":%s}\n", boolean(installed));
    return 0;
}

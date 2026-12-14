/*
 * session_log.cpp - see session_log.h.
 */

#include "session_log.h"

#include <android/log.h>
#include <cstdarg>
#include <cstdio>
#include <mutex>
#include <string>
#include <sys/stat.h>
#include <sys/time.h>
#include <time.h>

#define TAG "DroidScreen"

static std::mutex g_log_mutex;
static FILE *g_log_file = nullptr;

static constexpr long kMaxLogBytes = 1024 * 1024;

void session_log_open(const char *dir) {
    std::lock_guard<std::mutex> lock(g_log_mutex);
    if (g_log_file) return;  /* the activity can be recreated; keep one file */
    mkdir(dir, 0700);
    std::string path = std::string(dir) + "/session.log";
    struct stat st;
    if (stat(path.c_str(), &st) == 0 && st.st_size > kMaxLogBytes) {
        std::string prev = std::string(dir) + "/session.prev.log";
        rename(path.c_str(), prev.c_str());
    }
    g_log_file = fopen(path.c_str(), "a");
    if (!g_log_file) {
        __android_log_print(ANDROID_LOG_ERROR, TAG, "session_log: cannot open %s", path.c_str());
    }
}

void session_log(const char *fmt, ...) {
    char msg[512];
    va_list args;
    va_start(args, fmt);
    vsnprintf(msg, sizeof(msg), fmt, args);
    va_end(args);
    __android_log_print(ANDROID_LOG_INFO, TAG, "[session] %s", msg);

    struct timeval tv;
    gettimeofday(&tv, nullptr);
    struct tm tm;
    localtime_r(&tv.tv_sec, &tm);
    char stamp[32];
    strftime(stamp, sizeof(stamp), "%Y-%m-%d %H:%M:%S", &tm);

    std::lock_guard<std::mutex> lock(g_log_mutex);
    if (!g_log_file) return;
    fprintf(g_log_file, "%s.%03ld  %s\n", stamp, (long)(tv.tv_usec / 1000), msg);
    fflush(g_log_file);
}

/*
 * session_log.h - Persistent connection event log on the tablet.
 *
 * logcat on MIUI gets pruned within minutes (the system decoders log every
 * frame), so the connect/disconnect story of a session is lost by the time
 * anyone looks. This appends a few lines per session to
 *   <external files dir>/logs/session.log
 * which `adb pull /sdcard/Android/data/com.droidscreen.app/files/logs/`
 * can read without root. Every line also goes to logcat.
 */

#ifndef DROIDSCREEN_SESSION_LOG_H
#define DROIDSCREEN_SESSION_LOG_H

/* Sets the directory; rotates session.log to session.prev.log past 1 MB. */
void session_log_open(const char *dir);

/* Appends one timestamped line (wall clock, ms). Thread-safe. */
void session_log(const char *fmt, ...) __attribute__((format(printf, 1, 2)));

#endif

"""Make native crashes (segfaults inside Verovio etc.) exit quietly.

macOS shows a "Python quit unexpectedly" dialog for every crashed Python process. Worker processes
that may crash in native code call `install()` so a fatal signal calls libc `_exit(signum)`
directly: the process ends with exit status == signal number, no crash report, no dialog.
"""
from __future__ import annotations

import ctypes
import signal

_installed = False


def install() -> None:
    global _installed
    if _installed:
        return
    libc = ctypes.CDLL(None)
    exit_addr = ctypes.cast(libc._exit, ctypes.c_void_p).value
    libc.signal.restype = ctypes.c_void_p
    libc.signal.argtypes = [ctypes.c_int, ctypes.c_void_p]
    for sig in (signal.SIGSEGV, signal.SIGBUS, signal.SIGABRT, signal.SIGILL, signal.SIGFPE):
        libc.signal(int(sig), exit_addr)
    _installed = True

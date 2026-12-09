"""
Find a window by its title through the macOS window server, on every Space.

Import-only (no shebang, not executable): `announce_window_state_windows.py`
imports it from the hooks directory, which Python puts on `sys.path` when it
runs a script there.

Hammerspoon's window lists cover only the current Space, so a window that went
full screen on a Space of its own never shows up there. The window server's list
covers every Space. Reading another app's titles from it needs the
screen-recording permission, which the terminal running claude passes on.
"""

import ctypes

CORE_FOUNDATION = ctypes.cdll.LoadLibrary("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation")
CORE_GRAPHICS = ctypes.cdll.LoadLibrary("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics")

# Ask for every window on every Space, starting from no particular window.
WINDOW_LIST_OPTION_ALL = 0
NULL_WINDOW_ID = 0

STRING_ENCODING_UTF8 = 0x08000100
NUMBER_TYPE_SINT64 = 4

WINDOW_NAME_KEY = ctypes.c_void_p.in_dll(CORE_GRAPHICS, "kCGWindowName")
WINDOW_NUMBER_KEY = ctypes.c_void_p.in_dll(CORE_GRAPHICS, "kCGWindowNumber")

CORE_GRAPHICS.CGWindowListCopyWindowInfo.argtypes = [ctypes.c_uint32, ctypes.c_uint32]
CORE_GRAPHICS.CGWindowListCopyWindowInfo.restype = ctypes.c_void_p
CORE_FOUNDATION.CFArrayGetCount.argtypes = [ctypes.c_void_p]
CORE_FOUNDATION.CFArrayGetCount.restype = ctypes.c_long
CORE_FOUNDATION.CFArrayGetValueAtIndex.argtypes = [ctypes.c_void_p, ctypes.c_long]
CORE_FOUNDATION.CFArrayGetValueAtIndex.restype = ctypes.c_void_p
CORE_FOUNDATION.CFDictionaryGetValue.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
CORE_FOUNDATION.CFDictionaryGetValue.restype = ctypes.c_void_p
CORE_FOUNDATION.CFStringGetLength.argtypes = [ctypes.c_void_p]
CORE_FOUNDATION.CFStringGetLength.restype = ctypes.c_long
CORE_FOUNDATION.CFStringGetMaximumSizeForEncoding.argtypes = [ctypes.c_long, ctypes.c_uint32]
CORE_FOUNDATION.CFStringGetMaximumSizeForEncoding.restype = ctypes.c_long
CORE_FOUNDATION.CFStringGetCString.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_long, ctypes.c_uint32]
CORE_FOUNDATION.CFStringGetCString.restype = ctypes.c_bool
CORE_FOUNDATION.CFNumberGetValue.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p]
CORE_FOUNDATION.CFNumberGetValue.restype = ctypes.c_bool
CORE_FOUNDATION.CFRelease.argtypes = [ctypes.c_void_p]
CORE_FOUNDATION.CFRelease.restype = None


def window_numbers_titled(label: str) -> list[int]:
    """
    Returns the number of every window whose title contains the label, on any Space.

    Matches a substring rather than the whole title, since Ghostty prefixes a
    title with a bell mark while the tab has rung.

    :param label: Text to look for in each title (e.g. "claude-window-<session id>").
    :return: The matching window numbers, the ids Hammerspoon's `hs.window`
        uses, or an empty list when none matches or the list can't be read.
    """
    window_list = CORE_GRAPHICS.CGWindowListCopyWindowInfo(WINDOW_LIST_OPTION_ALL, NULL_WINDOW_ID)

    if not window_list:
        return []

    matches = []

    try:
        for index in range(CORE_FOUNDATION.CFArrayGetCount(window_list)):
            window = CORE_FOUNDATION.CFArrayGetValueAtIndex(window_list, index)
            title = string_value(reference=CORE_FOUNDATION.CFDictionaryGetValue(window, WINDOW_NAME_KEY))

            if title is None:
                continue
            elif label not in title:
                continue

            number = number_value(reference=CORE_FOUNDATION.CFDictionaryGetValue(window, WINDOW_NUMBER_KEY))

            if number is not None:
                matches.append(number)
    finally:
        CORE_FOUNDATION.CFRelease(window_list)

    return matches


def string_value(reference: int | None) -> str | None:
    """
    Returns the text of a Core Foundation string.

    :param reference: Pointer to the string, or None when the dictionary had no
        value under the key (e.g. a window without a title).
    :return: The decoded text, or None when there is no string to read.
    """
    if not reference:
        return None

    character_count = CORE_FOUNDATION.CFStringGetLength(reference)
    buffer_size = CORE_FOUNDATION.CFStringGetMaximumSizeForEncoding(character_count, STRING_ENCODING_UTF8) + 1
    buffer = ctypes.create_string_buffer(buffer_size)

    if not CORE_FOUNDATION.CFStringGetCString(reference, buffer, buffer_size, STRING_ENCODING_UTF8):
        return None

    return buffer.value.decode("utf-8")


def number_value(reference: int | None) -> int | None:
    """
    Returns the value of a Core Foundation number.

    :param reference: Pointer to the number, or None when the dictionary had no
        value under the key.
    :return: The integer, or None when there is no number to read.
    """
    if not reference:
        return None

    value = ctypes.c_int64()

    if not CORE_FOUNDATION.CFNumberGetValue(reference, NUMBER_TYPE_SINT64, ctypes.byref(value)):
        return None

    return value.value

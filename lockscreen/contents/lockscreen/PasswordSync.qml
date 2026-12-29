/*
    SPDX-FileCopyrightText: 2025 Yifan Zhu <fanzhuyifan@gmail.com>

    SPDX-License-Identifier: GPL-2.0-or-later
*/

pragma Singleton

import QtQuick

QtObject {
    property string password
    // (Koda) every screen has its own lock screen, but only the primary one asks for the password,
    // as on a Mac: the others are just the clock. Pointing or typing on one of those wakes the
    // primary one (and what was typed goes into its password field)
    signal wake()
    signal typed(string text)
}

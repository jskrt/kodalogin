# Koda seamless login (sourced by Plasma before the session starts): the session starts locked,
# with the lock screen as the login, only when SDDM logged you in by itself at boot. When you've
# just typed your password at SDDM (after logging out, or switching user), it doesn't ask again.
# SPDX-FileCopyrightText: 2026 Jaskeerat Sethi
# SPDX-License-Identifier: GPL-3.0-or-later
if [ -n "$XDG_SESSION_ID" ] && grep -qs '^\[Autologin\]' /etc/sddm.conf.d/koda-autologin.conf; then
    case "$(loginctl show-session "$XDG_SESSION_ID" -p Service --value 2>/dev/null)" in
        sddm-autologin) kwriteconfig6 --file kscreenlockerrc --group Daemon --key LockOnStart true ;;
        ?*)             kwriteconfig6 --file kscreenlockerrc --group Daemon --key LockOnStart false ;;
    esac
fi

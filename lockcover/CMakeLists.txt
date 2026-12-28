# koda-lock: locks the screen with a crossfade (see main.cpp)
# SPDX-FileCopyrightText: 2026 Jaskeerat Sethi
# SPDX-License-Identifier: GPL-3.0-or-later
cmake_minimum_required(VERSION 3.20)
project(koda-lock LANGUAGES C CXX)
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_AUTOMOC ON)

find_package(Qt6 REQUIRED COMPONENTS Gui GuiPrivate Quick DBus)
find_package(LayerShellQt REQUIRED)
find_package(KF6Config REQUIRED)
find_package(PkgConfig REQUIRED)
pkg_check_modules(WAYLAND REQUIRED IMPORTED_TARGET wayland-client)
find_program(WAYLAND_SCANNER wayland-scanner REQUIRED)

# KDE's "show above the lock screen" protocol (kept here: plasma-wayland-protocols, LGPL-2.1-or-later)
set(PROTOCOL ${CMAKE_CURRENT_SOURCE_DIR}/kde-lockscreen-overlay-v1.xml)
add_custom_command(OUTPUT kde-lockscreen-overlay-v1-client.h kde-lockscreen-overlay-v1.c
    COMMAND ${WAYLAND_SCANNER} client-header ${PROTOCOL} kde-lockscreen-overlay-v1-client.h
    COMMAND ${WAYLAND_SCANNER} private-code ${PROTOCOL} kde-lockscreen-overlay-v1.c
    DEPENDS ${PROTOCOL})

add_executable(koda-lock main.cpp
    ${CMAKE_CURRENT_BINARY_DIR}/kde-lockscreen-overlay-v1.c ${CMAKE_CURRENT_BINARY_DIR}/kde-lockscreen-overlay-v1-client.h)
target_include_directories(koda-lock PRIVATE ${CMAKE_CURRENT_BINARY_DIR})
target_link_libraries(koda-lock PRIVATE Qt6::Gui Qt6::GuiPrivate Qt6::Quick Qt6::DBus
    LayerShellQt::Interface KF6::ConfigCore PkgConfig::WAYLAND)
install(TARGETS koda-lock RUNTIME DESTINATION bin)

#!/bin/bash
# Ubuntu 24.04 build dependencies missing on this machine.
set -euo pipefail

if (( EUID != 0 )); then
  echo "Run with sudo $0" >&2
  exit 1
fi

# Flutter looks for unversioned clang and clang++. GTK runtime alone
# does not provide the headers and pkg-config files used by CMake.
apt-get update
apt-get install --no-install-recommends --no-remove clang libgtk-3-dev

clang --version
clang++ --version
pkg-config --print-errors --modversion gtk+-3.0 glib-2.0 gio-2.0

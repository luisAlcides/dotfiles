#!/usr/bin/env bash
# Launcher script for iPhone Photos Transfer

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
cd "$DIR"

# Ensure python3 is available
if ! command -v python3 &> /dev/null; then
    echo "Error: python3 no está instalado."
    exit 1
fi

exec python3 main.py "$@"

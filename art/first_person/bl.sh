#!/bin/bash
# bl.sh script.py args... : one low-priority Blender run with a time limit (T seconds)
s=$1; shift
timeout ${T:-400} nice -n 10 "$(dirname "$0")/../../../blender/blender-5.3.1-windows-x64/blender.exe" -b --factory-startup -t 3 -P "$s" -- "$@" 2>&1 | grep -vE "^$|Fra:|Saved:|Time:|INFO|^Blender|Deprecation|use_nodes"

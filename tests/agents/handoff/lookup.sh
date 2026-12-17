#!/bin/sh
set -eu
cd "$(dirname "$0")/../tmp/service"
exec ./lookup "$@"

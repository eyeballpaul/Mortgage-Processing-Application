#!/usr/bin/env bash

DEPLOYMENT_MODE="${DEPLOYMENT_MODE:-cold}"
case "$DEPLOYMENT_MODE" in
  cold|warm) export DEPLOYMENT_MODE ;;
  *)
    echo "DEPLOYMENT_MODE must be cold or warm; got '$DEPLOYMENT_MODE'." >&2
    return 1
    ;;
esac

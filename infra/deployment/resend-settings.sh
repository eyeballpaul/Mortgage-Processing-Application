#!/usr/bin/env bash

# These are configuration values, not the Resend API key.
NOTIFICATIONS_MODE="${NOTIFICATIONS_MODE:-simulation}"
RESEND_DAILY_LIMIT="${RESEND_DAILY_LIMIT:-10}"
RESEND_VAULT_NAME="${RESEND_VAULT_NAME:-}"
RESEND_VAULT_SECRET_URI=''
RESEND_FROM="${RESEND_FROM:-}"
RESEND_RECIPIENT="${RESEND_RECIPIENT:-}"

if [[ "$NOTIFICATIONS_MODE" != simulation && "$NOTIFICATIONS_MODE" != resend ]]; then
  echo "NOTIFICATIONS_MODE must be simulation or resend." >&2
  exit 1
fi
if [[ ! "$RESEND_DAILY_LIMIT" =~ ^([1-9][0-9]?|100)$ ]]; then
  echo "RESEND_DAILY_LIMIT must be an integer from 1 to 100." >&2
  exit 1
fi
if [[ -n "$RESEND_VAULT_NAME" &&
      ( ! "$RESEND_VAULT_NAME" =~ ^[a-zA-Z0-9][a-zA-Z0-9-]{1,22}[a-zA-Z0-9]$ ||
        "$RESEND_VAULT_NAME" == *--* ) ]]; then
  echo "RESEND_VAULT_NAME is invalid." >&2
  exit 1
fi
if [[ "$NOTIFICATIONS_MODE" == resend ]]; then
  if [[ -z "$RESEND_VAULT_NAME" || -z "$RESEND_FROM" || -z "$RESEND_RECIPIENT" ]]; then
    echo "Resend mode requires a valid Key Vault name, sender and controlled demo recipient." >&2
    exit 1
  fi
fi
if [[ -n "$RESEND_VAULT_NAME" && -n "$RESEND_RECIPIENT" ]]; then
  RESEND_VAULT_SECRET_URI="https://${RESEND_VAULT_NAME}.vault.azure.net/secrets/resend-api-key"
fi
export NOTIFICATIONS_MODE RESEND_DAILY_LIMIT RESEND_VAULT_NAME RESEND_VAULT_SECRET_URI RESEND_FROM RESEND_RECIPIENT

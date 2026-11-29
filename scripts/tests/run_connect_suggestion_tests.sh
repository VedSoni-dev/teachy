#!/bin/bash
# Offline checks for the "Want to connect Teachy to …?" rules (ConnectSuggestion.swift).
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT
swiftc -O leanring-buddy/Connectors/ConnectSuggestion.swift scripts/tests/connect_suggestions/main.swift -o "$OUT/checks"
"$OUT/checks" leanring-buddy/Connectors/ConnectorCatalog.swift

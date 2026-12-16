#!/bin/bash
# swift test con reintentos: en las CLT el plugin de macros de Swift Testing falla de forma intermitente
# ("plugin for module 'TestingMacros' not found"). Reintentar a secas no basta: hay que borrar la caché de pruebas.
set -o pipefail
cd "$(dirname "$0")/.." || exit 1
# Guardia de capas: ReaderKit es lógica pura (Foundation, CoreGraphics, CryptoKit); nada de UI ni PDFKit.
bad=$(grep -rnE '^[[:space:]]*(@_exported[[:space:]]+)?import[[:space:]]+(AppKit|PDFKit|Vision|Quartz|CoreImage|CoreText|UIKit)\b' Sources/ReaderKit || true)
if [ -n "$bad" ]; then
  echo "ERROR: Sources/ReaderKit no puede importar AppKit, PDFKit, Vision, Quartz, CoreImage, CoreText ni UIKit:" >&2
  echo "$bad" >&2
  exit 1
fi
python3 scripts/compile_strings.py >/dev/null || exit 1
for i in 1 2 3; do
  out=$(swift test --scratch-path "${SCRATCH:-.build-test}" "$@" 2>&1 | sed 's/\x1b\[[0-9;]*m//g')
  result=$?
  if ! grep -q "plugin for module 'TestingMacros' not found" <<<"$out"; then echo "$out"; exit "$result"; fi
  if [ "$i" -lt 3 ]; then rm -rf "${SCRATCH:-.build-test}"; fi
done
echo "$out" | grep -v TestingMacros | tail -20; exit 1

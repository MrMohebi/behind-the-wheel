#!/bin/zsh
# Downloads the AuraFace-v1 face-recognition model (Apache-2.0), converted to Core ML.
# Source: https://huggingface.co/RuiSumida/AuraFace-v1-CoreML  (upstream: https://huggingface.co/fal/AuraFace-v1)
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=Models/FaceEmbedding.mlmodel
SHA=9cb10bef2141a36619bb1fdbf1e0e14e2519c6da4b7e9b9969a4d67702d7122b
URL=https://huggingface.co/RuiSumida/AuraFace-v1-CoreML/resolve/main/FaceEmbedding.mlmodel

mkdir -p Models
if [[ -f $OUT ]] && [[ "$(shasum -a 256 $OUT | cut -d' ' -f1)" == "$SHA" ]]; then
  echo "Model already downloaded: $OUT"
  exit 0
fi
echo "Downloading the face model (about 124 MB)…"
curl -L --fail --progress-bar -o "$OUT.part" "$URL"
GOT="$(shasum -a 256 "$OUT.part" | cut -d' ' -f1)"
if [[ "$GOT" != "$SHA" ]]; then
  rm -f "$OUT.part"
  echo "Checksum mismatch (got $GOT). Not using the download." >&2
  exit 1
fi
mv "$OUT.part" "$OUT"
echo "Saved $OUT"

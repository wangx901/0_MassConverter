#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# Batch convert Thermo .raw files to indexed, zlib-compressed .mzXML on macOS
# Pipeline:
#   1) .raw  -> .mzML   via ThermoRawFileParser (mono, vendor peak picking)
#   2) .mzML -> .mzXML  via R mzR (ProteoWizard pwiz backend) + verification
#
# Usage:
#   ./raw2mzxml.sh <input_raw_dir> [output_mzxml_dir] [--profile]
# ==============================================================================

PARSER_EXE="${THERMO_RAW_PARSER:-/Volumes/CHIM/CHIM/script/0_MassConverter/ThermoRawFileParser/ThermoRawFileParser.exe}"
MONO_BIN="${MONO_BIN:-/opt/homebrew/bin/mono}"
RSCRIPT_BIN="${RSCRIPT_BIN:-/usr/local/bin/Rscript}"

if [[ $# -lt 1 ]]; then
  echo "Usage: $0 <input_raw_dir> [output_mzxml_dir] [--profile]"
  exit 1
fi

INPUT_DIR="$1"
OUTPUT_DIR="$INPUT_DIR"
PROFILE_FLAG=""

shift
while [[ $# -gt 0 ]]; do
  case "$1" in
    --profile)
      PROFILE_FLAG="-p"
      ;;
    *)
      OUTPUT_DIR="$1"
      ;;
  esac
  shift
done

if [[ ! -d "$INPUT_DIR" ]]; then
  echo "Error: input directory not found: $INPUT_DIR" >&2
  exit 1
fi
if [[ ! -f "$PARSER_EXE" ]]; then
  echo "Error: ThermoRawFileParser.exe not found at: $PARSER_EXE" >&2
  echo "Download from https://github.com/compomics/ThermoRawFileParser/releases and set THERMO_RAW_PARSER=/path/to/ThermoRawFileParser.exe" >&2
  exit 1
fi

mkdir -p "$OUTPUT_DIR"
TMP_MZML_DIR="$(mktemp -d "${TMPDIR:-/tmp}/raw2mzxml_XXXXXX")"
trap 'rm -rf "$TMP_MZML_DIR"' EXIT

echo "[1/2] Converting .raw -> .mzML with ThermoRawFileParser..."
if [[ -n "$PROFILE_FLAG" ]]; then
  "$MONO_BIN" "$PARSER_EXE" -d="$INPUT_DIR" -o="$TMP_MZML_DIR" -f=2 -p
else
  "$MONO_BIN" "$PARSER_EXE" -d="$INPUT_DIR" -o="$TMP_MZML_DIR" -f=2
fi

echo "[2/2] Converting .mzML -> .mzXML with R mzR (pwiz backend) and verifying..."
"$RSCRIPT_BIN" - "$TMP_MZML_DIR" "$OUTPUT_DIR" <<'RSCRIPT'
args <- commandArgs(trailingOnly = TRUE)
mzml_dir  <- args[1]
mzxml_dir <- args[2]

suppressPackageStartupMessages(library(mzR))

mzml_files <- sort(list.files(mzml_dir, pattern = "\\.mzML$", full.names = TRUE))
if (length(mzml_files) == 0) {
  stop("No .mzML files found in ", mzml_dir)
}
cat(sprintf("Found %d .mzML file(s).\n", length(mzml_files)))

for (in_file in mzml_files) {
  base <- sub("\\.mzML$", "", basename(in_file))
  out_file <- file.path(mzxml_dir, paste0(base, ".mzXML"))

  ms <- openMSfile(in_file, backend = "pwiz")
  hdr <- header(ms)
  pks <- peaks(ms)
  close(ms)

  suppressWarnings(
    copyWriteMSData(
      object = pks,
      file = out_file,
      original_file = in_file,
      header = hdr,
      backend = "pwiz",
      outformat = "mzxml"
    )
  )

  # Re-read and verify integrity
  ms2 <- openMSfile(out_file, backend = "pwiz")
  hdr2 <- header(ms2)
  close(ms2)

  stopifnot(nrow(hdr) == nrow(hdr2))
  stopifnot(identical(hdr$msLevel, hdr2$msLevel))
  stopifnot(identical(hdr$peaksCount, hdr2$peaksCount))

  size_mb <- file.info(out_file)$size / (1024^2)
  cat(sprintf("OK: %-40s | scans=%4d (MS1=%3d, MS2=%3d) | %.2f MB\n",
              paste0(base, ".mzXML"), nrow(hdr2),
              sum(hdr2$msLevel == 1), sum(hdr2$msLevel == 2), size_mb))
}
RSCRIPT

echo "Done! .mzXML files saved to: $OUTPUT_DIR"
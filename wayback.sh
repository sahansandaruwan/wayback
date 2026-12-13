#!/usr/bin/env bash
#
# ============================================================================
#  wayback.sh - Passive URL recon from the Wayback Machine CDX API
#
#  Copyright (c) 2026 Sahan (@sahansandaruwan). All rights reserved.
#  GitHub: https://github.com/sahansandaruwan
#
#  For authorised security testing and research only.
# ============================================================================
set -uo pipefail

CDX_API="https://web.archive.org/cdx/search/cdx"
UA="Mozilla/5.0 (wayback-recon)"
STATIC_EXT="png,jpg,jpeg,gif,svg,ico,webp,bmp,css,woff,woff2,ttf,eot,otf,mp4,mp3,avi,mov"

DOMAIN=""
OUTFILE=""
NO_SUBS=0
INCLUDE_EXT=""
EXCLUDE_EXT=""
MIMETYPE=""
STATUS=""
FROM=""
TO=""
LIMIT=""
PARAMS_ONLY=0
STRIP_QUERY=0
NO_DEDUP=0
QUIET=0
RETRIES=3
TIMEOUT=120

print_banner() {
cat >&2 <<'EOF'
 __        ___    __   ____    _    ____ _  __
 \ \      / / \   \ \ / /\ \  / \  / ___| |/ /
  \ \ /\ / / _ \   \ V /  \ \/ _ \| |   | ' /
   \ V  V / ___ \   | |    \  / ___ \ |___| . \
    \_/\_/_/   \_\  |_|     \/_/   \_\____|_|\_\

        Passive URL recon  |  by Sahan (@sahansandaruwan)
EOF
}

log() { printf '[*] %s\n' "$*" >&2; }
die() { printf '[!] %s\n' "$*" >&2; exit 1; }

usage() {
print_banner
cat <<'EOF'
Usage: wayback.sh [options] [-d] domain

Target:
  -d DOMAIN     Target domain (e.g. example.com). Scheme/path are stripped.
  -N            Exact host only (example.com/*) instead of including subdomains

Output:
  -o FILE       Output file (default: DOMAIN.txt)
  -q            Quiet: write the file, don't print URLs to stdout
  -P            Keep only URLs with query parameters (?a=b)
  -X            Strip query strings and fragments (unique endpoints)
  -a            Keep duplicates (no collapse by URL key, no sort -u)

Filters (applied server-side by the CDX API where possible):
  -I EXT,EXT    Include only these extensions (e.g. js,php,json)
  -E EXT,EXT    Exclude these extensions (e.g. png,jpg)
  -S            Shortcut: exclude common static assets (images, css, fonts, media)
  -s CODES      Keep these HTTP status codes (e.g. 200 or 200,301,302)
  -m MIME       Keep this MIME type (e.g. text/html, application/json)
  -f DATE       Captures from DATE (YYYY, YYYYMM or YYYYMMDD)
  -t DATE       Captures up to DATE (YYYY, YYYYMM or YYYYMMDD)
  -l N          Max number of rows returned by the API

Network:
  -r N          Retries on failure (default 3)
  -T SECONDS    Max time per request (default 120)
  -h            Show this help

Examples:
  wayback.sh example.com
  wayback.sh -S -s 200 -X example.com
  wayback.sh -I js,json -o js_files.txt example.com
  wayback.sh -P -f 2020 -t 2023 example.com
  wayback.sh -N -q -a -d login.example.com
EOF
}

# Turn "js,php" into "js|php", and drop leading dots from ".js"
to_regex() {
    printf '%s' "$1" | sed -E 's/(^|,)\./\1/g; s/,/|/g'
}

while getopts ":d:o:NI:E:Ss:m:f:t:l:PXaqr:T:h" opt; do
    case $opt in
        d) DOMAIN=$OPTARG ;;
        o) OUTFILE=$OPTARG ;;
        N) NO_SUBS=1 ;;
        I) INCLUDE_EXT=$OPTARG ;;
        E) EXCLUDE_EXT=$OPTARG ;;
        S) EXCLUDE_EXT="${EXCLUDE_EXT:+$EXCLUDE_EXT,}$STATIC_EXT" ;;
        s) STATUS=$OPTARG ;;
        m) MIMETYPE=$OPTARG ;;
        f) FROM=$OPTARG ;;
        t) TO=$OPTARG ;;
        l) LIMIT=$OPTARG ;;
        P) PARAMS_ONLY=1 ;;
        X) STRIP_QUERY=1 ;;
        a) NO_DEDUP=1 ;;
        q) QUIET=1 ;;
        r) RETRIES=$OPTARG ;;
        T) TIMEOUT=$OPTARG ;;
        h) usage; exit 0 ;;
        :) die "Option -$OPTARG needs an argument (see -h)" ;;
        \?) die "Unknown option -$OPTARG (see -h)" ;;
    esac
done
shift $((OPTIND - 1))

# Accept the domain as a positional argument too
[[ -z $DOMAIN && $# -gt 0 ]] && DOMAIN=$1

if [[ -z $DOMAIN ]]; then
    if [[ -t 0 ]]; then
        read -r -p "Enter your domain name: " DOMAIN
    else
        usage
        die "No domain given"
    fi
fi

# Normalise: strip scheme, path, port, trailing dot and leading www.
DOMAIN=$(printf '%s' "$DOMAIN" \
    | sed -E 's#^[a-zA-Z]+://##; s#[/:?].*$##; s#\.$##; s#^www\.##' \
    | tr '[:upper:]' '[:lower:]')

[[ $DOMAIN =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$ ]] \
    || die "Invalid domain: '$DOMAIN'"

# Validate numeric and date inputs
[[ -z $LIMIT || $LIMIT =~ ^[0-9]+$ ]] || die "-l must be a number"
[[ $RETRIES =~ ^[0-9]+$ ]] || die "-r must be a number"
[[ $TIMEOUT =~ ^[0-9]+$ && $TIMEOUT =~ [1-9] ]] || die "-T must be a positive number"
[[ -z $STATUS || $STATUS =~ ^[0-9]{3}(,[0-9]{3})*$ ]] || die "-s takes comma-separated three-digit status codes"
for d in "$FROM" "$TO"; do
    [[ -z $d || $d =~ ^([0-9]{4}|[0-9]{6}|[0-9]{8})$ ]] || die "Bad date '$d' (use YYYY, YYYYMM or YYYYMMDD)"
done

[[ -z $OUTFILE ]] && OUTFILE="${DOMAIN}.txt"

# Build the CDX query. -G + --data-urlencode handles all encoding.
ARGS=(-G "$CDX_API"
      --data-urlencode "output=text"
      --data-urlencode "fl=original")

if (( NO_SUBS )); then
    ARGS+=(--data-urlencode "url=${DOMAIN}/*")
else
    ARGS+=(--data-urlencode "url=${DOMAIN}"
           --data-urlencode "matchType=domain")
fi

# Collapse by URL key removes near-identical captures server-side
(( NO_DEDUP )) || ARGS+=(--data-urlencode "collapse=urlkey")

[[ -n $LIMIT ]]  && ARGS+=(--data-urlencode "limit=$LIMIT")
[[ -n $FROM ]]   && ARGS+=(--data-urlencode "from=$FROM")
[[ -n $TO ]]     && ARGS+=(--data-urlencode "to=$TO")
[[ -n $STATUS ]] && ARGS+=(--data-urlencode "filter=statuscode:(${STATUS//,/|})")
[[ -n $MIMETYPE ]] && ARGS+=(--data-urlencode "filter=mimetype:${MIMETYPE}")

if [[ -n $INCLUDE_EXT ]]; then
    ARGS+=(--data-urlencode "filter=original:(?i).*\\.($(to_regex "$INCLUDE_EXT"))(\\?.*)?$")
fi
if [[ -n $EXCLUDE_EXT ]]; then
    ARGS+=(--data-urlencode "filter=!original:(?i).*\\.($(to_regex "$EXCLUDE_EXT"))(\\?.*)?$")
fi

TMP=$(mktemp) || die "Could not create temp file"
trap 'rm -f "$TMP"' EXIT

(( QUIET )) || print_banner
log "Querying Wayback CDX for ${DOMAIN}$( (( NO_SUBS )) && echo ' (no subdomains)' || echo ' (incl. subdomains)')"

if ! curl -sS -f --retry "$RETRIES" --retry-delay 5 --retry-all-errors \
        --max-time "$TIMEOUT" -A "$UA" "${ARGS[@]}" -o "$TMP"; then
    die "Request failed (rate limit or network). Retry later, or raise -r / -T."
fi

# Post-processing pipeline
if ! {
    if (( PARAMS_ONLY )); then grep -F '?' "$TMP" || true; else cat "$TMP"; fi
} | {
    if (( STRIP_QUERY )); then sed -E 's/[?#].*$//'; else cat; fi
} | {
    grep -v '^[[:space:]]*$' || true
} | {
    if (( NO_DEDUP )); then cat; else sort -u; fi
} > "$OUTFILE"; then
    die "Could not write output file: $OUTFILE"
fi

COUNT=$(grep -c . "$OUTFILE" || true)

if (( COUNT == 0 )); then
    log "No captures matched the given filters."
else
    (( QUIET )) || cat "$OUTFILE"
    log "$COUNT URL(s) saved to $OUTFILE"
fi
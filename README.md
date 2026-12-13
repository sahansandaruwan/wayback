# wayback.sh

`wayback.sh` retrieves archived original URLs for a domain from the Internet
Archive's Wayback Machine CDX API. It can filter the results and save them to a
text file.

Use the results only for domains you own or are authorized to assess.

## Requirements

- Bash
- curl 7.71.0 or later
- `sed`, `grep`, `sort`, `tr`, and `mktemp`

## Usage

```bash
./wayback.sh [options] [-d] domain
```

The domain may be supplied positionally or with `-d`. Schemes, paths, ports,
trailing dots, and a leading `www.` are removed before the domain is queried.
If omitted in an interactive terminal, the script prompts for a domain.

```bash
./wayback.sh example.com
./wayback.sh -S -s 200 -X example.com
./wayback.sh -I js,json -o archived-code.txt example.com
./wayback.sh -P -f 2020 -t 2023 example.com
```

## Options

| Option | Description |
| --- | --- |
| `-d DOMAIN` | Target domain. Scheme and path are stripped. |
| `-N` | Query the exact host only; do not include subdomains. |
| `-o FILE` | Write results to `FILE` (default: `DOMAIN.txt`). |
| `-q` | Quiet mode: do not print URLs or the banner to stdout. Messages still go to stderr. |
| `-P` | Keep only URLs containing query parameters. |
| `-X` | Strip query strings and fragments. |
| `-a` | Keep duplicate URLs and skip sorting/deduplication. |
| `-I EXT,EXT` | Include only the specified file extensions. |
| `-E EXT,EXT` | Exclude the specified file extensions. |
| `-S` | Exclude common static assets (images, stylesheets, fonts, and media). |
| `-s CODES` | Filter by comma-separated three-digit HTTP status codes. |
| `-m MIME` | Filter by MIME type, such as `text/html`. |
| `-f DATE` | Earliest capture date: `YYYY`, `YYYYMM`, or `YYYYMMDD`. |
| `-t DATE` | Latest capture date: `YYYY`, `YYYYMM`, or `YYYYMMDD`. |
| `-l N` | Maximum number of rows requested from the CDX API. |
| `-r N` | Number of curl retries (default: `3`). |
| `-T SECONDS` | Maximum time for a request, in positive seconds (default: `120`). |
| `-h` | Show help. |

Extension lists may include leading dots (for example, `.js,json`). The `-P`
and `-X` options can be combined to select parameterized URLs and then remove
their query strings from the output.

## Output

The script writes one URL per line. By default, CDX captures are collapsed by
URL key and the final output is sorted and deduplicated. Use `-a` to retain
duplicates. A successful request with no matching captures produces an empty
output file and a message on stderr.

## License

Copyright (c) 2026 Sahan (@sahansandaruwan). All rights reserved.

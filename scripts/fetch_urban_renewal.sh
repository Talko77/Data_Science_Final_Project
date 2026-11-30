#!/bin/bash
# Urban renewal compounds (משרד הבינוי והשיכון) from data.gov.il, joined to plans by plan number.
set -euo pipefail; cd "$(dirname "$0")/.."
curl -s -G "https://data.gov.il/api/3/action/datastore_search" \
  --data-urlencode "resource_id=f65a0daf-f737-49c5-9424-d378d52104f5" --data-urlencode "limit=5000" \
  | jq '.result.records' > data/raw/datagov/urban_renewal.json
echo "urban renewal records: $(jq length data/raw/datagov/urban_renewal.json)"

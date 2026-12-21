# TabaTrack: data

 Jira project - https://tabatrack.atlassian.net/jira/software/projects/KAN/boards/2?filter=&groupBy=none

 
A dataset for predicting the timing and fate of Israeli planning schemes (תב"עות). Snapshot taken 2026-11-21.

Files in this Drive folder:
- `TabaTrack_data_plans.zip`: plans.csv, plans_texts.csv, landuse_by_plan.csv
- `TabaTrack_data_landuse_parcels.zip`: landuse_parcels.csv
- `TabaTrack_code.zip`: this README + the scripts that rebuild everything
- `TabaTrack - דף אפיון.pdf` and the Google Doc "TabaTrack – דף אפיון": the project spec

## How to rebuild

```bash
./scripts/fetch_plans.sh            # ~39 requests, ~2 min, 81MB raw JSON (re-runnable, skips saved pages)
./scripts/fetch_urban_renewal.sh    # data.gov.il, 1 request
./scripts/fetch_landuse.sh          # ~568 requests, ~10 min, attributes only (re-runnable)
LANG=en_US.UTF-8 ruby scripts/build_landuse.rb               # run before build_dataset.rb
LANG=en_US.UTF-8 ruby scripts/build_dataset.rb 2026-11-21
```

Uses only curl, jq and the Ruby that ships with macOS. No Python is needed for the data step.

## Sources

| Source | What | Rows |
|---|---|---|
| iplan Xplan ArcGIS, layer 1 "קוים כחולים – תכניות מקוונות" (`ags.iplan.gov.il/.../PlanningPublic/Xplan/MapServer/1`) | Every online plan since 2011: status, committee, locality, area, quantities, all milestone dates | 38,192 |
| data.gov.il, "מתחמי התחדשות עירונית" (משרד הבינוי והשיכון) | Urban renewal compounds, joined by plan number | 992 (730 matched) |
| iplan Xplan ArcGIS, layer 4 "יעודי קרקע" | Every land-use parcel (תא שטח) of every online plan: Mavat land-use code and name, area | 567,273 (every plan matched) |

## Output files

- **`plans.csv`**: one row per plan number, 38,186 rows and 87 columns. This is the modelling table.
- **`plans_texts.csv`**: plan name and objectives (מטרות) text, for the Hebrew language-model part.
- **`landuse_parcels.csv`**: one row per land-use parcel, 567,273 rows, with code, name, area and the derived `categories`.
- **`landuse_by_plan.csv`**: the per-plan aggregation that `plans.csv` already includes.

### Key columns in `plans.csv`

| Group | Columns |
|---|---|
| IDs | `pl_number`, `mp_id` (Mavat id), `pl_url` (Mavat link), `committee_code` |
| Location | `itm_x`, `itm_y` (plan centre, Israeli grid EPSG:2039), `district_name`, `plan_area_name`, `ja_concat` (committee), `plan_county_name` (locality) |
| Plan type | `entity_subtype_desc`, `plan_charactor_name`, `pl_by_auth_of` (authority level), `pl_landuse_string` |
| Size | `pl_area_dunam`, `shape_area_m2`, `quantity_delta_120` (Δ housing units), `quantity_delta_125` (Δ residential m²), `quantity_delta_60/75/80` (employment / commerce / public m²), `pq_*` |
| Urban renewal | `is_urban_renewal`, `ur_track`, `ur_units_existing`, `ur_units_proposed` |
| Land-use mix | `lu_n_parcels`, `lu_total_area_m2`, `lu_n_distinct_codes`, `lu_n_residential_parcels`, `lu_mix_entropy` (0 = single use), `lu_main_category`, area shares `lu_share_{residential, commercial, employment, public, open_space, agriculture, transport, infra, tourism, other}` |
| Raw milestone dates | `receiving_date` → `date_saf` (threshold) → `depositing_date` (deposit decision) → `pl_date_advertise` (deposit publication) → `pl_date7` (approval decision) → `pl_date_8` (approval in רשומות); also `last_update_date` |
| Stage durations | `days_to_saf`, `days_to_deposit_decision`, `days_to_deposit_publish`, `days_to_approval_decision`, `days_to_approval_publish`, `deposit_to_approval_days`. Empty = stage not reached or skipped. |
| **Survival target** | `outcome` (approved / active / abandoned), `event_approved`, `event_abandoned`, `duration_days` (start to event, or to snapshot if censored), `stalled_3y`, `days_since_update` |
| Filter | `quality_ok`: 0 for 705 rows with no start date or a negative duration. Drop these for training. |

## What the data shows (snapshot)

- Outcomes: 25,296 approved, 12,605 still active (censored), 285 formally closed or rejected.
- 3,895 active plans have had no update in 3+ years (`stalled_3y`). This is the practical "abandoned" signal.
- Median from submission to approval publication: about 473 days. Median from deposit to approval: about 174 days.
- About 70 plans in 2011, about 3,000–3,800 per year since 2018. **Use `start_year` ≤ 2021 for train and later years for test.**
- Median days to approval by main land use: residential 433, commercial 485, employment 501, public 503, agriculture 574, transport 605, open space 645.

## Caveats

- Only "online" plans (Mavat since about 2011).
- `status = סיום טיפול` usually means handling ended *after* approval; it counts as abandonment only with no approval date.
- For abandoned plans, the event date is `last_update_date` (approximate).
- Many plans skip stages; null stage dates are expected.
- Check the data-use terms of iplan / Mavat before publishing the dataset itself.

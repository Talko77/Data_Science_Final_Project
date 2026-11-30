# Build the TabaTrack modelling table from raw iplan pages.
# Usage: ruby scripts/build_dataset.rb [snapshot_date YYYY-MM-DD]
# Output: data/processed/plans.csv (one row per plan) and plans_texts.csv (name + objectives, for the NLP part)
require 'json'
require 'csv'
require 'date'

Dir.chdir(File.expand_path('..', __dir__))
SNAPSHOT = Date.parse(ARGV[0] || Date.today.to_s)

DATE_FIELDS = %w[receiving_date date_saf depositing_date pl_date_advertise pl_last_deposit_date
                 pl_rejection_date pl_date7 on_hold_date open_date pl_date_8 last_update_date].freeze
QTY_FIELDS = %w[pq_authorised_quantity_105 pq_authorised_quantity_110 pq_authorised_quantity_120
                pq_detailed_plan_105 pq_detailed_plan_110 pq_detailed_plan_80 pq_implementation_105
                quantity_delta_105 quantity_delta_110 quantity_delta_120 quantity_delta_125
                quantity_delta_60 quantity_delta_75 quantity_delta_80].freeze
CAT_FIELDS = %w[district_name entity_subtype_desc jurstiction_area_name ja_concat pa_concat plan_area_name
                plan_county_name plan_charactor_name pl_landuse_string station_desc internet_short_status].freeze

APPROVED = ['פרסום אישור', 'התכנית אושרה'].freeze
ABANDONED = ['סיום טיפול', 'דחיית תכנית', 'התכנית נדחתה'].freeze

def to_date(ms)
  return nil if ms.nil?
  d = Time.at(ms / 1000.0).utc.to_date
  d.year < 1950 || d.year > 2100 ? nil : d # drop placeholder / broken dates
end

def days(a, b)
  (a && b) ? (b - a).to_i : nil
end

def centroid(geom)
  pts = (geom && geom['rings'] || []).flatten(1)
  return [nil, nil] if pts.empty?
  xs = pts.map(&:first); ys = pts.map(&:last)
  [((xs.min + xs.max) / 2.0).round, ((ys.min + ys.max) / 2.0).round]
end

rows = {}
Dir['data/raw/plans/page_*.json'].sort.each do |f|
  JSON.parse(File.read(f))['features'].each do |ft|
    a = ft['attributes']
    key = a['pl_number'] || "oid#{a['objectid']}"
    # keep the most recently updated edition when a plan number repeats
    prev = rows[key]
    next if prev && (prev[:a]['last_update_date'] || 0) >= (a['last_update_date'] || 0)
    rows[key] = { a: a, g: ft['geometry'] }
  end
end

UR = {}
ur_path = 'data/raw/datagov/urban_renewal.json'
if File.exist?(ur_path)
  JSON.parse(File.read(ur_path)).each { |u| UR[u['MisparTochnit'].to_s.strip] = u }
end

# per-plan land-use mix from scripts/build_landuse.rb (optional)
LU = {}
LU_COLS = []
lu_path = 'data/processed/landuse_by_plan.csv'
if File.exist?(lu_path)
  t = CSV.read(lu_path, headers: true)
  LU_COLS.concat(t.headers - ['pl_number'])
  t.each { |r| LU[r['pl_number']] = r }
end

out = rows.values.map do |r|
  a = r[:a]
  ur = UR[a['pl_number'].to_s.strip]
  d = DATE_FIELDS.to_h { |k| [k, to_date(a[k])] }
  start = d['receiving_date'] || d.values_at('date_saf', 'depositing_date', 'pl_date_advertise').compact.min
  status = a['internet_short_status']
  approved_on = d['pl_date_8'] || (APPROVED.include?(status) ? (d['pl_date7'] || d['open_date']) : nil)
  outcome = if approved_on then 'approved'
            elsif ABANDONED.include?(status) then 'abandoned'
            else 'active' end
  end_date = case outcome
             when 'approved' then approved_on
             when 'abandoned' then d['last_update_date'] # proxy: no explicit close date in the layer
             else SNAPSHOT end
  x, y = centroid(r[:g])
  prefix = a['pl_number'].to_s[/\A\d+/]

  row = {
    'pl_number' => a['pl_number'], 'mp_id' => a['mp_id']&.to_i, 'pl_id' => a['pl_id']&.to_i,
    'pl_url' => a['pl_url'], 'committee_code' => prefix,
    'itm_x' => x, 'itm_y' => y,
    'pl_area_dunam' => a['pl_area_dunam'], 'shape_area_m2' => a['shape_area']&.round,
    'pl_by_auth_of' => a['pl_by_auth_of']&.to_i,
    'order_version' => a['pl_order_print_version']&.to_i, 'tasrit_version' => a['pl_tasrit_prn_version']&.to_i
  }
  CAT_FIELDS.each { |k| row[k] = a[k] }
  QTY_FIELDS.each { |k| row[k] = a[k] }
  DATE_FIELDS.each { |k| row[k] = d[k]&.iso8601 }
  row.merge!(
    'start_date' => start&.iso8601, 'start_year' => start&.year,
    # stage durations (days from start); nil = stage not reached yet
    'days_to_saf' => days(start, d['date_saf']),
    'days_to_deposit_decision' => days(start, d['depositing_date']),
    'days_to_deposit_publish' => days(start, d['pl_date_advertise']),
    'days_to_approval_decision' => days(start, d['pl_date7']),
    'days_to_approval_publish' => days(start, d['pl_date_8']),
    'deposit_to_approval_days' => days(d['pl_date_advertise'], d['pl_date_8']),
    # survival target
    'outcome' => outcome,
    'event_approved' => outcome == 'approved' ? 1 : 0,
    'event_abandoned' => outcome == 'abandoned' ? 1 : 0,
    # de-facto abandonment: still "active" but untouched for 3+ years
    'stalled_3y' => (outcome == 'active' && d['last_update_date'] && d['last_update_date'] < SNAPSHOT << 36) ? 1 : 0,
    'days_since_update' => days(d['last_update_date'], SNAPSHOT),
    'duration_days' => days(start, end_date),
    'snapshot_date' => SNAPSHOT.iso8601,
    'is_urban_renewal' => ur ? 1 : 0, 'ur_track' => ur && ur['Maslul'],
    'ur_units_existing' => ur && ur['YachadKayam'].to_s[/\d+/]&.to_i,
    'ur_units_proposed' => ur && ur['YachadMutza'].to_s[/\d+/]&.to_i,
    'name_len' => a['pl_name'].to_s.length, 'objectives_len' => a['pl_objectives'].to_s.length
  )
  lu = LU[a['pl_number']]
  row['has_landuse'] = lu ? 1 : 0
  LU_COLS.each { |c| row[c] = lu && lu[c] }
  row
end

# sanity flags for modelling
out.each do |r|
  bad = r['duration_days'].nil? || r['duration_days'].negative?
  r['quality_ok'] = bad ? 0 : 1
end

CSV.open('data/processed/plans.csv', 'w', write_headers: true, headers: out.first.keys) { |c| out.each { |r| c << r.values } }
CSV.open('data/processed/plans_texts.csv', 'w') do |c|
  c << %w[pl_number pl_name pl_objectives]
  rows.each_value { |r| c << [r[:a]['pl_number'], r[:a]['pl_name'], r[:a]['pl_objectives']] }
end

tally = out.group_by { |r| r['outcome'] }.map { |k, v| [k, v.size] }.to_h
puts "plans: #{out.size}  outcomes: #{tally}  quality_ok: #{out.count { |r| r['quality_ok'] == 1 }}"

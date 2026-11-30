# Aggregate land-use parcels (Xplan layer 4) into a per-plan land-use mix.
# Usage: LANG=en_US.UTF-8 ruby scripts/build_landuse.rb
# Output: data/processed/landuse_parcels.csv (one row per parcel, with category)
#         data/processed/landuse_by_plan.csv (one row per plan: shares, counts, mix entropy)
require 'json'
require 'csv'

Dir.chdir(File.expand_path('..', __dir__))

# Order matters only for readability; a parcel can match several categories (mixed use).
CATEGORIES = {
  'residential' => /מגורים|דיור|משק עזר|עירוני מעורב/,
  'commercial'  => /מסחר|עירוני מעורב/,
  'employment'  => /תעסוקה|תעשי|משרדים|אחסנה|מלאכה|עירוני מעורב|לוגיסטי/,
  'public'      => /ציבור(?! פתוח)|חינוך|בית קברות|בריאות|דת/,
  'open_space'  => /פתוח|פארק|גן |גן$|יער|שמורת|נחל|ספורט|נופש|טיילת|ככר|נופי|חוף/,
  'agriculture' => /חקלא|מבני משק/,
  'transport'   => /דרך|דרכים|שביל|מסילה|חניון|תחבורה|תדלוק|רחוב|נמל|מעגנה/,
  'infra'       => /מתקנים הנדסיים|תשתיות|מאגר/,
  'tourism'     => /תיירות|מלונאות|אכסון|אירוח/
}.freeze
CATS = CATEGORIES.keys + ['other']

def categorize(name)
  hits = CATEGORIES.select { |_, re| name.to_s =~ re }.keys
  hits.empty? ? ['other'] : hits
end

cat_cache = {}
agg = Hash.new { |h, k| h[k] = { n: 0, area: 0.0, cat: Hash.new(0.0), codes: Hash.new(0), res_lots: 0 } }
n_parcels = 0

CSV.open('data/processed/landuse_parcels.csv', 'w') do |out|
  out << %w[pl_number mp_id parcel_num mavat_code mavat_name categories legal_area_dunam shape_area_m2 station_desc]
  Dir['data/raw/landuse/page_*.json'].sort.each do |f|
    JSON.parse(File.read(f)).each do |p|
      key = p['pl_number'] or next
      cats = (cat_cache[p['mavat_name']] ||= categorize(p['mavat_name']))
      area = p['shape_area'].to_f
      a = agg[key]
      a[:n] += 1
      a[:area] += area
      cats.each { |c| a[:cat][c] += area / cats.size }
      a[:codes][p['mavat_code']] += 1
      a[:res_lots] += 1 if cats.include?('residential')
      n_parcels += 1
      out << [key, p['mp_id']&.to_i, p['num'], p['mavat_code'], p['mavat_name']&.strip, cats.join('|'),
              p['legal_area'], area.round, p['station_desc']]
    end
  end
end

CSV.open('data/processed/landuse_by_plan.csv', 'w') do |out|
  out << ['pl_number', 'lu_n_parcels', 'lu_total_area_m2', 'lu_n_distinct_codes', 'lu_n_residential_parcels',
          'lu_mix_entropy', 'lu_main_category'] + CATS.map { |c| "lu_share_#{c}" }
  agg.each do |key, a|
    shares = CATS.map { |c| a[:area] > 0 ? a[:cat][c] / a[:area] : 0.0 }
    entropy = shares.select(&:positive?).sum { |s| -s * Math.log(s) }.abs
    main = CATS[shares.each_with_index.max[1]]
    out << [key, a[:n], a[:area].round, a[:codes].size, a[:res_lots], entropy.round(4), main] + shares.map { |s| s.round(4) }
  end
end

puts "parcels: #{n_parcels}  plans with land use: #{agg.size}"
puts 'category usage (parcel names):'
cat_cache.values.flatten.group_by(&:itself).each { |c, v| puts "  #{c}: #{v.size} names" }
others = cat_cache.select { |_, v| v == ['other'] }.keys
puts "uncategorized names (#{others.size}): #{others.first(40).join(' | ')}"

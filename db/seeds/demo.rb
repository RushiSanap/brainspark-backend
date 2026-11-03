# Demo data for local development and screenshots: SEED_DEMO=1 bundle exec rails db:seed
# Creates locations with their classes and batches, a teacher, students, a taxonomy and ~150 questions
# whose "screenshots" are generated PNGs.
require 'vips'

srand(42)
puts 'Seeding demo data...'

# ---------------------------------------------------------------- organisation
kothrud = Location.find_or_create_by!(name: 'Pune - Kothrud') { |l| l.city = 'Pune'; l.code = 'KOT' }
hadapsar = Location.find_or_create_by!(name: 'Pune - Hadapsar') { |l| l.city = 'Pune'; l.code = 'HAD' }

grades = Grade.all.index_by(&:level)
subjects = {}
{
  'Physics' => { 'Mechanics' => { 'Kinematics' => %w[Motion-in-a-Line Projectile], 'Laws of Motion' => %w[Newton-Laws Friction] } },
  'Chemistry' => { 'Physical Chemistry' => { 'Mole Concept' => %w[Molar-Mass Stoichiometry], 'Atomic Structure' => %w[Quantum-Numbers] } },
  'Mathematics' => { 'Algebra' => { 'Quadratic Equations' => %w[Roots Discriminant], 'Sequences' => %w[AP GP] },
                     'Calculus' => { 'Differentiation' => %w[Power-Rule Chain-Rule] } },
  'Biology' => { 'Botany' => { 'Plant Kingdom' => %w[Algae Bryophytes], 'Morphology' => %w[Root Stem] },
                 'Zoology' => { 'Human Physiology' => %w[Digestion Circulation] } }
}.each_with_index do |(sname, sections), si|
  subject = Subject.find_or_create_by!(name: sname) { |s| s.position = si }
  # taught in Classes 11 and 12; the syllabus below is set up under Class 11
  Taxonomy::Save.call(record: subject, attributes: {}, grade_ids: (subject.grade_ids | [grades[11].id, grades[12].id]))
  subjects[sname] = subject
  sections.each do |secname, chapters|
    section = subject.sections.find_or_create_by!(name: secname, grade: grades[11])
    subject.sections.where(grade: grades[11], is_default: true).where.not(id: section.id).destroy_all
    chapters.each do |chname, topics|
      chapter = section.chapters.find_or_create_by!(name: chname)
      topics.each { |t| chapter.topics.find_or_create_by!(name: t.tr('-', ' ')) }
    end
  end
end

# Extra subjects with no chapters yet (each class gets its default "General" section): add questions to them as you go.
{ 'History' => [8, 9, 10], 'Science' => [9, 10], 'Geography' => [8, 9, 10], 'Algebra' => [9, 10], 'Geometry' => [9, 10] }.each.with_index(subjects.size) do |(name, levels), i|
  subject = Subject.find_or_create_by!(name: name) { |s| s.position = i }
  Taxonomy::Save.call(record: subject, attributes: {}, grade_ids: (subject.grade_ids | grades.values_at(*levels).map(&:id))) if subject.grades.empty?
  subjects[name] = subject
end

YEAR = '2026-27'.freeze

# A class at a location. `batches` is { 'PCM' => %w[Physics Chemistry Mathematics] }, repeated for every type.
def seed_class(location, grade, subjects, has_batches: true, types: [], batches: {}, class_subjects: [])
  existing = Course.find_by(location: location, grade: grade)
  return existing if existing # already set up: never touch a class that may have students

  course = Organisation::SaveCourse.call(attrs: { location_id: location.id, grade_id: grade.id, has_batches: has_batches,
                                                  has_batch_types: types.any?, batch_types: types,
                                                  batch_names: has_batches ? batches.keys : [],
                                                  subject_ids: class_subjects.map { |n| subjects[n].id } }).course
  (types.presence || ['standard']).each do |type|
    batches.each do |name, names|
      next if type == 'integrated' && name == 'PCMB'

      batch = Batch.find_or_initialize_by(course: course, batch_type: type, name: name, academic_year: YEAR)
      batch.save! if batch.new_record?
      batch.subjects = subjects.values_at(*names) if batch.subjects.empty?
    end
  end
  course
end

STREAMS = {
  'PCM' => %w[Physics Chemistry Mathematics],
  'PCB' => %w[Physics Chemistry Biology],
  'PCMB' => %w[Physics Chemistry Biology Mathematics]
}.freeze

# Kothrud and Hadapsar: Class 11 and 12 with Regular and Integrated batches, plus one evening batch.
[[kothrud, 11, 'PCB'], [kothrud, 12, 'PCB'], [hadapsar, 11, 'PCM']].each do |loc, level, track|
  seed_class(loc, grades[level], subjects, types: %w[regular integrated], batches: { track => STREAMS[track] })
end
kothrud_11 = Course.find_by!(grade: grades[11], location: kothrud)
Batch.find_or_create_by!(course: kothrud_11, name: 'PCB Evening', batch_type: 'regular', academic_year: YEAR) do |b|
  b.subjects = subjects.values_at(*STREAMS['PCB'])
end if kothrud_11.allowed_batch_types.include?('regular')
kothrud_11.update!(batch_names: (kothrud_11.batch_names + ['PCB Evening']).uniq)

# Dodi: Classes 9 and 10 have no batches; 11 and 12 have Regular batches only.
# Sinnar: the same, plus Integrated batches (PCM and PCB) for 11 and 12.
%w[Dodi Sinnar].each do |name|
  location = Location.find_or_create_by!(name: name) { |l| l.city = name; l.code = name.first(3).upcase }
  [9, 10].each do |level|
    seed_class(location, grades[level], subjects, has_batches: false, class_subjects: %w[Science Algebra Geometry])
  end
  [11, 12].each do |level|
    seed_class(location, grades[level], subjects, types: name == 'Sinnar' ? %w[regular integrated] : %w[regular], batches: STREAMS)
  end
end

batches = Batch.includes(course: %i[location grade]).to_a

# ---------------------------------------------------------------- people
teacher = User.find_or_initialize_by(username: 'teacher1')
if teacher.new_record?
  teacher.assign_attributes(name: 'Meera Kulkarni', role: 'teacher', password: 'teacher123', email: 'meera@example.com')
  teacher.save!
  teacher.teaching_subjects = subjects.values_at('Physics', 'Chemistry')
  # teaches both in the classes of the first few batches, where the subject is taught
  courses = Course.where(id: batches.first(3).map(&:course_id)).includes(:grade).to_a
  assignments = %w[Physics Chemistry].map do |name|
    { subject_id: subjects[name].id, course_ids: courses.select { |c| SubjectGrade.exists?(subject_id: subjects[name].id, grade_id: c.grade_id) }.map(&:id) }
  end
  Organisation::SaveTeacherAssignments.call(teacher: teacher, assignments: assignments)
end

first_names = %w[Aarav Vihaan Ananya Isha Kabir Riya Rohan Saanvi Arjun Diya Yash Myra Neel Tara Om Sara Kunal Meher Pranav Jiya]
last_names = %w[Patil Kulkarni Deshmukh Joshi Shinde Jadhav More Pawar Gokhale Naik]
first_names.each_with_index do |fname, i|
  username = "student#{i + 1}"
  next if User.find_by_username(username)

  user = User.create!(username: username, name: "#{fname} #{last_names[i % last_names.size]}", role: 'student', password: 'student123',
                      email: "#{username}@example.com", mobile: "98765#{format('%05d', i)}")
  batch = batches[i % batches.size]
  profile = user.create_student_profile!(batch: batch, roll_number: format('%03d', i + 1), gender: i.even? ? 'M' : 'F',
                                         date_of_birth: Date.new(2008, 1 + (i % 12), 5 + (i % 20)),
                                         parent_name: "Parent of #{fname}", parent_mobile: "99220#{format('%05d', i)}",
                                         parent_email: "parent#{i + 1}@example.com", extra_time_percent: (i == 3 ? 25 : 0))
  profile.batch_enrollments.create!(batch: batch, started_on: Date.new(2026, 6, 1))
end

# ---------------------------------------------------------------- questions
exit_early = Question.exists?
if exit_early
  puts 'Questions already present; skipping question seed.'
  return
end

def render_png(text, width: 760)
  img = Vips::Image.text(text, width: width, dpi: 120, font: 'sans 13', align: :low, wrap: :word).invert
  img = img.embed(24, 24, img.width + 48, img.height + 48, extend: :white)
  img.write_to_buffer('.png')
end

targets = TargetExam.all.index_by(&:name)
admin = User.find_by!(username: 'admin')

def mcq_text(stem, options)
  "#{stem}\n\n" + options.each_with_index.map { |o, i| "(#{%w[A B C D][i]})  #{o}" }.join("\n")
end

# Each generator returns [stem, options (4), correct_index, difficulty]
generators = {
  'Motion in a Line' => lambda do
    u = rand(2..10); a = rand(2..6); t = rand(2..8); v = u + (a * t)
    ["A body starts with a speed of #{u} m/s and accelerates uniformly at #{a} m/s^2. What is its speed after #{t} s?", [v, v + a, v - a, v + u].map { |x| "#{x} m/s" }.shuffle, "#{v} m/s", 'easy']
  end,
  'Projectile' => lambda do
    h = [5, 10, 20, 45, 80].sample; t = Math.sqrt(2 * h / 10.0).round(2)
    ["A stone is dropped from a height of #{h} m (g = 10 m/s^2). Time to reach the ground?", [t, (t * 2).round(2), (t / 2).round(2), (t + 1).round(2)].map { |x| "#{x} s" }.shuffle, "#{t} s", 'medium']
  end,
  'Newton Laws' => lambda do
    m = rand(2..20); a = rand(1..9); f = m * a
    ["A force acts on a #{m} kg mass producing an acceleration of #{a} m/s^2. Find the force.", [f, f + m, f - a, f * 2].map { |x| "#{x} N" }.shuffle, "#{f} N", 'easy']
  end,
  'Friction' => lambda do
    mu = [0.2, 0.3, 0.4, 0.5].sample; m = rand(2..10); f = (mu * m * 10).round(1)
    ["A #{m} kg block rests on a rough surface (mu = #{mu}, g = 10 m/s^2). Maximum static friction?", [f, (f * 2).round(1), (f / 2).round(1), (f + 5).round(1)].map { |x| "#{x} N" }.shuffle, "#{f} N", 'medium']
  end,
  'Molar Mass' => lambda do
    cs = { 'H2O' => 18, 'CO2' => 44, 'NaCl' => 58.5, 'CH4' => 16, 'NH3' => 17, 'CaCO3' => 100, 'H2SO4' => 98 }
    f, m = cs.to_a.sample
    ["What is the molar mass of #{f} in g/mol?", [m, m + 2, m - 2, m * 2].map { |x| x.to_s }.shuffle, m, 'easy']
  end,
  'Stoichiometry' => lambda do
    g = [18, 36, 54, 72].sample; mol = g / 18
    ["How many moles are present in #{g} g of water (molar mass 18 g/mol)?", [mol, mol + 1, mol * 2, mol + 2].map(&:to_s).shuffle, mol, 'medium']
  end,
  'Quantum Numbers' => lambda do
    n = rand(2..5)
    ["For principal quantum number n = #{n}, how many values of the azimuthal quantum number l are possible?", [n, n - 1, n + 1, 2 * n].map(&:to_s).shuffle, n, 'medium']
  end,
  'Roots' => lambda do
    r1 = rand(1..6); r2 = rand(1..6)
    ["If the roots of x^2 - #{r1 + r2}x + #{r1 * r2} = 0 are real, what is the larger root?", [[r1, r2].max, [r1, r2].min, r1 + r2, r1 * r2].uniq.map(&:to_s).first(4).then { |o| (o + %w[10 11 12]).first(4) }.shuffle, [r1, r2].max, 'easy']
  end,
  'Discriminant' => lambda do
    b = rand(2..9); c = rand(1..5); d = b * b - (4 * c)
    ["Find the discriminant of x^2 + #{b}x + #{c} = 0.", [d, d + 4, d - 4, d + 8].map(&:to_s).shuffle, d, 'medium']
  end,
  'AP' => lambda do
    a = rand(1..8); d = rand(2..6); n = rand(5..12); s = n * ((2 * a) + ((n - 1) * d)) / 2
    ["Find the sum of the first #{n} terms of the AP with first term #{a} and common difference #{d}.", [s, s + d, s - n, s + n].map(&:to_s).shuffle, s, 'hard']
  end,
  'GP' => lambda do
    a = rand(1..4); r = rand(2..3); n = rand(3..5); t = a * (r**(n - 1))
    ["What is the #{n}th term of a GP with first term #{a} and ratio #{r}?", [t, t + r, t * r, t - a].map(&:to_s).shuffle, t, 'medium']
  end,
  'Power Rule' => lambda do
    n = rand(2..7); c = rand(2..6); k = c * n
    ["If y = #{c}x^#{n}, find dy/dx at x = 1.", [k, k + c, k - 1, c].map(&:to_s).shuffle, k, 'easy']
  end,
  'Chain Rule' => lambda do
    n = rand(2..5); k = n * 2
    ["If y = (x^2 + 1)^#{n}, find dy/dx at x = 0 ... (evaluate)", ['0', k.to_s, n.to_s, '1'].shuffle, 0, 'hard']
  end
}
bio = {
  'Algae' => [['Which pigment is the main photosynthetic pigment in red algae?', %w[Phycoerythrin Fucoxanthin Chlorophyll-b Xanthophyll], 'Phycoerythrin', 'medium'],
              ['Agar is obtained from which algae?', %w[Gelidium Fucus Ulothrix Chlamydomonas], 'Gelidium', 'easy'],
              ['Brown algae store food as?', %w[Laminarin Starch Glycogen Cellulose], 'Laminarin', 'medium']],
  'Bryophytes' => [['Which of these is a bryophyte?', %w[Funaria Pinus Fern Cycas], 'Funaria', 'easy'],
                   ['Dominant phase in the life cycle of bryophytes is?', %w[Gametophyte Sporophyte Zygote Protonema-less], 'Gametophyte', 'medium']],
  'Root' => [['Which type of root system is found in monocots?', ['Fibrous', 'Tap', 'Adventitious only', 'Pneumatophore'], 'Fibrous', 'easy'],
             ['Prop roots are seen in?', %w[Banyan Mustard Carrot Radish], 'Banyan', 'medium']],
  'Stem' => [['Underground stem of potato is a?', %w[Tuber Rhizome Bulb Corm], 'Tuber', 'easy'],
             ['Which is a stem tendril plant?', %w[Cucumber Pea Smilax Gloriosa], 'Cucumber', 'hard']],
  'Digestion' => [['Enzyme that digests starch in saliva?', ['Salivary amylase', 'Pepsin', 'Lipase', 'Trypsin'], 'Salivary amylase', 'easy'],
                  ['Which cells secrete HCl in the stomach?', ['Parietal cells', 'Chief cells', 'Goblet cells', 'Mucous neck cells'], 'Parietal cells', 'medium']],
  'Circulation' => [['Normal pacemaker of the human heart?', ['SA node', 'AV node', 'Bundle of His', 'Purkinje fibres'], 'SA node', 'easy'],
                    ['How many chambers does the human heart have?', %w[2 3 4 5], '4', 'easy']]
}

count = 0
Topic.includes(chapter: { section: :subject }).find_each do |topic|
  key = topic.name
  items = []
  if (gen = generators[key])
    attempts = 0
    while items.size < 10
      attempts += 1
      break if attempts > 200 # some topics only have a few distinct variants

      stem, opts, correct, diff = gen.call
      opts = opts.map(&:to_s)
      idx = opts.index(correct.to_s)
      next if idx.nil? || opts.uniq.size != 4 || items.any? { |i| i[0] == stem }

      items << [stem, opts, idx, diff]
    end
  elsif (list = bio[key.tr(' ', '-')] || bio[key])
    list.each do |stem, opts, correct, diff|
      shuffled = opts.shuffle
      items << [stem, shuffled, shuffled.index(correct), diff]
    end
  end

  items.each do |stem, opts, idx, diff|
    q = Question.new(topic: topic, nature: 'objective', answer_type: 'single', difficulty: diff, status: 'ready', created_by: admin,
                     source: %w[PYQ Practice Coaching-notes].sample, year: [nil, 2021, 2022, 2023].sample, ocr_status: 'unavailable')
    q.save!
    q.target_exams = [targets['NEET'], targets['MHT-CET']].compact
    version = q.versions.create!(version_number: 1, display_mode: 'image', option_mode: 'in_image', option_count: 4, created_by: admin,
                                 correct_options: [%w[A B C D][idx]], question_text: stem)
    version.question_image.attach(io: StringIO.new(render_png(mcq_text(stem, opts))), filename: "q#{q.id}.png", content_type: 'image/png')
    version.solution_text = "Correct option: #{%w[A B C D][idx]} (#{opts[idx]})."
    version.save!
    q.update!(current_version_id: version.id)
    count += 1
  end
end
puts "Created #{count} questions."
puts 'Demo logins: admin/admin123, teacher1/teacher123, student1..student20/student123'

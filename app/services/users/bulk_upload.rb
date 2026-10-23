module Users
  # Validates and creates many students from a CSV/XLSX file. All-or-nothing: if any row is invalid nothing is saved
  # and every row error is reported. With dry_run only validates (nothing is saved either way).
  #
  #   result = Users::BulkUpload.call(file: uploaded_file, dry_run: false)
  #   result.ok?        # true when every row is valid
  #   result.users      # [{ row:, id:, name:, username:, password:, roll_number:, batch_id:, batch: }]  (no id/password in dry-run)
  #   result.row_errors # [{ row: 3, name: 'Asha', messages: [...] }]
  class BulkUpload < BaseService
    Result = Struct.new(:users, :row_errors, :total_rows, :dry_run, keyword_init: true) do
      def ok? = row_errors.empty?
    end

    Lookup = Struct.new(:locations, :grades, :courses, :batches, keyword_init: true)

    ROMAN = { 'i' => 1, 'ii' => 2, 'iii' => 3, 'iv' => 4, 'v' => 5, 'vi' => 6, 'vii' => 7, 'viii' => 8, 'ix' => 9, 'x' => 10,
              'xi' => 11, 'xii' => 12 }.freeze

    def initialize(file:, dry_run: false)
      super()
      @file = file
      @dry_run = dry_run
      @users = []
      @row_errors = []
    end

    def call # rubocop:disable Metrics/CyclomaticComplexity
      rows = BulkUploadParser.call(file: @file)
      lookup = build_lookup
      ActiveRecord::Base.transaction do
        rows.each { |row| process(row, lookup) }
        raise ActiveRecord::Rollback if @row_errors.any? || @dry_run
      end
      sync_rosters if @row_errors.empty? && !@dry_run
      users = @row_errors.empty? ? @users.map { |u| public_entry(u) } : []
      Result.new(users: users, row_errors: @row_errors, total_rows: rows.size, dry_run: @dry_run)
    end

    private

    def process(row, lookup)
      values = row.cells
      messages = []
      batch = resolve_batch(values, lookup, messages)
      extra = parse_extra_time(values['extra_time_percent'], messages)
      return add_errors(row, messages) if messages.any?

      create_student(row, values, batch, extra)
    end

    def create_student(row, values, batch, extra)
      result = nil
      ActiveRecord::Base.transaction(requires_new: true) do
        result = Create.call(attrs: attributes_for(values, batch, extra), sync: false, hash_password: !@dry_run)
      end
      @users << { row: row.number, user: result.user, password: result.generated_password || values['password'].presence, batch: batch }
    rescue ActiveRecord::RecordInvalid => e
      add_errors(row, e.record.errors.full_messages, values['name'])
    rescue UnprocessableError => e
      add_errors(row, e.errors, values['name'])
    end

    def attributes_for(values, batch, extra)
      username = values['username'].presence || UsernameGenerator.call(name: values['name'], roll: values['roll_number'])
      {
        'role' => 'student', 'name' => values['name'], 'username' => username, 'password' => values['password'].presence,
        'email' => values['email'], 'mobile' => values['mobile'], 'batch_id' => batch.id,
        'roll_number' => values['roll_number'], 'parent_name' => values['parent_name'], 'parent_mobile' => values['parent_mobile'],
        'parent_email' => values['parent_email'], 'extra_time_percent' => extra
      }
    end

    def add_errors(row, messages, name = row.cells['name'])
      @row_errors << { row: row.number, name: name.presence, messages: messages }
    end

    def sync_rosters
      @users.each { |entry| Exams::SyncRoster.call(student: entry[:user]) if entry[:batch] }
    end

    def public_entry(entry)
      user = entry[:user]
      base = { row: entry[:row], name: user.name, username: user.username, roll_number: user.student_profile&.roll_number,
               batch_id: entry[:batch]&.id, batch: entry[:batch]&.display_name }
      return base if @dry_run

      base.merge(id: user.id, password: entry[:password])
    end

    # ---- resolving names -------------------------------------------------------------------------------------------

    def build_lookup
      batches = Batch.includes(course: %i[location grade]).to_a
      Lookup.new(locations: Location.all.group_by { |l| norm(l.name) }, grades: Grade.unscoped.all.to_a,
                 courses: Course.includes(:location, :grade).group_by { |c| [c.location_id, c.grade_id] },
                 batches: batches.group_by(&:course_id))
    end

    def resolve_batch(values, lookup, messages)
      { 'name' => 'Name', 'location' => 'Location', 'class' => 'Class' }.each do |key, label|
        messages << "#{label} is required." if values[key].blank?
      end
      return nil if messages.any?

      location = find_location(values['location'], lookup, messages)
      grade = find_grade(values['class'], lookup, messages)
      course = find_course(location, grade, lookup, messages) if location && grade
      find_batch(course, values, lookup, messages) if course
    end

    def find_location(name, lookup, messages)
      location = lookup.locations[norm(name)]&.first
      messages << "Location '#{name}' was not found." unless location
      messages << "Location '#{location.name}' is inactive." if location && !location.active
      location if location&.active
    end

    def find_grade(text, lookup, messages) # rubocop:disable Metrics/CyclomaticComplexity
      key = norm(text).delete_prefix('class ').delete_prefix('grade ').delete_prefix('std ').strip
      level = key[/\A\d+\z/]&.to_i || ROMAN[key] || text.to_s[/\d+/]&.to_i
      grade = lookup.grades.find { |g| g.level == level || norm(g.name) == norm(text) }
      messages << "Class '#{text}' was not found (use 1 to 12 or e.g. 'Class 11')." unless grade
      grade
    end

    def find_course(location, grade, lookup, messages)
      course = lookup.courses[[location.id, grade.id]]&.first
      messages << "#{grade.name} is not offered at #{location.name}." unless course
      messages << "#{grade.name} at #{location.name} is inactive." if course && !course.active
      course if course&.active
    end

    # A class without batches has one hidden default batch; otherwise the batch is found by name (and type, when the
    # same name exists under several types).
    def find_batch(course, values, lookup, messages)
      candidates = lookup.batches[course.id].to_a
      return candidates.find(&:default_batch) unless course.has_batches

      name = values['batch']
      if name.blank?
        messages << "Batch is required for #{course.grade.name} at #{course.location.name}."
        return nil
      end

      matches = narrow_by_type(candidates.select { |b| !b.default_batch && norm(b.name) == norm(name) }, values['batch_type'], messages)
      pick_batch(matches, name, course, messages)
    end

    def pick_batch(matches, name, course, messages)
      batch = matches.select(&:active).max_by(&:academic_year) || matches.first
      messages << "Batch '#{name}' was not found in #{course.grade.name} at #{course.location.name}." if batch.nil? && messages.empty?
      messages << "Batch '#{batch.name}' is inactive." if batch && !batch.active
      batch if batch&.active
    end

    def narrow_by_type(matches, type, messages)
      return matches if matches.empty?

      if type.present?
        narrowed = matches.select { |b| b.batch_type == Course.slug_type(type) }
        messages << "Batch '#{matches.first.name}' has no batch type '#{type}'." if narrowed.empty?
        return narrowed
      end
      types = matches.map(&:batch_type).uniq
      if types.size > 1
        messages << "Batch '#{matches.first.name}' exists in several batch types (#{types.map(&:humanize).to_sentence}): " \
                    'fill the batch_type column.'
      end
      matches
    end

    def parse_extra_time(value, messages)
      return 0 if value.blank?

      number = Integer(value.to_s.delete_suffix('%').strip, 10)
      return number if number.between?(0, 200)

      messages << 'Extra time percent must be between 0 and 200.'
      nil
    rescue ArgumentError
      messages << 'Extra time percent must be a whole number.'
      nil
    end

    def norm(text)
      text.to_s.strip.downcase.gsub(/\s+/, ' ')
    end
  end
end

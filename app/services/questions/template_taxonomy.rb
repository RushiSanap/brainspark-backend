module Questions
  # Finds the topic a template row names, by name: subject > class > section > chapter > topic (capital letters and extra spaces
  # ignored, archived nodes refused). Found#problems says what was not found, with the path that did exist.
  class TemplateTaxonomy
    Found = Struct.new(:topic, :path, :problems, keyword_init: true)
    LEVELS = [%w[Section section], %w[Chapter chapter], %w[Topic topic]].freeze

    def self.find(values) = new(values).find

    def initialize(values)
      @values = values
    end

    def find
      missing = %w[subject class section chapter topic].select { |key| @values[key].blank? }
      return failed(missing.map { |key| "#{key.capitalize} is required." }) if missing.any?

      subject = Subject.where(archived_at: nil).find_by(['lower(name) = ?', norm(@values['subject'])])
      return failed("Subject '#{@values['subject']}' was not found.") unless subject

      grade = find_grade
      return failed("Class '#{@values['class']}' was not found (use e.g. 'Class 11').") unless grade

      walk(subject, grade)
    end

    private

    def walk(subject, grade)
      trail = [subject.name, grade.name]
      scope = Section.where(subject_id: subject.id, grade_id: grade.id, archived_at: nil)
      node = nil
      LEVELS.each do |label, key|
        node = scope.find_by(['lower(name) = ?', norm(@values[key])])
        return failed("#{label} '#{@values[key]}' was not found in #{trail.join(' › ')}.") unless node

        trail << node.name
        scope = children(node)
      end
      Found.new(topic: node, path: trail.join(' › '), problems: [])
    end

    def children(node)
      case node
      when Section then node.chapters.where(archived_at: nil)
      when Chapter then node.topics.where(archived_at: nil)
      end
    end

    def find_grade
      key = norm(@values['class']).delete_prefix('class ').delete_prefix('grade ').strip
      level = key[/\A\d+\z/]&.to_i
      Grade.all.find { |g| g.level == level || norm(g.name) == norm(@values['class']) }
    end

    def failed(messages) = Found.new(topic: nil, path: nil, problems: Array(messages))

    def norm(text) = text.to_s.squish.downcase
  end
end

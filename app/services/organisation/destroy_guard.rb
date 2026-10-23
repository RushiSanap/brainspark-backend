module Organisation
  # Deletes a location / class / batch only when nothing depends on it. Otherwise raises ConflictError (HTTP 409)
  # with a message that points the admin to deactivating instead. The hidden default batch of a class without batches
  # is removed together with its class.
  class DestroyGuard < BaseService
    def self.usage(record)
      new(record: record).usage
    end

    def initialize(record:)
      super()
      @record = record
    end

    def usage
      usage_for(@record)
    end

    def call
      refuse_with_students!
      usage = usage_for(@record)
      if usage.any?
        raise ConflictError, "#{label} is in use (#{usage.to_sentence}), so it cannot be deleted. " \
                             'Deactivate it instead by setting active to false.'
      end

      destroy!
    end

    private

    # Students are never deleted (accounts are only deactivated and keep their batch), so the way out is moving them.
    def refuse_with_students!
      case @record
      when Batch then refuse(@record, "Batch '#{@record.name}'", 'batch')
      when Course then refuse_class
      end
    end

    def refuse_class
      what = "#{@record.grade.name} at #{@record.location.name}"
      batches = @record.named_batches.count
      if batches.positive?
        raise ConflictError, "#{what} cannot be deleted because it still has #{batches == 1 ? '1 batch' : "#{batches} batches"}. " \
                             'Delete the batches first (move their students to another batch), or deactivate the class instead.'
      end
      refuse(@record.default_batch, what, 'class')
    end

    def refuse(batch, what, kind)
      count = batch&.student_profiles&.count.to_i
      return if count.zero?

      students = count == 1 ? '1 student' : "#{count} students"
      raise ConflictError, "#{what} cannot be deleted because it still has #{students}. " \
                           "Move #{count == 1 ? 'the student' : 'them'} to another #{kind} first (Students > Move), " \
                           'or deactivate it instead.'
    end

    def destroy!
      ActiveRecord::Base.transaction do
        case @record
        when Location then destroy_location_classes
        when Course then destroy_class(@record)
        end
        @record.destroy! unless @record.is_a?(Course)
      end
    end

    def destroy_location_classes
      @record.courses.to_a.each { |c| destroy_class(c) }
      @record.courses.reset
    end

    def destroy_class(course)
      course.batches.where(default_batch: true).destroy_all
      course.batches.reset
      course.destroy!
    end

    def label
      name = @record.try(:name) || @record.try(:grade)&.name
      "#{@record.class.model_name.human} '#{name}'"
    end

    def usage_for(record)
      case record
      when Location then location_usage(record)
      when Course then course_usage(record)
      when Batch then batch_usage(record)
      else []
      end
    end

    def location_usage(location)
      in_use = location.courses.count { |c| usage_for(c).any? }
      counted('class with batches or students', in_use, 'classes with batches or students')
    end

    def course_usage(course)
      default = course.default_batch
      counted('batch', course.named_batches.count, 'batches') + (default ? batch_usage(default) : [])
    end

    def batch_usage(batch)
      assignments = ExamAssignment.where(assignable_type: 'Batch', assignable_id: batch.id).count
      counted('student', batch.student_profiles.count) + counted('enrollment record', batch.batch_enrollments.count) +
        counted('exam assignment', assignments)
    end

    def counted(word, count, plural = nil)
      return [] if count.zero?

      [count == 1 ? "1 #{word}" : "#{count} #{plural || "#{word}s"}"]
    end
  end
end

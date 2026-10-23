class ApplicationRecord < ActiveRecord::Base
  primary_abstract_class

  # String-backed enum with validation. Values are prefixed with the attribute name
  # (e.g. exam.navigation_free?) except for `status`, which is unprefixed (exam.draft?).
  def self.string_enum(name, values, prefix: (name.to_sym != :status), **options)
    enum name, values.to_h { |v| [v.to_sym, v.to_s] }, prefix: prefix, validate: true, **options
  end
end

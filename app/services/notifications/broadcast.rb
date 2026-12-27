module Notifications
  # Creates an in-app notification (and an email, if the user has an address) for each user.
  #   Notifications::Broadcast.call(users: scope_or_array, kind: 'exam_scheduled', title: '...', body: '...', data: { exam_id: 1 })
  # Set `parents: true` to also email each student's parent_email (no in-app copy).
  # Rows are inserted in slices of 500, so broadcasting to thousands of students stays fast. Returns the number of users reached.
  class Broadcast < BaseService
    SLICE = 500
    # Kinds that are also sent as push notifications to the students' devices.
    PUSH_KINDS = %w[exam_reminder].freeze

    def initialize(users:, kind:, title:, body: nil, data: {}, email: true, parents: false, image_url: nil) # rubocop:disable Metrics/ParameterLists
      super()
      @users = users
      @kind = kind
      @title = title
      @body = body
      @data = data
      @email = email
      @parents = parents
      @image_url = image_url
    end

    def call
      count = 0
      each_slice do |users|
        deliver_slice(users)
        count += users.size
      end
      count
    end

    private

    def deliver_slice(users)
      ids = insert_notifications(users)
      users.each { |user| NotificationEmailJob.perform_later(ids[user.id]) if user.email.present? && ids[user.id] } if @email
      users.each { |user| ParentEmailJob.perform_later(user.id, @kind, @title, @body.to_s) } if @parents
      enqueue_push(users)
    end

    def enqueue_push(users)
      return unless PUSH_KINDS.include?(@kind)

      PushNotificationJob.perform_later(users.map(&:id), @kind, @title, @body.to_s, @data.stringify_keys, @image_url)
    end

    # Returns { user_id => notification_id }
    def insert_notifications(users)
      rows = users.map { |user| { user_id: user.id, kind: @kind, title: @title, body: @body, data: @data } }
      inserted = Notification.insert_all(rows, returning: %w[id user_id]) # rubocop:disable Rails/SkipsModelValidations
      inserted.to_h { |row| [row['user_id'], row['id']] }
    end

    def each_slice(&)
      if @users.respond_to?(:find_in_batches)
        @users.find_in_batches(batch_size: SLICE, &)
      else
        Array(@users).each_slice(SLICE, &)
      end
    end
  end
end

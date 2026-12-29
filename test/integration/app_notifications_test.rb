# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

class AppNotificationsTest < Redmine::IntegrationTest
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles,
           :trackers, :projects_trackers, :enabled_modules, :issue_statuses,
           :issues, :journals, :journal_details, :enumerations, :workflows, :user_preferences

  def setup
    # Blank Faye address: deliver must not open a connection.
    Setting.plugin_redmine_app_notifications =
      Setting.plugin_redmine_app_notifications.merge('faye_server_adress' => '')
    @author = User.find(2)
    @recipient = User.find(3)
    @recipient.update_columns(app_notification: true, mail_notification: 'all')
    @issue = Issue.find(1)
    @issue.update_columns(assigned_to_id: @recipient.id)
    AppNotification.delete_all
  end

  def test_note_on_an_issue_notifies_the_assignee
    log_user('jsmith', 'jsmith')
    assert_difference -> { AppNotification.where(recipient_id: @recipient.id).count }, 1 do
      put "/issues/#{@issue.id}", params: { issue: { notes: 'a note' } }
      assert_response :redirect
    end
    assert_equal @issue.id, AppNotification.last.issue_id
  end

  def test_index_lists_unread_notifications
    notification = create_notification
    log_user('dlopper', 'foo')

    get '/app-notifications'

    assert_response :success
    assert_select "a[href*='/app-notifications/#{notification.id}']"
  end

  def test_index_xhr_renders_the_dropdown
    create_notification
    log_user('dlopper', 'foo')

    get '/app-notifications', xhr: true

    assert_response :success
    assert_select '#notificationsContainer'
  end

  def test_view_marks_the_notification_as_read
    notification = create_notification
    log_user('dlopper', 'foo')

    get "/app-notifications/#{notification.id}", params: { issue_id: @issue.id }

    assert_redirected_to "/issues/#{@issue.id}"
    assert notification.reload.viewed
  end

  def test_view_does_not_touch_the_notification_of_another_user
    notification = create_notification
    log_user('jsmith', 'jsmith')

    get "/app-notifications/#{notification.id}", params: { issue_id: @issue.id }

    assert_not notification.reload.viewed
  end

  def test_view_all_marks_every_own_notification_as_read
    2.times { create_notification }
    log_user('dlopper', 'foo')

    post '/app-notifications/view-all'

    assert_redirected_to '/app-notifications'
    assert_equal 0, AppNotification.where(recipient_id: @recipient.id, viewed: false).count
  end

  def test_deleting_an_issue_deletes_its_notifications
    kept = create_notification
    gone = Issue.generate!(project_id: 1)
    AppNotification.create!(issue: gone, author: @author, recipient: @recipient)
    gone.destroy
    log_user('dlopper', 'foo')

    get '/app-notifications'

    assert_equal [kept.id], AppNotification.pluck(:id)
    assert_select '#notification_count', text: '1'
  end

  def test_no_badge_when_nothing_is_unread
    gone = Issue.generate!(project_id: 1)
    AppNotification.create!(issue: gone, author: @author, recipient: @recipient)
    gone.destroy
    log_user('dlopper', 'foo')

    get '/app-notifications'

    assert_response :success
    assert_select '#notification_count', 0
  end

  def test_leftovers_of_issues_deleted_before_are_marked_as_read_and_not_listed
    kept = create_notification
    gone = Issue.generate!(project_id: 1)
    old = Array.new(6) { AppNotification.create!(issue: gone, author: @author, recipient: @recipient) }
    Issue.where(id: gone.id).delete_all # no callback: like the rows written before 1.3
    require File.expand_path('../../db/migrate/004_mark_notifications_of_deleted_issues_as_read', __dir__)
    ActiveRecord::Migration.suppress_messages { MarkNotificationsOfDeletedIssuesAsRead.migrate(:up) }
    log_user('dlopper', 'foo')

    assert old.all? { |n| n.reload.viewed }
    assert_not kept.reload.viewed

    get '/app-notifications', params: { new: 1, viewed: 1 }

    assert_select '#notification_count', text: '1'
    assert_select 'div.notification', 1

    get '/app-notifications', xhr: true

    assert_select '#notificationsBody .notification-container', 1
  end

  def test_pages_have_valid_markup_and_do_not_overlap
    time = Time.now
    ids = Array.new(12) { create_notification.tap { |n| n.update_columns(created_on: time) }.id }
    log_user('dlopper', 'foo')

    seen = [1, 2].flat_map do |page|
      get '/app-notifications', params: { new: 1, page: page }
      # A list inside a paragraph is moved out of it by browsers and loses its style.
      assert_select 'p.pagination', 0
      assert_select 'span.pagination ul.pages li.current', text: page.to_s
      assert_select "span.pagination a[href*='new=1']"
      css_select('a.view-notification').map { |a| a['href'][%r{app-notifications/(\d+)}, 1].to_i }
    end

    assert_equal ids.reverse, seen
  end

  private

  def create_notification
    AppNotification.create!(issue: @issue, author: @author, recipient: @recipient)
  end
end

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

  private

  def create_notification
    AppNotification.create!(issue: @issue, author: @author, recipient: @recipient)
  end
end

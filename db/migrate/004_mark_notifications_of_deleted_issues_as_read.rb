# Nobody can open these, but the badge counted them. No row is deleted.
class MarkNotificationsOfDeletedIssuesAsRead < ActiveRecord::Migration[6.1]
    def self.up
        execute <<~SQL
            UPDATE app_notifications SET viewed = #{connection.quoted_true}
            WHERE viewed = #{connection.quoted_false}
            AND NOT EXISTS (SELECT 1 FROM issues WHERE issues.id = app_notifications.issue_id)
        SQL
    end

    def self.down
    end
end

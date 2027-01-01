class RenameAuthenticationTablesForAletheia < ActiveRecord::Migration[8.1]
  def change
    rename_table :continuum_oidc_attempts, :aletheia_oidc_attempts
    rename_table :continuum_sessions, :aletheia_sessions
    rename_table :continuum_session_handles, :aletheia_session_handles
    rename_column :aletheia_session_handles, :continuum_session_id, :aletheia_session_id
  end
end

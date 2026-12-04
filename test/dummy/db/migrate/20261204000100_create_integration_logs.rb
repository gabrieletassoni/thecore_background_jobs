# The table a host's IntegrationLog (mytask-imas) writes to, for the first-boot Redis import's
# summary. The model is defined only by the test that needs it: the dummy app has no IntegrationLog.
class CreateIntegrationLogs < ActiveRecord::Migration[7.1]
  def change
    create_table :integration_logs do |t|
      t.string :severity
      t.string :description
      t.jsonb :data
      t.timestamps
    end
  end
end

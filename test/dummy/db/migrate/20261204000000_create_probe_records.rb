class CreateProbeRecords < ActiveRecord::Migration[7.1]
  def change
    create_table :probe_records do |t|
      t.string :name
    end
  end
end

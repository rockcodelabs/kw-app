# frozen_string_literal: true

# `rentable` ("Wolno?") was an allow-list flag; it is replaced by `blocked` ("Zablokowane"), its inverse.
# The data is inverted so items that are unavailable today stay unavailable.
class ReplaceRentableWithBlockedOnItems < ActiveRecord::Migration[7.0]
  def up
    rename_column :items, :rentable, :blocked
    execute 'UPDATE items SET blocked = NOT COALESCE(blocked, FALSE)'
  end

  def down
    execute 'UPDATE items SET blocked = NOT COALESCE(blocked, FALSE)'
    rename_column :items, :blocked, :rentable
  end
end

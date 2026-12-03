# frozen_string_literal: true

class AddLabelStateToLibraryItems < ActiveRecord::Migration[7.0]
  def change
    # 0 unknown (not inventoried yet), 1 present (a label is on the book), 2 needed (print one).
    add_column :library_items, :label_status, :integer, null: false, default: 0
    add_column :library_items, :flag_needed, :boolean, null: false, default: false
  end
end

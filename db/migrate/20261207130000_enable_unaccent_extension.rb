# frozen_string_literal: true

# The archive search ignores Polish diacritics (see docs/DOCUMENT_ARCHIVE_PLAN.md, decision 11):
# `unaccent('Żółciński')` => 'Zolcinski'. A contrib extension shipped with PostgreSQL, nothing to install.
class EnableUnaccentExtension < ActiveRecord::Migration[7.0]
  def change
    enable_extension 'unaccent'
  end
end

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Archive::DocumentHistory do
  let(:editor) { create(:user, first_name: 'Anna', last_name: 'Nowak') }
  let(:creator) { create(:user, first_name: 'Jan', last_name: 'Kowalski') }
  let(:document) do
    PaperTrail.request(whodunnit: nil, enabled: true) { create(:archive_document, title: 'Umowa', created_by: creator) }
  end

  def edit(user: editor, &block)
    PaperTrail.request(whodunnit: user&.id&.to_s, enabled: true, &block)
  end

  def entries
    described_class.new(document.reload).entries
  end

  def change_of(entry, label)
    entry.changes.find { |change| change.label == label }
  end

  it 'starts with the creation, by the person who added the document (the history had no editor)' do
    entry = entries.last

    expect(entry).to have_attributes(title: 'Dodano dokument', who: 'Jan Kowalski')
    expect(entry.at).to be_within(1.minute).of(Time.current)
    expect(change_of(entry, 'Tytuł')).to have_attributes(from: nil, to: 'Umowa')
  end

  it 'lists the newest entry first' do
    edit { document.update!(title: 'Umowa o dzieło') }
    edit { document.update!(author: 'Jan Nowak') }

    expect(entries.map(&:title)).to eq(['Zmieniono dane', 'Zmieniono dane', 'Dodano dokument'])
    expect(change_of(entries.first, 'Autor')).to be_present
  end

  describe 'a change of data' do
    it 'says who changed what, from what to what' do
      edit { document.update!(title: 'Umowa o dzieło') }

      entry = entries.first
      expect(entry.who).to eq('Anna Nowak')
      expect(entry.changes.size).to eq(1)
      expect(change_of(entry, 'Tytuł')).to have_attributes(from: 'Umowa', to: 'Umowa o dzieło')
    end

    it 'shows the kind and the date the way the screens do' do
      edit { document.update!(kind: :letter, document_date: Date.new(2026, 4, 29)) }

      entry = entries.first
      expect(change_of(entry, 'Rodzaj')).to have_attributes(from: nil, to: 'Pismo')
      expect(change_of(entry, 'Data dokumentu')).to have_attributes(from: nil, to: '29.04.2026')
    end

    it 'shows the numbers and the name written on the document' do
      edit { document.update!(internal_number: 'KW/1', external_number: 'BP.1/2026', counterparty_name: 'Urząd') }

      labels = entries.first.changes.map(&:label)
      expect(labels).to match_array(['Numer w klubie', 'Numer na dokumencie', 'Strona dokumentu'])
    end

    it 'shows a cleared value as empty' do
      edit { document.update!(title: nil) }

      expect(change_of(entries.first, 'Tytuł')).to have_attributes(from: 'Umowa', to: nil)
    end

    it 'names the contractor and the member instead of showing ids' do
      acme = create(:settlement_contractor, name: 'ACME Sp. z o.o.')
      member = create(:user, first_name: 'Ewa', last_name: 'Zielona')
      edit { document.update!(contractor: acme) }
      edit { document.update!(contractor: nil, member: member) }

      newest, older = entries.first(2)
      expect(change_of(newest, 'Kontrahent')).to have_attributes(from: 'ACME Sp. z o.o.', to: nil)
      expect(change_of(newest, 'Członek')).to have_attributes(from: nil, to: 'Ewa Zielona')
      expect(change_of(older, 'Kontrahent')).to have_attributes(from: nil, to: 'ACME Sp. z o.o.')
    end

    it 'does not fail for a contractor or member that was deleted since' do
      acme = create(:settlement_contractor, name: 'ACME')
      edit { document.update!(contractor: acme) }
      acme.destroy!

      expect(change_of(entries.first, 'Kontrahent').to).to eq('(usunięty kontrahent)')
    end

    it 'does not list technical columns' do
      labels = entries.flat_map { |entry| entry.changes.map(&:label) }

      expect(labels).not_to include('id', 'created_by_id')
    end
  end

  describe 'the trash' do
    it 'shows who moved the document to the trash, although the timestamp makes the changeset unreadable' do
      edit { document.update!(deleted_at: Time.current) }

      entry = entries.first
      expect(entry).to have_attributes(title: 'Przeniesiono do kosza', who: 'Anna Nowak', changes: [])
    end

    it 'shows who restored it' do
      edit { document.update!(deleted_at: Time.current) }
      edit(user: creator) { document.update!(deleted_at: nil) }

      expect(entries.first).to have_attributes(title: 'Przywrócono z kosza', who: 'Jan Kowalski')
      expect(entries.map(&:title)).to eq(['Przywrócono z kosza', 'Przeniesiono do kosza', 'Dodano dokument'])
    end

    it 'keeps the data changes that came with the trash entry' do
      edit { document.update!(deleted_at: Time.current, title: 'Stara umowa') }

      entry = entries.first
      expect(entry.title).to eq('Przeniesiono do kosza')
      expect(change_of(entry, 'Tytuł')).to have_attributes(from: 'Umowa', to: 'Stara umowa')
    end
  end

  describe 'who' do
    it 'is an unknown user when nobody was recorded' do
      edit(user: nil) { document.update!(title: 'Inna') }

      expect(entries.first.who).to eq('Nieznany użytkownik')
    end

    it 'is an unknown user for a user that was deleted since, or a name that is not a user id' do
      gone = create(:user)
      edit(user: gone) { document.update!(title: 'Inna') }
      gone.destroy!
      PaperTrail.request(whodunnit: 'System', enabled: true) { document.update!(title: 'Jeszcze inna') }

      expect(entries.first(2).map(&:who)).to eq(['Nieznany użytkownik', 'Nieznany użytkownik'])
    end
  end

  it 'does not read every user and contractor one by one' do
    acme = create(:settlement_contractor)
    edit { document.update!(title: 'A', contractor: acme) }
    counts = []
    counter = ->(*, payload) { counts << 1 unless payload[:name] == 'SCHEMA' }
    few = ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') do
      entries
      counts.size
    end

    4.times { |index| edit(user: create(:user)) { document.update!(title: "B#{index}", contractor: nil) } }
    counts.clear
    many = ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') do
      entries
      counts.size
    end

    expect(many).to eq(few)
  end

  it 'has only the creation for a document nobody changed' do
    expect(entries.map(&:title)).to eq(['Dodano dokument'])
  end

  it 'survives a version with unreadable changes' do
    edit { document.update!(title: 'Inna') }
    document.versions.last.update_columns(object_changes: "--- !ruby/object:Object {}\n")

    expect(entries.last(2).map(&:title)).to eq(['Zmieniono dane', 'Dodano dokument'])
    expect(entries.first.changes).to eq([])
  end
end

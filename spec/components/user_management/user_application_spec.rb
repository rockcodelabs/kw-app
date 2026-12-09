# frozen_string_literal: true

require 'rails_helper'

RSpec.describe UserManagement::UserApplication do
  after { Timecop.return }

  def form(**attrs)
    UserManagement::ProfileForm.new(
      first_name: 'Albert', last_name: 'Ratajczak', email: 'albert@example.com', phone: '795611048',
      birth_date: '1990-01-18', birth_place: 'Leszno', gender: 'male', city: 'Skawina', postal_code: '32-050',
      photo: 'photo.jpg', acomplished_courses: %w[basic instructors], sections: ['sww'], terms_of_service: true,
      **attrs
    )
  end

  # birth_date 1990 => regular (not youth) fee in 2026

  context 'in the reduced fee window (7.12.2026)' do
    before { Timecop.freeze('2026-12-07 12:00'.to_time) }

    it 'stores the chosen current year and the reduced cost' do
      result = described_class.create(form: form(fee_year: 2026), photo: nil, course_cert: nil)
      profile = Db::Profile.find_by(email: 'albert@example.com')

      expect(result.success?).to eq(true)
      expect(profile.fee_year).to eq(2026)
      expect(profile.cost).to eq(75) # instructors: no entry fee
    end

    it 'defaults to the current year when no year is given' do
      described_class.create(form: form, photo: nil, course_cert: nil)
      profile = Db::Profile.find_by(email: 'albert@example.com')

      expect(profile.fee_year).to eq(2026)
      expect(profile.cost).to eq(75)
    end

    it 'charges the full fee when the next year is chosen' do
      described_class.create(form: form(fee_year: 2027), photo: nil, course_cert: nil)
      profile = Db::Profile.find_by(email: 'albert@example.com')

      expect(profile.fee_year).to eq(2027)
      expect(profile.cost).to eq(150)
      expect(profile.description).to include('za rok 2027')
    end

    it 'adds the entry fee for a regular applicant' do
      regular = form(fee_year: 2026, acomplished_courses: ['basic'], course_cert: 'cert.pdf')
      described_class.create(form: regular, photo: nil, course_cert: nil)
      profile = Db::Profile.find_by(email: 'albert@example.com')

      expect(profile.cost).to eq(125) # 50 entry fee + 75 reduced fee
    end

    it 'rejects a year outside the current and the next one' do
      result = described_class.create(form: form(fee_year: 2030), photo: nil, course_cert: nil)

      expect(result.invalid?).to eq(true)
      expect(Db::Profile.find_by(email: 'albert@example.com')).to be_nil
    end
  end
end

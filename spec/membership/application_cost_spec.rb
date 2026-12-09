require 'rails_helper'

describe UserManagement::ApplicationCost do
  after { Timecop.return }

  describe '.for' do
    context 'no profile' do
      it do
        result = UserManagement::ApplicationCost.for(profile: nil)
        expect(result.not_found?).to eq(true)
      end
    end

    context 'months 1-8' do
      before { Timecop.freeze('2016-06-19'.to_date) }
      it 'other' do
        profile = build(:profile_form)
        result = UserManagement::ApplicationCost.for(profile: profile)

        expect(result.first_fee).to eq(50)
        expect(result.year_fee).to eq(100) # Youth rate (1990 birth = 26 years old in 2016)
      end
    end

    context 'months 9-11' do
      before { Timecop.freeze('2016-10-19'.to_date) }
      it 'other' do
        profile = build(:profile_form)
        result = UserManagement::ApplicationCost.for(profile: profile)

        expect(result.first_fee).to eq(50)
        expect(result.year_fee).to eq(50) # Youth rate discounted (1990 birth = 26 years old in 2016)
      end
    end

    context 'months 11-12 (still reduced, until 31.12)' do
      before { Timecop.freeze('2016-11-19'.to_date) }
      it 'other' do
        profile = build(:profile_form)
        result = UserManagement::ApplicationCost.for(profile: profile)

        expect(result.first_fee).to eq(50)
        expect(result.year_fee).to eq(50) # Youth rate discounted (1990 birth = 26 years old in 2016)
      end
    end

    context 'months 1-8' do
      before { Timecop.freeze('2016-06-19'.to_date) }
      it 'other club' do
        profile = build(:profile_form, acomplished_courses: ['basic', 'other_club'])
        result = UserManagement::ApplicationCost.for(profile: profile)

        expect(result.first_fee).to eq(0)
        expect(result.year_fee).to eq(100) # Youth rate (1990 birth = 26 years old in 2016)
      end
    end

    context 'months 9-11' do
      before { Timecop.freeze('2016-10-19'.to_date) }
      it 'other club' do
        profile = build(:profile_form, acomplished_courses: ['basic', 'other_club'])
        result = UserManagement::ApplicationCost.for(profile: profile)

        expect(result.first_fee).to eq(0)
        expect(result.year_fee).to eq(50) # Youth rate discounted (1990 birth = 26 years old in 2016)
      end
    end

    context 'months 11-12 (still reduced, until 31.12)' do
      before { Timecop.freeze('2016-11-19'.to_date) }
      it 'other club' do
        profile = build(:profile_form, acomplished_courses: ['basic', 'other_club'])
        result = UserManagement::ApplicationCost.for(profile: profile)

        expect(result.first_fee).to eq(0)
        expect(result.year_fee).to eq(50) # Youth rate discounted (1990 birth = 26 years old in 2016)
      end
    end

    context 'months 1-8' do
      before { Timecop.freeze('2016-06-19'.to_date) }
      it 'reactivation' do
        profile = build(:profile_form)
        result = UserManagement::ApplicationCost.for(profile: profile)

        expect(result.first_fee).to eq(50)
        expect(result.year_fee).to eq(100) # Youth rate (1990 birth = 26 years old in 2016)
      end
    end

    context 'months 9-11' do
      before { Timecop.freeze('2016-10-19'.to_date) }
      it 'reactivation' do
        profile = build(:profile_form)
        result = UserManagement::ApplicationCost.for(profile: profile)

        expect(result.first_fee).to eq(50)
        expect(result.year_fee).to eq(50) # Youth rate discounted (1990 birth = 26 years old in 2016)
      end
    end

    context 'months 11-12 (still reduced, until 31.12)' do
      before { Timecop.freeze('2016-11-19'.to_date) }
      it 'reactivation' do
        profile = build(:profile_form)
        result = UserManagement::ApplicationCost.for(profile: profile)

        expect(result.first_fee).to eq(50)
        expect(result.year_fee).to eq(50) # Youth rate discounted (1990 birth = 26 years old in 2016)
      end
    end

    context 'months 1-8' do
      before { Timecop.freeze('2016-06-19'.to_date) }
      it 'internal basic' do
        profile = build(:profile_form, acomplished_courses: ['basic_kw'])
        result = UserManagement::ApplicationCost.for(profile: profile)

        expect(result.first_fee).to eq(50)
        expect(result.year_fee).to eq(0)
      end
    end

    context 'months 9-11' do
      before { Timecop.freeze('2016-10-19'.to_date) }
      it 'internal basic' do
        profile = build(:profile_form, acomplished_courses: ['basic_kw'])
        result = UserManagement::ApplicationCost.for(profile: profile)

        expect(result.first_fee).to eq(50)
        expect(result.year_fee).to eq(0)
      end
    end

    context 'months 11-12 (still reduced, until 31.12)' do
      before { Timecop.freeze('2016-11-19'.to_date) }
      it 'internal basic' do
        profile = build(:profile_form, acomplished_courses: ['basic_kw'])
        result = UserManagement::ApplicationCost.for(profile: profile)

        expect(result.first_fee).to eq(50)
        expect(result.year_fee).to eq(0)
      end
    end

    context 'months 1-8' do
      before { Timecop.freeze('2016-06-19'.to_date) }
      it 'external basic' do
        profile = build(:profile_form, acomplished_courses: ['basic'])
        result = UserManagement::ApplicationCost.for(profile: profile)

        expect(result.first_fee).to eq(50)
        expect(result.year_fee).to eq(100) # Youth rate (1990 birth = 26 years old in 2016)
      end
    end

    context 'months 9-11' do
      before { Timecop.freeze('2016-10-19'.to_date) }
      it 'external basic' do
        profile = build(:profile_form, acomplished_courses: ['basic'])
        result = UserManagement::ApplicationCost.for(profile: profile)

        expect(result.first_fee).to eq(50)
        expect(result.year_fee).to eq(50) # Youth rate discounted (1990 birth = 26 years old in 2016)
      end
    end

    context 'months 11-12 (still reduced, until 31.12)' do
      before { Timecop.freeze('2016-11-19'.to_date) }
      it 'external basic' do
        profile = build(:profile_form, acomplished_courses: ['basic'])
        result = UserManagement::ApplicationCost.for(profile: profile)

        expect(result.first_fee).to eq(50)
        expect(result.year_fee).to eq(50) # Youth rate discounted (1990 birth = 26 years old in 2016)
      end
    end

    context 'months 1-8' do
      before { Timecop.freeze('2016-06-19'.to_date) }
      it 'inctructor' do
        profile = build(:profile_form, acomplished_courses: ['instructors'])
        result = UserManagement::ApplicationCost.for(profile: profile)
        expect(result.first_fee).to eq(0)
        expect(result.year_fee).to eq(100) # Youth rate (1990 birth = 26 years old in 2016)
      end
    end

    context 'months 9-11' do
      before { Timecop.freeze('2016-10-19'.to_date) }
      it 'inctructor' do
        profile = build(:profile_form, acomplished_courses: ['instructors'])
        result = UserManagement::ApplicationCost.for(profile: profile)

        expect(result.first_fee).to eq(0)
        expect(result.year_fee).to eq(50) # Youth rate discounted (1990 birth = 26 years old in 2016)
      end
    end

    context 'months 11-12 (still reduced, until 31.12)' do
      before { Timecop.freeze('2016-11-19'.to_date) }
      it 'inctructor' do
        profile = build(:profile_form, acomplished_courses: ['basic', 'instructors'])
        result = UserManagement::ApplicationCost.for(profile: profile)

        expect(result.first_fee).to eq(0)
        expect(result.year_fee).to eq(50) # Youth rate discounted (1990 birth = 26 years old in 2016)
      end
    end

    context 'chosen fee year' do
      it 'reduced fee for the current year on the last day of the window' do
        Timecop.freeze('2016-12-31'.to_date)
        result = UserManagement::ApplicationCost.for(profile: build(:profile_form, birth_date: '1980-01-01', fee_year: 2016))

        expect(result.first_fee).to eq(50)
        expect(result.year_fee).to eq(75)
      end

      it 'full fee for the current year before 1.09' do
        Timecop.freeze('2016-08-31'.to_date)
        result = UserManagement::ApplicationCost.for(profile: build(:profile_form, birth_date: '1980-01-01', fee_year: 2016))

        expect(result.year_fee).to eq(150)
      end

      it 'full fee when the next year is chosen, even inside the reduced window' do
        Timecop.freeze('2016-12-04'.to_date)
        result = UserManagement::ApplicationCost.for(profile: build(:profile_form, birth_date: '1980-01-01', fee_year: 2017))

        expect(result.first_fee).to eq(50)
        expect(result.year_fee).to eq(150)
        expect(result.sum).to eq(200)
      end

      it 'full youth fee when the next year is chosen' do
        Timecop.freeze('2016-12-04'.to_date)
        result = UserManagement::ApplicationCost.for(profile: build(:profile_form, fee_year: 2017))

        expect(result.year_fee).to eq(100)
      end

      it 'treats a missing year as the current year' do
        Timecop.freeze('2016-10-19'.to_date)
        result = UserManagement::ApplicationCost.for(profile: build(:profile_form, birth_date: '1980-01-01'))

        expect(result.year_fee).to eq(75)
      end

      it 'treats a year that has already passed as the current year' do
        Timecop.freeze('2016-10-19'.to_date)
        result = UserManagement::ApplicationCost.for(profile: build(:profile_form, birth_date: '1980-01-01', fee_year: 2015))

        expect(result.year_fee).to eq(75)
      end
    end
  end
end

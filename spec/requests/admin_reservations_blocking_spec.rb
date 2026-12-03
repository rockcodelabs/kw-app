# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Admin reservations: blocking items', type: :request do
  let(:member) { create(:user, :with_membership, :with_profile) }
  let(:keeper) { create(:user, :with_reservations_role, :with_membership, :with_profile) }

  let(:first_week) { Date.current.next_occurring(:thursday) }

  let!(:axe) { create(:item, display_name: 'Czekan Blokowany Alfa') }
  let!(:crampons) { create(:item, display_name: 'Raki Blokowane Beta') }
  let!(:reservation) do
    create(:reservation, user: member, start_date: first_week, end_date: first_week + 7.days)
      .tap { |r| r.items << [axe, crampons] }
  end

  describe 'PUT toggle_block' do
    context 'as a reservations keeper' do
      before { sign_in keeper }

      it 'blocks all items of the reservation' do
        put toggle_block_admin_reservation_path(reservation)

        expect(response).to redirect_to(admin_reservations_path)
        expect(flash[:notice]).to eq('Przedmioty zablokowane')
        expect([axe, crampons].map { |i| i.reload.blocked? }).to eq([true, true])
      end

      it 'unblocks the items when all of them are already blocked' do
        [axe, crampons].each { |i| i.update!(blocked: true) }

        put toggle_block_admin_reservation_path(reservation)

        expect(flash[:notice]).to eq('Przedmioty odblokowane')
        expect([axe, crampons].map { |i| i.reload.blocked? }).to eq([false, false])
      end

      it 'blocks the rest when only some items are blocked' do
        axe.update!(blocked: true)

        put toggle_block_admin_reservation_path(reservation)

        expect([axe, crampons].map { |i| i.reload.blocked? }).to eq([true, true])
      end

      it 'refuses a reservation without items' do
        empty = create(:reservation, user: member, start_date: first_week, end_date: first_week + 7.days)

        put toggle_block_admin_reservation_path(empty)

        expect(flash[:alert]).to eq('Rezerwacja nie ma przedmiotów')
      end
    end

    it 'is not allowed for a regular member' do
      sign_in member

      put toggle_block_admin_reservation_path(reservation)

      expect([axe, crampons].map { |i| i.reload.blocked? }).to eq([false, false])
    end

    it 'makes the blocked items unavailable for booking' do
      sign_in keeper
      put toggle_block_admin_reservation_path(reservation)
      reservation.destroy

      names = Availability::Items.new(start_date: first_week).collect.map(&:display_name)

      expect(names).not_to include('Czekan Blokowany Alfa', 'Raki Blokowane Beta')
    end
  end

  describe 'GET index' do
    before { sign_in keeper }

    it 'offers "Zablokuj" for an active reservation and "Odblokuj" once its items are blocked' do
      get admin_reservations_path
      expect(response.body).to include('Zablokuj')
      expect(response.body).to include(toggle_block_admin_reservation_path(reservation))

      [axe, crampons].each { |i| i.update!(blocked: true) }
      get admin_reservations_path
      expect(response.body).to include('Odblokuj')
    end

    it 'does not offer the action for archived reservations' do
      reservation.update!(state: 'archived')

      get admin_reservations_path(archived: true)

      expect(response.body).not_to include(toggle_block_admin_reservation_path(reservation))
    end
  end
end

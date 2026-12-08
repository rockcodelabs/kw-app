# frozen_string_literal: true

require 'rails_helper'

# The whole application layout needs a JavaScript runtime in this dev container, so the menu is tested through its
# partial (the link is driven by the same Ability the controller uses).
RSpec.describe 'layouts/_top_bar', type: :view do
  before do
    allow(ActionView::Base).to receive(:precompiled_asset_checker).and_return(->(_path) { true })
  end

  def render_for(user)
    allow(view).to receive_messages(user_signed_in?: user.present?, current_user: user)
    allow(view).to receive(:can?) { |action, subject| Ability.new(user).can?(action, subject) }
    render partial: 'layouts/top_bar'
    rendered
  end

  %w[office office_king admin].each do |role|
    it "shows the archive link to the #{role} role" do
      user = create(:user, :with_membership, roles: [role])

      expect(render_for(user)).to include(%(<a href="#{archive_root_path}">Archiwum</a>))
    end
  end

  [[], %w[marketing], %w[library], %w[financial_management], %w[secondary_management],
   %w[business_courses]].each do |roles|
    it "hides the archive link from #{roles.empty? ? 'a plain member' : roles.first}" do
      user = create(:user, :with_membership, roles: roles)

      expect(render_for(user)).not_to include(archive_root_path)
    end
  end

  it 'hides the archive link from a visitor who is not signed in' do
    allow(view).to receive_messages(user_signed_in?: false, current_user: nil)
    allow(view).to receive(:can?).and_return(false)

    render partial: 'layouts/top_bar'

    expect(rendered).not_to include(archive_root_path)
  end

  it 'shows Biblioteka in the top bar to a member, outside the Funkcjonalności menu, and no inventory link' do
    user = create(:user, :with_membership, roles: [])

    html = Nokogiri::HTML(render_for(user))

    top_level = html.css('.top-bar-left > ul > li > a').map { |link| link['href'] }
    expect(top_level).to include(biblioteka_path)
    expect(html.css('li > ul.menu.vertical a').map { |link| link['href'] }).not_to include(biblioteka_path)
    expect(html.css('a').map { |link| link['href'] }).not_to include(admin_inventories_path)
  end

  it 'shows the inventory link to the library role' do
    user = create(:user, :with_membership, roles: %w[library])

    html = Nokogiri::HTML(render_for(user))

    expect(html.css('.top-bar-left > ul > li > a').map { |link| [link['href'], link.text] })
      .to include([admin_inventories_path, 'Inwentaryzacja'])
  end

  it 'does not show the inventory link to an admin without the library role' do
    user = create(:user, :with_membership, roles: %w[admin office])

    expect(render_for(user)).not_to include(admin_inventories_path)
  end
end

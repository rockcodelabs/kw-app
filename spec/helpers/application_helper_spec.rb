# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ApplicationHelper, type: :helper do
  describe '#simple_format_with_links' do
    it 'turns URLs into links and keeps surrounding text' do
      html = helper.simple_format_with_links("Zobacz https://panel.kw.krakow.pl/przejscia/abc.\n\n#couplegoals")

      expect(html).to include('<a target="_blank" rel="noopener noreferrer" href="https://panel.kw.krakow.pl/przejscia/abc">')
      expect(html).to include('</a>.')
      expect(html).to include('#couplegoals')
    end

    it 'escapes HTML in user input' do
      html = helper.simple_format_with_links('<script>alert(1)</script> http://example.com')

      expect(html).not_to include('<script>')
      expect(html).to include('href="http://example.com"')
    end

    it 'renders Trix HTML instead of showing raw tags' do
      html = helper.simple_format_with_links(
        '<div>Przejscie&nbsp;<strong>American Direct</strong> na <strong>Petit Dru</strong></div>'
      )

      expect(html).to include('<strong>American Direct</strong>')
      expect(html).not_to include('&lt;')
    end

    it 'keeps <br> line breaks and links URLs inside rich text' do
      html = helper.simple_format_with_links('<div>Trawers<br><br>https://panel.kw.krakow.pl/przejscia/abc<br>#couplegoals&nbsp;</div>')

      expect(html).to include('<br>')
      expect(html).to include('href="https://panel.kw.krakow.pl/przejscia/abc"')
      expect(html).not_to include('&lt;')
    end

    it 'does not double-link existing anchors' do
      html = helper.simple_format_with_links('<a href="http://example.com">http://example.com</a>')

      expect(html.scan('<a ').size).to eq(1)
    end

    it 'strips scripts and event handlers from rich text' do
      html = helper.simple_format_with_links('<div onclick="x()">ok</div><script>alert(1)</script>')

      expect(html).not_to include('onclick')
      expect(html).not_to include('<script')
    end
  end
end

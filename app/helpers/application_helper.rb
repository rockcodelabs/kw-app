module ApplicationHelper
  URL_REGEX = %r{https?://[^\s\u00a0<]+}i.freeze
  URL_TRAILING_PUNCTUATION = /[.,;:!?)\]]+\z/.freeze

  # Like simple_format, but turns plain http(s) URLs into clickable links.
  # Input may contain rich text (Trix HTML: <div>, <strong>, <br>...). It is sanitized first,
  # so user text cannot inject unsafe markup, and only URLs in text nodes outside <a> are linked.
  def simple_format_with_links(text)
    fragment = Nokogiri::HTML::DocumentFragment.parse(sanitize(text.to_s))
    fragment.xpath('.//text()').each { |node| linkify_text_node(node) }
    simple_format(fragment.to_html.html_safe, {}, sanitize: false)
  end

  def linkify_text_node(node)
    return if node.ancestors.any? { |ancestor| ancestor.name == 'a' }
    return unless node.content.match?(URL_REGEX)

    node.replace(linkify_text(node.content))
  end
  private :linkify_text_node

  def linkify_text(content)
    safe_join(
      content.split(/(#{URL_REGEX})/o).each_with_index.map do |part, index|
        next part if index.even?

        trailing = part[URL_TRAILING_PUNCTUATION].to_s
        clean = part.delete_suffix(trailing)
        link_to(clean, clean, target: '_blank', rel: 'noopener noreferrer') + trailing
      end
    ).to_str
  end
  private :linkify_text

  def sort_link_for(col, label, current_sort, current_dir, year)
    is_active = current_sort == col
    next_dir = (is_active && current_dir == 'desc') ? 'asc' : 'desc'
    arrow = is_active ? (current_dir == 'desc' ? ' ▼' : ' ▲') : ' ⇅'
    link_to liga_tradowa_path(year: year, sort: col, dir: next_dir),
            style: "text-decoration: none; color: #{is_active ? '#1a73e8' : 'inherit'}; white-space: nowrap;" do
      "#{label}#{content_tag(:span, arrow, style: 'font-size: 0.75rem; opacity: 0.7;')}".html_safe
    end
  end
end
